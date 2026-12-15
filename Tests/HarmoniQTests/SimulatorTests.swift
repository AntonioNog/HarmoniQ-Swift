import XCTest
@testable import HarmoniQ

/// El simulador se contrasta contra valores que se pueden calcular a mano.
final class SimulatorTests: XCTestCase {

    private let sim = LocalSimulator(seed: 20261214)
    private let root2Inverse = 1 / 2.0.squareRoot()

    // MARK: - Estados base

    func testInitialStateIsZero() throws {
        let estado = try sim.statevector(QuantumCircuit(qubits: 2))
        XCTAssertEqual(estado.probability(of: "00"), 1, accuracy: 1e-12)
        XCTAssertEqual(estado.norm, 1, accuracy: 1e-12)
    }

    func testXFlipsToOne() throws {
        var c = QuantumCircuit(qubits: 1)
        c.x(0)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.probability(of: "1"), 1, accuracy: 1e-12)
    }

    func testHadamardMakesEqualSuperposition() throws {
        var c = QuantumCircuit(qubits: 1)
        c.h(0)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.amplitude(of: "0")?.real ?? 0, root2Inverse, accuracy: 1e-12)
        XCTAssertEqual(estado.amplitude(of: "1")?.real ?? 0, root2Inverse, accuracy: 1e-12)
    }

    /// El cúbit 0 es el carácter de más a la izquierda.
    func testQubitOrderConvention() throws {
        var c = QuantumCircuit(qubits: 3)
        c.x(0)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.probability(of: "100"), 1, accuracy: 1e-12)
    }

    // MARK: - Entrelazamiento

    func testBellStatevector() throws {
        let estado = try sim.statevector(.bell)
        XCTAssertEqual(estado.probability(of: "00"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(estado.probability(of: "11"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(estado.probability(of: "01"), 0, accuracy: 1e-12)
        XCTAssertEqual(estado.probability(of: "10"), 0, accuracy: 1e-12)
    }

    func testGHZStatevector() throws {
        let estado = try sim.statevector(.ghz(3))
        XCTAssertEqual(estado.probability(of: "000"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(estado.probability(of: "111"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(estado.significantAmplitudes().count, 2)
    }

    /// En un par de Bell el vector de Bloch de cada cúbit colapsa al origen.
    func testEntanglementShrinksBlochVector() throws {
        let estado = try sim.statevector(.bell)
        for qubit in 0..<2 {
            let b = estado.bloch(qubit: qubit)
            let longitud = (b.x * b.x + b.y * b.y + b.z * b.z).squareRoot()
            XCTAssertEqual(longitud, 0, accuracy: 1e-12)
        }
    }

    func testBlochForPureStates() throws {
        let cero = try sim.statevector(QuantumCircuit(qubits: 1))
        XCTAssertEqual(cero.bloch(qubit: 0).z, 1, accuracy: 1e-12)

        var conH = QuantumCircuit(qubits: 1)
        conH.h(0)
        let mas = try sim.statevector(conH)
        XCTAssertEqual(mas.bloch(qubit: 0).x, 1, accuracy: 1e-12)
        XCTAssertEqual(mas.bloch(qubit: 0).z, 0, accuracy: 1e-12)

        var conY = QuantumCircuit(qubits: 1)
        conY.h(0)
        conY.s(0)
        let masI = try sim.statevector(conY)
        XCTAssertEqual(masI.bloch(qubit: 0).y, 1, accuracy: 1e-12)
    }

    // MARK: - Rotaciones

    /// RX(π) equivale a X salvo fase global.
    func testRXPiEqualsX() throws {
        var c = QuantumCircuit(qubits: 1)
        c.rx(0, .pi)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.probability(of: "1"), 1, accuracy: 1e-12)
    }

    /// La probabilidad tras RY(θ) debe seguir sin²(θ/2).
    func testRYFollowsTheory() throws {
        for paso in 0...8 {
            let theta = Double(paso) / 8 * .pi
            var c = QuantumCircuit(qubits: 1)
            c.ry(0, theta)
            let estado = try sim.statevector(c)
            let esperado = pow(sin(theta / 2), 2)
            XCTAssertEqual(estado.probability(of: "1"), esperado, accuracy: 1e-12)
        }
    }

    /// RZ solo cambia la fase: las probabilidades no se mueven.
    func testRZOnlyChangesPhase() throws {
        var c = QuantumCircuit(qubits: 1)
        c.h(0)
        c.rz(0, 1.234)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.probability(of: "0"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(estado.probability(of: "1"), 0.5, accuracy: 1e-12)
    }

    // MARK: - Compuertas de varios cúbits

    func testCCXTruthTable() throws {
        var c = QuantumCircuit(qubits: 3)
        c.x(0)
        c.x(1)
        c.ccx(0, 1, 2)
        XCTAssertEqual(try sim.statevector(c).probability(of: "111"), 1, accuracy: 1e-12)

        var sinControl = QuantumCircuit(qubits: 3)
        sinControl.x(0)
        sinControl.ccx(0, 1, 2)
        XCTAssertEqual(try sim.statevector(sinControl).probability(of: "100"), 1, accuracy: 1e-12)
    }

    func testSwap() throws {
        var c = QuantumCircuit(qubits: 2)
        c.x(0)
        c.swap(0, 1)
        XCTAssertEqual(try sim.statevector(c).probability(of: "01"), 1, accuracy: 1e-12)
    }

    func testCZAppliesPhaseOnlyToOneOne() throws {
        var c = QuantumCircuit(qubits: 2)
        c.x(0)
        c.x(1)
        c.cz(0, 1)
        let estado = try sim.statevector(c)
        XCTAssertEqual(estado.amplitude(of: "11")?.real ?? 0, -1, accuracy: 1e-12)
    }

    func testRZZIsDiagonal() throws {
        var c = QuantumCircuit(qubits: 2)
        c.h(0)
        c.h(1)
        c.rzz(0, 1, 0.7)
        let estado = try sim.statevector(c)
        for base in ["00", "01", "10", "11"] {
            XCTAssertEqual(estado.probability(of: base), 0.25, accuracy: 1e-12)
        }
    }

    func testQFTOnZeroIsUniform() throws {
        let estado = try sim.statevector(.qft(3))
        for index in 0..<8 {
            let base = Statevector.label(index, width: 3)
            XCTAssertEqual(estado.probability(of: base), 1.0 / 8, accuracy: 1e-12)
        }
    }

    func testResetReturnsToZero() throws {
        var c = QuantumCircuit(qubits: 1)
        c.x(0)
        c.reset(0)
        XCTAssertEqual(try sim.statevector(c).probability(of: "0"), 1, accuracy: 1e-12)
    }

    func testNormIsPreserved() throws {
        var c = QuantumCircuit(qubits: 4)
        c.hAll()
        c.cx(0, 1)
        c.ry(2, 0.9)
        c.ccx(0, 1, 3)
        c.rzz(1, 2, 0.4)
        c.swap(0, 3)
        XCTAssertEqual(try sim.statevector(c).norm, 1, accuracy: 1e-10)
    }

    // MARK: - Muestreo

    func testSamplingIsReproducibleWithSeed() async throws {
        let a = try await LocalSimulator(seed: 7).run(.bell, shots: 512)
        let b = try await LocalSimulator(seed: 7).run(.bell, shots: 512)
        XCTAssertEqual(a.counts.values, b.counts.values)
    }

    func testSamplingMatchesDistribution() async throws {
        let run = try await sim.run(.bell, shots: 8192)
        XCTAssertEqual(run.counts.total, 8192)
        XCTAssertEqual(run.counts.probability(of: "00"), 0.5, accuracy: 0.03)
        XCTAssertEqual(run.counts.probability(of: "11"), 0.5, accuracy: 0.03)
        XCTAssertEqual(run.counts.probability(of: "01"), 0, accuracy: 1e-12)
    }

    func testRunReportsSystemInfo() async throws {
        let run = try await sim.run(.ghz(3), shots: 100)
        XCTAssertEqual(run.status, "completed")
        XCTAssertEqual(run.systemInfo?.numQubits, 3)
        XCTAssertEqual(run.systemInfo?.twoQubitGates, 2)
        XCTAssertEqual(run.hardwareStats["simulator"]?.stringValue, "local")
    }

    /// Medir solo algunos cúbits produce cadenas más cortas.
    func testPartialMeasurement() async throws {
        var c = QuantumCircuit(qubits: 3)
        c.x(0)
        c.measure(0, into: 0)
        let run = try await sim.run(c, shots: 64)
        XCTAssertEqual(run.counts.values, ["1": 64])
    }

    /// Un estado |+⟩ medido en base X es determinista.
    func testXBasisMeasurement() async throws {
        var c = QuantumCircuit(qubits: 1)
        c.h(0)
        c.measureAll()
        var options = RunOptions(shots: 256)
        options.basis = .x
        let run = try await sim.run(c, options: options)
        XCTAssertEqual(run.counts.values, ["0": 256])
    }

    func testTooManyQubitsThrows() {
        let grande = QuantumCircuit(qubits: LocalSimulator.maxQubits + 1)
        XCTAssertThrowsError(try sim.statevector(grande)) { error in
            guard case CircuitError.tooManyQubits = error else {
                return XCTFail("Se esperaba tooManyQubits, llegó \(error)")
            }
        }
    }

    // MARK: - Intercambiable con el cliente remoto

    func testSimulatorSatisfiesCircuitRunner() async throws {
        func experimento(en runner: some CircuitRunner) async throws -> Counts {
            try await runner.run(.bell, shots: 128).counts
        }
        let counts = try await experimento(en: LocalSimulator(seed: 1))
        XCTAssertEqual(counts.total, 128)
    }
}
