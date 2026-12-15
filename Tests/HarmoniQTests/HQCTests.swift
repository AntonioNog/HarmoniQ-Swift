import XCTest
@testable import HarmoniQ

/// HQC: round-trip exacto, errores con posición y ángulos bit a bit.
final class HQCTests: XCTestCase {

    private func richCircuit() -> QuantumCircuit {
        var c = QuantumCircuit(qubits: 3, name: "Rico")
        c.h(0); c.cx(0, 1); c.ry(2, Double.pi / 3)
        c.u(0, theta: 0.2, phi: 0.4, lambda: 0.6)
        c.ccx(0, 1, 2); c.swap(0, 1); c.rzz(0, 1, 0.75); c.barrier()
        c.measureAll()
        return c
    }

    private func assertSameCircuit(_ back: QuantumCircuit, _ original: QuantumCircuit,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(back.qubitCount, original.qubitCount, file: file, line: line)
        XCTAssertEqual(back.clbitCount, original.clbitCount, file: file, line: line)
        XCTAssertEqual(back.name, original.name, file: file, line: line)
        XCTAssertEqual(back.placedGates.count, original.placedGates.count,
                       file: file, line: line)
        for (actual, expected) in zip(back.placedGates, original.placedGates) {
            XCTAssertEqual(actual.gate.kind, expected.gate.kind, file: file, line: line)
            XCTAssertEqual(actual.gate.targets, expected.gate.targets, file: file, line: line)
            XCTAssertEqual(actual.gate.controls, expected.gate.controls, file: file, line: line)
            XCTAssertEqual(actual.gate.angles, expected.gate.angles, file: file, line: line)
            XCTAssertEqual(actual.column, expected.column, file: file, line: line)
            XCTAssertEqual(actual.row, expected.row, file: file, line: line)
        }
        XCTAssertEqual(back.measurements.count, original.measurements.count,
                       file: file, line: line)
        for (actual, expected) in zip(back.measurements, original.measurements) {
            XCTAssertEqual(actual.qubits, expected.qubits, file: file, line: line)
            XCTAssertEqual(actual.classicalBits, expected.classicalBits, file: file, line: line)
        }
    }

    /// Generador propio: la misma secuencia en cualquier máquina.
    private func nextAngle(_ state: inout UInt32) -> Double {
        state = state &* 1103515245 &+ 12345
        return (Double(state % 2147483648) / 2147483648.0 - 0.5) * 4 * Double.pi
    }

    // MARK: - Ángulos

    func testNotacionDePiParaMultiplosExactos() throws {
        XCTAssertEqual(try HQC.formatAngle(Double.pi), "pi")
        XCTAssertEqual(try HQC.formatAngle(-Double.pi), "-pi")
        XCTAssertEqual(try HQC.formatAngle(Double.pi / 2), "pi/2")
        XCTAssertEqual(try HQC.formatAngle(Double.pi / 3), "pi/3")
        XCTAssertEqual(try HQC.formatAngle(Double.pi / 4), "pi/4")
        XCTAssertEqual(try HQC.formatAngle(3 * Double.pi / 4), "3*pi/4")
        XCTAssertEqual(try HQC.formatAngle(0), "0")
    }

    func testLosAngulosDePiVuelvenExactos() throws {
        for denominator in [1, 2, 3, 4, 6, 8, 12, 16] {
            for numerator in -8...8 where numerator != 0 {
                let value = (Double(numerator) * Double.pi) / Double(denominator)
                XCTAssertEqual(try HQC.parseAngle(try HQC.formatAngle(value)), value)
            }
        }
    }

    func testCualquierDobleVuelveExacto() throws {
        var values: [Double] = [0.1, 1.0 / 3, 2.718281828459045, 1e-300, 1e300,
                                5e-324, 2.2250738585072014e-308,
                                1270087915027275.2, 123456789.123456789]
        var state: UInt32 = 20261214
        for _ in 0..<500 { values.append(nextAngle(&state)) }
        for value in values {
            XCTAssertEqual(try HQC.parseAngle(try HQC.formatAngle(value)), value)
        }
    }

    func testElAnguloDelCircuitoSobreviveBitABit() throws {
        var state: UInt32 = 7
        for _ in 0..<200 {
            let angle = nextAngle(&state)
            var c = QuantumCircuit(qubits: 1)
            c.ry(0, angle)
            c.measureAll()
            let back = try HQC.fromHQC(try HQC.toHQC(c)).circuit
            XCTAssertEqual(back.placedGates[0].gate.angles[0], angle)
        }
    }

    func testRechazaAngulosInvalidos() {
        XCTAssertThrowsError(try HQC.parseAngle("tau"))
        XCTAssertThrowsError(try HQC.parseAngle("pi/0"))
        XCTAssertThrowsError(try HQC.parseAngle(""))
        XCTAssertThrowsError(try HQC.parseAngle("1.2.3"))
    }

