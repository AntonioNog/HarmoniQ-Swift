import XCTest
@testable import HarmoniQ

/// Garantiza que la superficie pública documentada en el README existe y
/// compila. No hace llamadas de red.
final class PublicAPITests: XCTestCase {

    func testImportPlanQExposesHarmoniQ() {
        // Sin importar HarmoniQ por separado.
        let circuit = QuantumCircuit(qubits: 2) {
            $0.h(0)
            $0.cx(0, 1)
            $0.measureAll()
        }
        XCTAssertEqual(circuit.qubitCount, 2)
    }

    func testClientExposesNamespaces() {
        let client = HarmoniQ.client(bearerToken: "token-de-prueba")
        XCTAssertEqual(client.configuration.baseURL, HarmoniQConfiguration.defaultBaseURL)
        XCTAssertNotNil(client.account)
        XCTAssertNotNil(client.apiKeys)
        XCTAssertNotNil(client.credits)
        XCTAssertNotNil(client.workspaces)
        XCTAssertNotNil(client.circuits)
        XCTAssertNotNil(client.jobs)
    }

    func testCredentialIsRedactedWhenPrinted() {
        let credential = Credential.apiKey("qk_live_secretisimo")
        XCTAssertFalse(credential.redactedDescription.contains("secretisimo"))
        XCTAssertTrue(credential.redactedDescription.contains("qk_live_"))

        let configuration = HarmoniQConfiguration(credential: .bearer("token"))
        XCTAssertFalse(configuration.description.contains("token"))
    }

    func testRunOptionsDefaults() {
        let options = RunOptions.default
        XCTAssertEqual(options.shots, 1024)
        XCTAssertEqual(options.basis, .z)
        XCTAssertEqual(options.method, .auto)
        XCTAssertEqual(options.priority, .normal)
        XCTAssertTrue(options.autoMeasure)
        XCTAssertNil(options.service)
    }

    func testServiceIsOpenForNewValues() {
        XCTAssertEqual(Service.curiosity.rawValue, "Curiosity")
        let custom: Service = "ServicioQueAunNoExiste"
        XCTAssertEqual(custom.rawValue, "ServicioQueAunNoExiste")
    }

    func testOpenEnumsHaveTerminalLogic() {
        XCTAssertTrue(JobStatus.completed.isTerminal)
        XCTAssertFalse(JobStatus.running.isTerminal)
        XCTAssertTrue(APIKeyStatus.active.isUsable)
        XCTAssertFalse(APIKeyStatus.revoked.isUsable)
    }

    func testMissingCredentialFailsBeforeNetwork() async {
        let client = HarmoniQ.client(
            configuration: HarmoniQConfiguration(credential: .none)
        )
        do {
            try await client.validateCredential()
            XCTFail("Debió lanzar missingCredential")
        } catch HarmoniQError.missingCredential {
            // Correcto: no se intentó salir a la red.
        } catch {
            XCTFail("Error inesperado: \(error)")
        }
    }

    func testEmptyAPIKeyIsRejectedWithoutNetwork() async {
        do {
            _ = try await HarmoniQ.connect(apiKey: "   ")
            XCTFail("Debió lanzar invalidAPIKey")
        } catch HarmoniQError.invalidAPIKey {
            // Correcto.
        } catch {
            XCTFail("Error inesperado: \(error)")
        }
    }

    func testVersionIsPublished() {
        XCTAssertFalse(HarmoniQ.version.isEmpty)
    }

    // MARK: - Independencia de proveedor

    func testDefaultBackendIsPlanQ() {
        let client = HarmoniQ.client(bearerToken: "t")
        XCTAssertEqual(client.configuration.backend, .planq)
        XCTAssertEqual(client.configuration.backend.name, "PlanQ")
    }

    func testBackendCanBeReplaced() {
        let propio = Backend(name: "Local", url: "http://localhost:8000")!
        let client = HarmoniQ.client(bearerToken: "t", backend: propio)
        XCTAssertEqual(client.configuration.baseURL.absoluteString, "http://localhost:8000")
        XCTAssertEqual(client.configuration.backend.name, "Local")
    }

    func testBackendRejectsInvalidURL() {
        XCTAssertNil(Backend(name: "Malo", url: ""))
    }

    /// El lenguaje de circuitos no depende de ningún backend ni credencial.
    func testCircuitLanguageNeedsNoBackend() throws {
        let circuito = QuantumCircuit.ghz(4)
        try circuito.validate()
        XCTAssertFalse(try circuito.openQASM().isEmpty)
        XCTAssertFalse(circuito.diagram().isEmpty)
    }
}
