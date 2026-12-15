import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import HarmoniQ

/// El contrato con el servidor: si estas pruebas pasan, el cuerpo que viaja
/// es el que la API espera.
final class WireTests: XCTestCase {

    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testSimulationBodyUsesCamelCase() throws {
        let body = SimulationBody(circuit: .bell, options: RunOptions(shots: 2048))
        let object = try json(body)

        XCTAssertEqual(object["numQubits"] as? Int, 2)
        XCTAssertEqual(object["shots"] as? Int, 2048)
        XCTAssertEqual(object["basis"] as? String, "Z")
        XCTAssertEqual(object["simulationMethod"] as? String, "auto")
        XCTAssertEqual(object["priority"] as? String, "normal")
        XCTAssertNotNil(object["gates"])
        XCTAssertNotNil(object["measurements"])
    }

    func testGateWireNamesMatchServerContract() throws {
        let body = SimulationBody(circuit: .bell, options: .default)
        let object = try json(body)
        let gates = try XCTUnwrap(object["gates"] as? [[String: Any]])

        XCTAssertEqual(gates.count, 2)
        XCTAssertEqual(gates[0]["name"] as? String, "h")
        XCTAssertEqual(gates[0]["targets"] as? [Int], [0])
        XCTAssertNil(gates[0]["controls"])

        XCTAssertEqual(gates[1]["name"] as? String, "cx")
        XCTAssertEqual(gates[1]["targets"] as? [Int], [1])
        XCTAssertEqual(gates[1]["controls"] as? [Int], [0])
    }

    func testAngleTravelsAsAngle() throws {
        var circuit = QuantumCircuit(qubits: 1)
        circuit.ry(0, 1.25)
        circuit.measureAll()
        let object = try json(SimulationBody(circuit: circuit, options: .default))
        let gates = try XCTUnwrap(object["gates"] as? [[String: Any]])
        XCTAssertEqual(gates[0]["name"] as? String, "ry")
        XCTAssertEqual(gates[0]["angle"] as? Double, 1.25)
    }

    func testServiceTravelsAsServicio() throws {
        let options = RunOptions(shots: 10, service: .curiosity)
        let object = try json(SimulationBody(circuit: .bell, options: options))
        XCTAssertEqual(object["servicio"] as? String, "Curiosity")
    }

    func testMeasurementsEncodeQubitsAndBits() throws {
        let object = try json(SimulationBody(circuit: .bell, options: .default))
        let measurements = try XCTUnwrap(object["measurements"] as? [[String: Any]])
        XCTAssertEqual(measurements[0]["qubits"] as? [Int], [0, 1])
        XCTAssertEqual(measurements[0]["classicalBits"] as? [Int], [0, 1])
    }

    func testCircuitCreateBodyUsesSnakeCase() throws {
        let body = CircuitCreateBody(circuit: .bell, name: "Bell",
                                     description: "demo", isPrivate: true)
        let object = try json(body)
        XCTAssertEqual(object["num_qubits"] as? Int, 2)
        XCTAssertEqual(object["num_classical_bits"] as? Int, 2)
        XCTAssertEqual(object["is_private"] as? Bool, true)
        XCTAssertEqual(object["name"] as? String, "Bell")
    }

    func testCreditQuoteBodyShape() throws {
        let object = try json(CreditQuoteBody(servicio: "Discovery", shots: 100, numQubits: 3))
        XCTAssertEqual(object["servicio"] as? String, "Discovery")
        XCTAssertEqual(object["shots"] as? Int, 100)
        XCTAssertEqual(object["numQubits"] as? Int, 3)
    }
}

final class DecodingTests: XCTestCase {