    func testRechazaLoQueElFormatoNoPuedeRepresentar() {
        XCTAssertThrowsError(try HQC.formatAngle(.infinity))
        XCTAssertThrowsError(try HQC.formatAngle(.nan))
    }

    // MARK: - Texto

    func testCabeceraYCircuito() throws {
        let text = try HQC.toHQC(.bell)
        XCTAssertTrue(text.hasPrefix("harmoniq 1\n"))
        XCTAssertTrue(text.contains("circuit \"Bell\" qubits 2 clbits 2"))
        XCTAssertTrue(text.hasSuffix("\n"))
    }

    func testRoundTripDeTextoEsExacto() throws {
        let original = richCircuit()
        let text = try HQC.toHQC(original)
        let back = try HQC.fromHQC(text).circuit
        assertSameCircuit(back, original)
        XCTAssertEqual(try HQC.toHQC(back), text)
    }

    func testConservaLaRejilla() throws {
        let original = QuantumCircuit.ghz(4)
        let back = try HQC.fromHQC(try HQC.toHQC(original)).circuit
        XCTAssertEqual(back.placedGates.map(\.column), original.placedGates.map(\.column))
        XCTAssertEqual(back.placedGates.map(\.row), original.placedGates.map(\.row))
        XCTAssertEqual(back.depth, original.depth)
    }

    func testElCircuitoLeidoSeEjecutaIgual() async throws {
        let original = QuantumCircuit.ghz(3)
        let back = try HQC.fromHQC(try HQC.toHQC(original)).circuit
        let a = try await HarmoniQ.local(seed: 5).run(original, shots: 1024)
        let b = try await HarmoniQ.local(seed: 5).run(back, shots: 1024)
        XCTAssertEqual(a.counts.values, b.counts.values)
    }

    func testElCircuitoLeidoSePuedeExtender() throws {
        var back = try HQC.fromHQC(try HQC.toHQC(.bell)).circuit
        let previous = back.depth
        back.x(0)
        XCTAssertEqual(back.placedGates.last?.column, previous)
        XCTAssertEqual(back.depth, previous + 1)
    }

    func testRunYNoiseSobreviven() throws {
        var options = RunOptions()
        options.shots = 512
        options.basis = .x
        options.service = Service("Curiosity")
        options.seed = 11
        let noise = NoiseModel(depolarizingTwo: 0.01, dephasing: 0.002)
        let document = try HQC.fromHQC(try HQC.toHQC(richCircuit(), run: options, noise: noise))
        XCTAssertEqual(document.run?.shots, 512)
        XCTAssertEqual(document.run?.basis, .x)
        XCTAssertEqual(document.run?.service?.rawValue, "Curiosity")
        XCTAssertEqual(document.run?.seed, 11)
        XCTAssertEqual(document.noise?.depolarizingTwo, 0.01)
        XCTAssertEqual(document.noise?.dephasing, 0.002)
        XCTAssertEqual(document.noise?.depolarizingSingle, 0)
    }

    func testMetaSobrevive() throws {
        let document = try HQC.fromHQC(
            try HQC.toHQC(richCircuit(), meta: ["author": "Antonio"]))
        XCTAssertEqual(document.meta, ["author": "Antonio"])
    }

    func testSinRunNiNoiseNoLosInventa() throws {
        let document = try HQC.fromHQC(try HQC.toHQC(.bell))
        XCTAssertNil(document.run)
        XCTAssertNil(document.noise)
        XCTAssertTrue(document.meta.isEmpty)
    }

    func testLaPosicionEsOpcionalAlLeer() throws {
        let circuit = try HQC.fromHQC("harmoniq 1\ncircuit qubits 2\nh q0\ncx q0 -> q1\n").circuit
        XCTAssertEqual(circuit.placedGates.map(\.column), [0, 1])
    }

    func testIgnoraComentariosYLineasVacias() throws {
        let text = """
        harmoniq 1  # cabecera

        circuit qubits 2

        h q0  # primera
        # toda la línea
        cx q0 -> q1
        """
        XCTAssertEqual(try HQC.fromHQC(text).circuit.placedGates.count, 2)
    }

    func testElNumeralDentroDeComillasNoEsComentario() throws {
        let circuit = try HQC.fromHQC("harmoniq 1\ncircuit \"a # b\" qubits 1\nh q0\n").circuit
        XCTAssertEqual(circuit.name, "a # b")
    }

    func testCubreElVocabularioQueQASMRechaza() throws {
        var c = QuantumCircuit(qubits: 2)
        c.apply(Gate(.phaseDisk, targets: [0]))
        c.apply(Gate(.cmult, targets: [0, 1]))
        let back = try HQC.fromHQC(try HQC.toHQC(c)).circuit
        XCTAssertEqual(back.placedGates.map(\.gate.kind), [.phaseDisk, .cmult])
        XCTAssertThrowsError(try c.openQASM())
    }

    // MARK: - Errores

