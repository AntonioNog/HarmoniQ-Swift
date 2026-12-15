import XCTest
@testable import HarmoniQ

final class CircuitTests: XCTestCase {

    func testBellStructure() {
        let bell = QuantumCircuit.bell
        XCTAssertEqual(bell.qubitCount, 2)
        XCTAssertEqual(bell.gates.count, 2)
        XCTAssertEqual(bell.gates[0].kind, .h)
        XCTAssertEqual(bell.gates[1].kind, .cx)
        XCTAssertEqual(bell.gates[1].controls, [0])
        XCTAssertEqual(bell.gates[1].targets, [1])
        XCTAssertTrue(bell.hasMeasurements)
    }

    func testClosureBuilder() {
        let circuit = QuantumCircuit(qubits: 3) {
            $0.h(0)
            $0.cx(0, 1)
            $0.ccx(0, 1, 2)
        }
        XCTAssertEqual(circuit.gates.count, 3)
        XCTAssertEqual(circuit.gates[2].kind, .ccx)
        XCTAssertEqual(circuit.gates[2].controls, [0, 1])
    }

    /// Compuertas en cúbits distintos comparten columna; en el mismo, avanzan.
    func testColumnPacking() {
        let circuit = QuantumCircuit(qubits: 2) {
            $0.h(0)
            $0.h(1)
            $0.cx(0, 1)
        }
        XCTAssertEqual(circuit.placedGates[0].column, 0)
        XCTAssertEqual(circuit.placedGates[1].column, 0)
        XCTAssertEqual(circuit.placedGates[2].column, 1)
        XCTAssertEqual(circuit.depth, 2)
    }

    func testGateCounts() {
        let circuit = QuantumCircuit.ghz(3)
        let counts = circuit.gateCounts
        XCTAssertEqual(counts.single, 1)
        XCTAssertEqual(counts.multi, 2)
    }

    func testMeasureIntoExpandsClassicalBits() {
        var circuit = QuantumCircuit(qubits: 1, clbits: 1)
        circuit.measure(0, into: 4)
        XCTAssertEqual(circuit.clbitCount, 5)
    }

    func testValidateRejectsWrongAngleCount() {
        var circuit = QuantumCircuit(qubits: 1)
        circuit.apply(Gate(.rx, targets: [0], angles: []))
        XCTAssertThrowsError(try circuit.validate()) { error in
            guard case CircuitError.wrongAngleCount(let gate, _, _) = error else {
                return XCTFail("Se esperaba wrongAngleCount, llegó \(error)")
            }
            XCTAssertEqual(gate, .rx)
        }
    }

    func testValidateRejectsRepeatedQubit() {
        var circuit = QuantumCircuit(qubits: 2)
        circuit.apply(Gate(.cx, targets: [0], controls: [0]))
        XCTAssertThrowsError(try circuit.validate())
    }

    func testValidAccepts() {
        XCTAssertNoThrow(try QuantumCircuit.bell.validate())
        XCTAssertNoThrow(try QuantumCircuit.qft(4).validate())
    }

    func testAppendRemapsQubits() {
        var host = QuantumCircuit(qubits: 4)
        host.append(.bell, on: [2, 3])
        XCTAssertEqual(host.gates.count, 2)
        XCTAssertEqual(host.gates[0].targets, [2])
        XCTAssertEqual(host.gates[1].controls, [2])
        XCTAssertEqual(host.gates[1].targets, [3])
    }

    func testQFTShape() {
        let qft = QuantumCircuit.qft(3, swaps: false)
        // 3 Hadamards + 3 fases controladas
        XCTAssertEqual(qft.gates.filter { $0.kind == .h }.count, 3)
        XCTAssertEqual(qft.gates.filter { $0.kind == .p }.count, 3)
    }

    func testDiagramRendersGates() {
        let diagram = QuantumCircuit.bell.diagram()
        XCTAssertTrue(diagram.contains("H"))
        XCTAssertTrue(diagram.contains("●"))
        XCTAssertTrue(diagram.contains("q0"))
    }
}

final class OpenQASMTests: XCTestCase {

    func testBellQASM() throws {
        let qasm = try QuantumCircuit.bell.openQASM()
        XCTAssertTrue(qasm.hasPrefix("OPENQASM 2.0;"))
        XCTAssertTrue(qasm.contains("qreg q[2];"))
        XCTAssertTrue(qasm.contains("creg c[2];"))
        XCTAssertTrue(qasm.contains("h q[0];"))
        XCTAssertTrue(qasm.contains("cx q[0],q[1];"))
        XCTAssertTrue(qasm.contains("measure q[0] -> c[0];"))
        XCTAssertTrue(qasm.contains("measure q[1] -> c[1];"))
    }

    func testAnglesUsePiNotation() throws {
        var circuit = QuantumCircuit(qubits: 1)
        circuit.rx(0, .pi / 2)
        let qasm = try circuit.openQASM()
        XCTAssertTrue(qasm.contains("rx(pi/2) q[0];"), qasm)
    }

    func testControlledZBecomesCZ() throws {
        var circuit = QuantumCircuit(qubits: 2)
        circuit.cz(0, 1)
        let qasm = try circuit.openQASM()
        XCTAssertTrue(qasm.contains("cz q[0],q[1];"), qasm)
    }

    func testUnsupportedGateThrows() {
        var circuit = QuantumCircuit(qubits: 1)
        circuit.apply(Gate(.phaseDisk, targets: [0]))
        XCTAssertThrowsError(try circuit.openQASM())
    }
}
