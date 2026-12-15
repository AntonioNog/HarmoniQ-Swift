import XCTest
@testable import HarmoniQ

/// El viaje redondo con el compositor: guardar desde Swift, volver a cargar y
/// obtener el mismo circuito.
final class RoundTripTests: XCTestCase {

    /// Circuito con de todo: controles, ángulos de uno y de tres, y mediciones.
    private func circuitoRico() -> QuantumCircuit {
        QuantumCircuit(qubits: 3, name: "Rico") {
            $0.h(0)
            $0.rx(1, 0.37)
            $0.cx(0, 1)
            $0.u(2, theta: 0.2, phi: 0.4, lambda: 0.6)
            $0.ccx(0, 1, 2)
            $0.measureAll()
        }
    }

    /// Serializa como lo haría el cliente y decodifica como lo haría el servidor.
    private func viajeRedondo(_ circuito: QuantumCircuit) throws -> QuantumCircuit {
        let body = CircuitCreateBody(circuit: circuito, name: circuito.name ?? "x",
                                     description: nil, isPrivate: true)
        let data = try JSONEncoder().encode(body)
        var objeto = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        // El servidor devuelve además un id.
        objeto["id"] = "circuito-1"
        let respuesta = try JSONSerialization.data(withJSONObject: objeto)
        let guardado = try JSONDecoder().decode(StoredCircuit.self, from: respuesta)
        return try guardado.circuit()
    }

    func testGatesSurviveTheRoundTrip() throws {
        let original = circuitoRico()
        let vuelto = try viajeRedondo(original)

        XCTAssertEqual(vuelto.qubitCount, original.qubitCount)
        XCTAssertEqual(vuelto.gates.count, original.gates.count)
        for (a, b) in zip(vuelto.gates, original.gates) {
            XCTAssertEqual(a.kind, b.kind)
            XCTAssertEqual(a.targets, b.targets)
            XCTAssertEqual(a.controls, b.controls)
            XCTAssertEqual(a.angles.count, b.angles.count)
            for (x, y) in zip(a.angles, b.angles) {
                XCTAssertEqual(x, y, accuracy: 1e-12)
            }
        }
    }

    /// La distribución en la rejilla se conserva: el compositor lo ve igual.
    func testGridPlacementIsPreserved() throws {
        let original = circuitoRico()
        let vuelto = try viajeRedondo(original)
        XCTAssertEqual(vuelto.placedGates.map(\.column), original.placedGates.map(\.column))
        XCTAssertEqual(vuelto.placedGates.map(\.row), original.placedGates.map(\.row))
        XCTAssertEqual(vuelto.depth, original.depth)
    }

    /// El defecto corregido: antes las mediciones se perdían al guardar.
    func testMeasurementsAreSaved() throws {
        let body = CircuitCreateBody(circuit: .bell, name: "Bell",
                                     description: nil, isPrivate: true)
        let data = try JSONEncoder().encode(body)
        let objeto = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let gates = try XCTUnwrap(objeto["gates"] as? [[String: Any]])
        let mediciones = gates.filter { $0["type"] as? String == "measure" }
        XCTAssertEqual(mediciones.count, 2, "deben viajar las dos mediciones")
    }

    func testMeasurementsSurviveTheRoundTrip() throws {
        let vuelto = try viajeRedondo(.bell)
        XCTAssertTrue(vuelto.hasMeasurements)
        XCTAssertEqual(vuelto.measurements.first?.qubits, [0, 1])
        XCTAssertEqual(vuelto.measurements.first?.classicalBits, [0, 1])
    }

    /// Un circuito recuperado se puede simular y da el resultado correcto.
    func testRecoveredCircuitStillRuns() async throws {
        let vuelto = try viajeRedondo(.ghz(3))
        let run = try await LocalSimulator(seed: 5).run(vuelto, shots: 1024)
        let correlacionado = run.counts.probability(of: "000") + run.counts.probability(of: "111")
        XCTAssertEqual(correlacionado, 1, accuracy: 1e-12)
    }

    /// Y se puede seguir editando: las columnas continúan donde quedaron.
    func testRecoveredCircuitCanBeExtended() throws {
        var vuelto = try viajeRedondo(.bell)
        let profundidadPrevia = vuelto.depth
        vuelto.x(0)
        XCTAssertEqual(vuelto.placedGates.last?.column, profundidadPrevia)
        XCTAssertEqual(vuelto.depth, profundidadPrevia + 1)
    }

    /// Límite honesto del formato: el bit clásico de destino no viaja.
    func testNonIdentityClassicalMappingIsNotPreserved() throws {
        var original = QuantumCircuit(qubits: 2)
        original.h(0)
        original.measure(0, into: 1)
        let vuelto = try viajeRedondo(original)
        // Vuelve midiendo el cúbit 0 en el bit 0, no en el 1.
        XCTAssertEqual(vuelto.measurements.first?.qubits, [0])
        XCTAssertEqual(vuelto.measurements.first?.classicalBits, [0])
    }

    func testMissingGatesThrows() throws {
        let payload = #"{"id": "x", "name": "sin compuertas", "num_qubits": 2}"#
        let guardado = try JSONDecoder().decode(StoredCircuit.self, from: Data(payload.utf8))
        XCTAssertFalse(guardado.hasCircuitData)
        XCTAssertThrowsError(try guardado.circuit()) { error in
            guard case CircuitError.missingCircuitData = error else {
                return XCTFail("Se esperaba missingCircuitData, llegó \(error)")
            }
        }
    }

    /// El decodificador tolera compuertas sin controles ni parámetros.
    func testDecodingToleratesSparseGates() throws {
        let payload = """
        {"id": "x", "num_qubits": 2, "num_classical_bits": 2,
         "gates": [{"type": "h", "column": 0, "row": 0, "qubits": {"targets": [0]}}]}
        """
        let guardado = try JSONDecoder().decode(StoredCircuit.self, from: Data(payload.utf8))
        let circuito = try guardado.circuit()
        XCTAssertEqual(circuito.gates.count, 1)
        XCTAssertEqual(circuito.gates[0].kind, .h)
        XCTAssertTrue(circuito.gates[0].controls.isEmpty)
        XCTAssertTrue(circuito.gates[0].angles.isEmpty)
    }
}