    func testExigeLaCabecera() {
        XCTAssertThrowsError(try HQC.fromHQC("circuit qubits 2\nh q0\n")) { error in
            XCTAssertTrue("\(error)".contains("harmoniq 1"))
        }
    }

    func testRechazaOtraVersion() {
        XCTAssertThrowsError(try HQC.fromHQC("harmoniq 2\ncircuit qubits 2\n"))
    }

    func testElErrorTraeLinea() {
        XCTAssertThrowsError(
            try HQC.fromHQC("harmoniq 1\ncircuit qubits 2\nh q0\nnoexiste q0\n")
        ) { error in
            guard let hqc = error as? HqcError else { return XCTFail("otro error") }
            XCTAssertEqual(hqc.line, 4)
            XCTAssertTrue(hqc.reason.contains("noexiste"))
        }
    }

    func testRechazaClaveDesconocida() {
        XCTAssertThrowsError(
            try HQC.fromHQC("harmoniq 1\ncircuit qubits 1\nrun shots=8 turbo=1\n")
        ) { error in
            XCTAssertTrue("\(error)".contains("turbo"))
        }
    }

    func testRechazaMedicionDescuadrada() {
        XCTAssertThrowsError(
            try HQC.fromHQC("harmoniq 1\ncircuit qubits 2\nmeasure q0 q1 -> c0\n"))
    }

    func testRechazaAngulosFaltantes() {
        XCTAssertThrowsError(try HQC.fromHQC("harmoniq 1\ncircuit qubits 1\nry q0\n"))
    }

    func testRechazaArchivoVacio() {
        XCTAssertThrowsError(try HQC.fromHQC("\n\n# nada\n"))
    }

    func testRechazaCircuitoSinCubits() {
        XCTAssertThrowsError(try HQC.fromHQC("harmoniq 1\ncircuit clbits 2\nh q0\n"))
    }

    func testRechazaRegistroMalEscrito() {
        XCTAssertThrowsError(try HQC.fromHQC("harmoniq 1\ncircuit qubits 2\nh 0\n"))
    }

    func testNuncaDevuelveUnCircuitoAMedias() {
        XCTAssertThrowsError(
            try HQC.fromHQC("harmoniq 1\ncircuit qubits 2\nh q0\ncx q0 -> q1\nmal q0\n"))
    }

    // MARK: - JSON

    func testRoundTripDeJSONEsExacto() throws {
        let original = richCircuit()
        let text = try HQC.toHQCJSON(original)
        let back = try HQC.fromHQCJSON(text).circuit
        assertSameCircuit(back, original)
        XCTAssertEqual(try HQC.toHQCJSON(back), text)
    }

    func testElJSONUsaCamelCaseYVersion() throws {
        let text = try HQC.toHQCJSON(.bell)
        let data = try XCTUnwrap(text.data(using: .utf8))
        let document = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(document["harmoniq"] as? Int, 1)
        let circuit = try XCTUnwrap(document["circuit"] as? [String: Any])
        XCTAssertEqual(circuit["qubits"] as? Int, 2)
        XCTAssertEqual(circuit["clbits"] as? Int, 2)
        let gates = try XCTUnwrap(circuit["gates"] as? [[String: Any]])
        XCTAssertEqual(gates[1]["kind"] as? String, "cx")
        XCTAssertEqual(gates[1]["controls"] as? [Int], [0])
    }

    func testElJSONOmiteLoVacio() throws {
        var c = QuantumCircuit(qubits: 1)
        c.h(0)
        let text = try HQC.toHQCJSON(c)
        XCTAssertFalse(text.contains("controls"))
        XCTAssertFalse(text.contains("angles"))
        XCTAssertFalse(text.contains("measurements"))
        XCTAssertFalse(text.contains("\"run\""))
        XCTAssertFalse(text.contains("\"noise\""))
    }

    func testLasDosSuperficiesDanElMismoCircuito() throws {
        let original = richCircuit()
        let fromText = try HQC.fromHQC(try HQC.toHQC(original)).circuit
        let fromJSON = try HQC.fromHQCJSON(try HQC.toHQCJSON(original)).circuit
        assertSameCircuit(fromJSON, fromText)
    }

    func testElJSONRechazaVersionAjena() {
        XCTAssertThrowsError(
            try HQC.fromHQCJSON(#"{"harmoniq": 2, "circuit": {"qubits": 1, "gates": []}}"#))
    }

    func testElJSONRechazaDocumentoRoto() {
        XCTAssertThrowsError(try HQC.fromHQCJSON("{no es json"))
        XCTAssertThrowsError(try HQC.fromHQCJSON(#"{"harmoniq": 1}"#))
    }

    func testElJSONRechazaCompuertaDesconocida() {
        XCTAssertThrowsError(try HQC.fromHQCJSON(
            #"{"harmoniq": 1, "circuit": {"qubits": 1, "gates": [{"kind": "turbo", "targets": [0]}]}}"#))
    }
}
