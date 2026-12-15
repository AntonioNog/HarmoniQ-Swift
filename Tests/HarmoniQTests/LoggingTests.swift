import XCTest
@testable import HarmoniQ

final class LoggingTests: XCTestCase {

    func testLevelsAreOrdered() {
        XCTAssertLessThan(LogLevel.error, LogLevel.warning)
        XCTAssertLessThan(LogLevel.info, LogLevel.debug)
        XCTAssertLessThan(LogLevel.debug, LogLevel.trace)
    }

    func testMemoryLoggerRespectsLevel() {
        let logger = MemoryLogger(level: .warning)
        logger.failure("red", "un error")
        logger.warn("red", "un aviso")
        logger.success("red", "un éxito")          // .info, se descarta
        logger.note("red", "detalle", level: .debug) // se descarta

        XCTAssertEqual(logger.events.count, 2)
        XCTAssertEqual(logger.events[0].outcome, .failure)
        XCTAssertEqual(logger.events[1].outcome, .warning)
    }

    func testSilentLevelSuppressesEverything() {
        let logger = MemoryLogger(level: .silent)
        logger.failure("red", "ni este")
        XCTAssertTrue(logger.events.isEmpty)
    }

    /// Un fallo local debe quedar registrado sin tocar la red.
    func testInvalidCircuitIsLoggedWithoutNetwork() async {
        let logger = MemoryLogger()
        var configuration = HarmoniQConfiguration(credential: .apiKey("qk_test_x"))
        configuration.logger = logger
        let client = HarmoniQ.client(configuration: configuration)

        var circuito = QuantumCircuit(qubits: 1)
        circuito.apply(Gate(.rx, targets: [0], angles: []))   // falta el ángulo

        do {
            _ = try await client.run(circuito, shots: 8)
            XCTFail("Debió fallar la validación")
        } catch {
            let fallos = logger.events.filter { $0.outcome == .failure }
            XCTAssertFalse(fallos.isEmpty)
            XCTAssertTrue(fallos.contains { $0.category == "circuito" })
        }
    }

    func testAutoMeasureIsAnnounced() async throws {
        let logger = MemoryLogger()
        var configuration = HarmoniQConfiguration(credential: .apiKey("qk_test_x"))
        configuration.logger = logger
        let client = HarmoniQ.client(configuration: configuration)

        var circuito = QuantumCircuit(qubits: 2)
        circuito.h(0)
        _ = try? await client.run(circuito, shots: 1)

        XCTAssertTrue(logger.events.contains { $0.message.contains("no medía nada") })
    }

    /// Los secretos nunca deben aparecer en los mensajes.
    func testCredentialsAreNeverPrinted() {
        let credential = Credential.apiKey("qk_live_SECRETO_REAL")
        XCTAssertFalse(credential.redactedDescription.contains("SECRETO_REAL"))

        var configuration = HarmoniQConfiguration(credential: credential)
        configuration.logger = SilentLogger()
        XCTAssertFalse(configuration.description.contains("SECRETO_REAL"))
        XCTAssertEqual(Transport.authDescription(credential), "API key")
    }

    func testHintsCoverEveryError() {
        let errores: [HarmoniQError] = [
            .invalidAPIKey, .insufficientCredits(detail: nil), .forbidden(detail: nil),
            .notFound(detail: nil), .invalidRequest(detail: nil), .rateLimited(retryAfter: nil),
            .serverError(status: 500, detail: nil), .transport(underlying: URLError(.timedOut)),
            .decoding(underlying: URLError(.cannotParseResponse)),
            .invalidCircuit(underlying: CircuitError.emptyCircuit),
            .missingCredential, .invalidBaseURL("x"),
            .encoding(underlying: URLError(.unknown)),
            .unexpectedStatus(status: 418, detail: nil)
        ]
        for error in errores {
            XCTAssertFalse(HarmoniQClient.hint(for: error).isEmpty,
                           "falta sugerencia para \(error)")
        }
    }

    func testFormatHelpers() {
        XCTAssertEqual(Format.bytes(512), "512 B")
        XCTAssertEqual(Format.bytes(2048), "2.0 KB")
        XCTAssertEqual(Format.duration(0.412), "412 ms")
        XCTAssertEqual(Format.duration(2.5), "2.50 s")
    }

    func testBodiesAreTruncatedInTrace() {
        let largo = String(repeating: "a", count: 2000)
        let recortado = Transport.truncate(largo)
        XCTAssertLessThan(recortado.count, largo.count)
        XCTAssertTrue(recortado.contains("2000 caracteres"))
    }
}

final class DiagnosticsTests: XCTestCase {

    /// La referencia local del orden de bits: x(0) deja el 1 a la izquierda.
    func testExpectedOutcomeIsLeftmostQubit() {
        var circuito = QuantumCircuit(qubits: 3)
        circuito.x(0)
        circuito.measureAll()
        XCTAssertEqual(HarmoniQClient.expectedOutcome(circuito), "100")
    }

    func testReportRendersFailures() {
        let diagnostics = Diagnostics(
            backend: "PlanQ",
            credential: "apiKey(qk_test_…)",
            checks: [
                .init(name: "Configuración", passed: true, detail: "ok",
                      duration: 0.01, critical: true, skipped: false),
                .init(name: "Orden de bits", passed: false,
                      detail: "DESACUERDO: local da 10 y el servidor da 01",
                      duration: 0, critical: true, skipped: false)
            ]
        )
        XCTAssertFalse(diagnostics.allPassed)
        XCTAssertEqual(diagnostics.criticalFailures.count, 1)
        XCTAssertTrue(diagnostics.report.contains("DESACUERDO"))
        XCTAssertTrue(diagnostics.report.contains("✗"))
    }

    func testReportCelebratesSuccess() {
        let diagnostics = Diagnostics(
            backend: "PlanQ", credential: "sesión",
            checks: [.init(name: "Credencial", passed: true, detail: "aceptada",
                           duration: 0.2, critical: true, skipped: false)]
        )
        XCTAssertTrue(diagnostics.allPassed)
        XCTAssertTrue(diagnostics.report.contains("Todo en orden"))
    }

    /// Sin credencial, el diagnóstico falla temprano y no revienta.
    func testDiagnoseWithoutCredential() async {
        var configuration = HarmoniQConfiguration(credential: .none)
        configuration.logger = SilentLogger()
        let client = HarmoniQ.client(configuration: configuration)
        let diagnostics = await client.diagnose(runLiveCircuit: false)
        XCTAssertFalse(diagnostics.allPassed)
        XCTAssertFalse(diagnostics.criticalFailures.isEmpty)
    }
}