    func testSimulationResponseDecodes() throws {
        let payload = """
        {
          "status": "completed",
          "counts": {"00": 500, "11": 524},
          "systemInfo": {"numQubits": 2, "gatesApplied": 2, "twoQubitGates": 1},
          "hardwareStats": {"fidelity": 0.98},
          "measurementBasis": "Z",
          "timestamp": "2026-12-14T20:00:00Z",
          "jobId": "7f0e1a2b"
        }
        """
        let response = try JSONDecoder().decode(SimulationResponse.self, from: Data(payload.utf8))
        let result = response.asRunResult(elapsed: 1.5)

        XCTAssertEqual(result.status, "completed")
        XCTAssertEqual(result.counts.total, 1024)
        XCTAssertEqual(result.jobID, "7f0e1a2b")
        XCTAssertEqual(result.systemInfo?.numQubits, 2)
        XCTAssertEqual(result.hardwareStats["fidelity"]?.doubleValue, 0.98)
        XCTAssertEqual(result.mostLikely, "11")
    }

    /// Campos nuevos o faltantes no deben romper al cliente.
    func testSimulationResponseToleratesMissingFields() throws {
        let payload = #"{"counts": {"0": 10}, "nuevoCampo": 1}"#
        let response = try JSONDecoder().decode(SimulationResponse.self, from: Data(payload.utf8))
        let result = response.asRunResult(elapsed: 0)
        XCTAssertEqual(result.status, "unknown")
        XCTAssertEqual(result.counts.total, 10)
        XCTAssertNil(result.jobID)
    }

    func testCreditQuoteReadsAlternateKeys() throws {
        let raw = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"cost": 12.5}"#.utf8))
        XCTAssertEqual(CreditQuote(raw: raw).credits, 12.5)

        let other = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"credits": 3}"#.utf8))
        XCTAssertEqual(CreditQuote(raw: other).credits, 3)
    }

    func testCreditBalanceAcceptsStringOrNumber() throws {
        let numeric = try JSONDecoder().decode(
            CreditBalance.self, from: Data(#"{"balance": 42.5, "last_updated": "hoy"}"#.utf8)
        )
        XCTAssertEqual(numeric.balance, 42.5)

        let text = try JSONDecoder().decode(
            CreditBalance.self, from: Data(#"{"balance": "17"}"#.utf8)
        )
        XCTAssertEqual(text.balance, 17)
    }

    func testProblemDetailsFlattensValidationErrors() throws {
        let payload = #"{"detail": [{"msg": "campo inválido"}, {"msg": "falta shots"}]}"#
        let problem = try JSONDecoder().decode(ProblemDetails.self, from: Data(payload.utf8))
        XCTAssertEqual(problem.detail, "campo inválido; falta shots")
    }

    func testUserDisplayName() throws {
        let payload = #"{"id": "u1", "email": "a@b.c", "first_name": "José", "last_name": "Noguerón"}"#
        let user = try JSONDecoder().decode(User.self, from: Data(payload.utf8))
        XCTAssertEqual(user.displayName, "José Noguerón")
    }
}

final class ErrorMappingTests: XCTestCase {

    private func response(_ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://api-planq.dev.com.pro/x")!,
                        statusCode: status, httpVersion: nil, headerFields: headers)!
    }

    func testInsufficientCreditsIsItsOwnCase() {
        let data = Data(#"{"detail": "Insufficient credit balance"}"#.utf8)
        let error = Transport.mapError(status: 400, data: data, response: response(400))
        guard case .insufficientCredits = error else {
            return XCTFail("Se esperaba insufficientCredits, llegó \(error)")
        }
    }

    func testUnauthorizedBecomesInvalidAPIKey() {
        let error = Transport.mapError(status: 401, data: Data(), response: response(401))
        guard case .invalidAPIKey = error else {
            return XCTFail("Se esperaba invalidAPIKey, llegó \(error)")
        }
    }

    func testServerErrorIsRetryable() {
        let error = Transport.mapError(status: 503, data: Data(), response: response(503))
        XCTAssertTrue(error.isRetryable)
        XCTAssertEqual(error.statusCode, 503)
    }

    func testBadRequestIsNotRetryable() {
        let error = Transport.mapError(status: 422, data: Data(), response: response(422))
        XCTAssertFalse(error.isRetryable)
    }
}
