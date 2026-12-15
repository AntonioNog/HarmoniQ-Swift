import XCTest
@testable import HarmoniQ

/// Regresión: el lector de texto confundía "clbits ausente" con "clbits 0".
final class ClbitsTests: XCTestCase {
    func testCeroEsCeroYAusenteValeQubits() throws {
        for cl in [0, 1, 3] {
            var c = QuantumCircuit(qubits: 3, clbits: cl, name: "T")
            c.x(0)
            let t = try HQC.toHQC(c)
            let b = try HQC.fromHQC(t).circuit
            let j = try HQC.toHQCJSON(c)
            let bj = try HQC.fromHQCJSON(j).circuit
            XCTAssertEqual(b.clbitCount, cl)
            XCTAssertEqual(bj.clbitCount, cl)
            XCTAssertEqual(try HQC.toHQC(b), t)
            XCTAssertEqual(try HQC.toHQCJSON(bj), j)
        }
        let d = try HQC.fromHQC("harmoniq 1\ncircuit qubits 3\n\nx       q0 @0,0\n")
        XCTAssertEqual(d.circuit.clbitCount, 3)
    }

    /// Lee el mismo archivo que leen los otros cuatro puertos.
    func testArchivoCompartido() throws {
        let text = "harmoniq 1\ncircuit \"Cero\" qubits 3 clbits 0\n\nh       q0 @0,0\ncx      q0 -> q1 @1,0\n"
        let d = try HQC.fromHQC(text)
        print("  Swift       clbits=\(d.circuit.clbitCount)  reescribe idéntico=\(try HQC.toHQC(d.circuit) == text)")
        XCTAssertEqual(d.circuit.clbitCount, 0)
        XCTAssertEqual(try HQC.toHQC(d.circuit), text)
    }
}
