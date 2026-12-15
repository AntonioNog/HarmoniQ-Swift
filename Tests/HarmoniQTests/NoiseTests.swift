import XCTest
@testable import HarmoniQ

/// Cada canal se contrasta contra el resultado analítico calculado a mano.
final class NoiseTests: XCTestCase {

    private let sim = LocalSimulator(seed: 99)

    private func unQubit(_ build: (inout QuantumCircuit) -> Void) -> QuantumCircuit {
        var c = QuantumCircuit(qubits: 1)
        build(&c)
        return c
    }

    // MARK: - Canal despolarizante

    /// Despolarizante con p = 3/4 deja el cúbit máximamente mezclado.
    func testDepolarizingThreeQuartersIsMaximallyMixed() throws {
        let circuito = unQubit { $0.i(0) }
        let rho = try sim.densityMatrix(circuito, noise: NoiseModel(depolarizingSingle: 0.75))
        XCTAssertEqual(rho.probability(of: "0"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(rho.probability(of: "1"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(rho.purity, 0.5, accuracy: 1e-12)
        XCTAssertEqual(rho.trace, 1, accuracy: 1e-12)
    }

    /// Partiendo de |0⟩, el despolarizante deja P(1) = 2p/3.
    func testDepolarizingPopulationFollowsTheory() throws {
        for p in [0.0, 0.1, 0.3, 0.6] {
            let circuito = unQubit { $0.i(0) }
            let rho = try sim.densityMatrix(circuito, noise: NoiseModel(depolarizingSingle: p))
            XCTAssertEqual(rho.probability(of: "1"), 2 * p / 3, accuracy: 1e-12)
            XCTAssertEqual(rho.trace, 1, accuracy: 1e-12)
        }
    }

    // MARK: - Desfase

    /// El desfase borra coherencia sin mover poblaciones: ⟨X⟩ = 1 - 2p.
    func testDephasingShrinksCoherenceOnly() throws {
        for p in [0.0, 0.2, 0.5] {
            let circuito = unQubit { $0.h(0) }
            let rho = try sim.densityMatrix(circuito, noise: NoiseModel(dephasing: p))
            XCTAssertEqual(rho.bloch(qubit: 0).x, 1 - 2 * p, accuracy: 1e-12)
            XCTAssertEqual(rho.probability(of: "0"), 0.5, accuracy: 1e-12)
            XCTAssertEqual(rho.probability(of: "1"), 0.5, accuracy: 1e-12)
        }
    }

    // MARK: - Amortiguamiento de amplitud

    /// Con gamma = 1 el cúbit decae por completo a |0⟩.
    func testAmplitudeDampingFullyDecays() throws {
        let circuito = unQubit { $0.x(0) }
        let rho = try sim.densityMatrix(circuito, noise: NoiseModel(amplitudeDamping: 1))
        XCTAssertEqual(rho.probability(of: "0"), 1, accuracy: 1e-12)
    }

    /// Partiendo de |1⟩, queda P(1) = 1 - gamma.
    func testAmplitudeDampingFollowsTheory() throws {
        for gamma in [0.0, 0.25, 0.5, 0.9] {
            let circuito = unQubit { $0.x(0) }
            let rho = try sim.densityMatrix(circuito, noise: NoiseModel(amplitudeDamping: gamma))
            XCTAssertEqual(rho.probability(of: "1"), 1 - gamma, accuracy: 1e-12)
            XCTAssertEqual(rho.trace, 1, accuracy: 1e-12)
        }
    }

    // MARK: - Coherencia con el camino ideal

    /// Sin ruido, la matriz de densidad reproduce el vector de estado.
    func testDensityMatrixAgreesWithStatevectorWhenIdeal() throws {
        let circuitos = [QuantumCircuit.bell, .ghz(3), .qft(3)]
        for circuito in circuitos {
            let estado = try sim.statevector(circuito)
            let rho = try sim.densityMatrix(circuito, noise: .ideal)
            XCTAssertTrue(rho.isPure(tolerance: 1e-9), "esperaba estado puro")
            for index in 0..<(1 << circuito.qubitCount) {
                let base = Statevector.label(index, width: circuito.qubitCount)
                XCTAssertEqual(rho.probability(of: base),
                               estado.probability(of: base), accuracy: 1e-10)
            }
        }
    }

    /// El ruido reduce la pureza de forma monótona.
    func testNoiseReducesPurity() throws {
        var anterior = 1.0
        for p in [0.0, 0.05, 0.15, 0.4] {
            let rho = try sim.densityMatrix(.bell, noise: NoiseModel(depolarizingTwo: p))
            XCTAssertLessThanOrEqual(rho.purity, anterior + 1e-12)
            XCTAssertEqual(rho.trace, 1, accuracy: 1e-10)
            anterior = rho.purity
        }
        XCTAssertLessThan(anterior, 1)
    }

    /// Un Bell con ruido sigue correlacionado, pero aparecen 01 y 10.
    func testNoisyBellLeaksIntoWrongOutcomes() throws {
        let rho = try sim.densityMatrix(.bell, noise: NoiseModel(depolarizingTwo: 0.2))
        let correlacionado = rho.probability(of: "00") + rho.probability(of: "11")
        let fuga = rho.probability(of: "01") + rho.probability(of: "10")
        XCTAssertGreaterThan(correlacionado, fuga)
        XCTAssertGreaterThan(fuga, 0)
        XCTAssertEqual(correlacionado + fuga, 1, accuracy: 1e-10)
    }

    // MARK: - Error de lectura

    func testReadoutErrorAlwaysFlips() async throws {
        var circuito = QuantumCircuit(qubits: 1)
        circuito.x(0)
        circuito.measureAll()
        var options = RunOptions(shots: 128)
        options.noise = NoiseModel(readoutError: 1)
        let run = try await sim.run(circuito, options: options)
        XCTAssertEqual(run.counts.values, ["0": 128])
    }

    func testReadoutErrorIsStatistical() async throws {
        var circuito = QuantumCircuit(qubits: 1)
        circuito.x(0)
        circuito.measureAll()
        var options = RunOptions(shots: 4096)
        options.noise = NoiseModel(readoutError: 0.25)
        let run = try await sim.run(circuito, options: options)
        XCTAssertEqual(run.counts.probability(of: "0"), 0.25, accuracy: 0.03)
    }

    /// Solo con error de lectura la evolución sigue siendo unitaria y barata.
    func testReadoutErrorKeepsStatevectorPath() async throws {
        var options = RunOptions(shots: 64)
        options.noise = NoiseModel(readoutError: 0.1)
        let run = try await sim.run(.bell, options: options)
        XCTAssertEqual(run.hardwareStats["method"]?.stringValue, "statevector")
    }

    // MARK: - Parámetros físicos

    /// El defecto corregido: los parámetros físicos ya no se ignoran.
    func testPhysicalParametersProduceNoise() {
        var options = RunOptions(shots: 10)
        options.magneticFieldStability = 0.5
        let modelo = LocalSimulator.resolveNoise(options)
        XCTAssertFalse(modelo.isIdeal)
        XCTAssertGreaterThan(modelo.dephasing, 0)
    }

    func testPerfectParametersMeanNoNoise() {
        var options = RunOptions(shots: 10)
        options.magneticFieldStability = 1
        options.temperature = 0
        options.laserIntensityNoise = 0
        XCTAssertTrue(LocalSimulator.resolveNoise(options).isIdeal)
    }

    func testExplicitNoiseWinsOverPhysicalParameters() {
        var options = RunOptions(shots: 10)
        options.magneticFieldStability = 0.1
        options.noise = NoiseModel(depolarizingSingle: 0.02)
        let modelo = LocalSimulator.resolveNoise(options)
        XCTAssertEqual(modelo.depolarizingSingle, 0.02)
        XCTAssertEqual(modelo.dephasing, 0)
    }

    func testNoOptionsMeansIdeal() {
        XCTAssertTrue(LocalSimulator.resolveNoise(RunOptions(shots: 10)).isIdeal)
    }

    func testTrappedIonMappingIsCalibratable() {
        let suave = NoiseModel.trappedIon(temperature: 5)
        var calibracion = TrappedIonCalibration()
        calibracion.twoQubitErrorPerMilliKelvin = 0.01
        let fuerte = NoiseModel.trappedIon(temperature: 5, calibration: calibracion)
        XCTAssertGreaterThan(fuerte.depolarizingTwo, suave.depolarizingTwo)
    }

    // MARK: - Ejecución y límites

    func testRunWithNoiseReportsDensityMatrix() async throws {
        var options = RunOptions(shots: 256)
        options.noise = NoiseModel(depolarizingTwo: 0.05)
        let run = try await sim.run(.bell, options: options)
        XCTAssertEqual(run.hardwareStats["method"]?.stringValue, "density-matrix")
        XCTAssertNotNil(run.hardwareStats["purity"]?.doubleValue)
        XCTAssertEqual(run.counts.total, 256)
    }

    func testNoisyRunHasLowerQubitCeiling() async throws {
        var options = RunOptions(shots: 8)
        options.noise = NoiseModel(dephasing: 0.01)
        let grande = QuantumCircuit.ghz(LocalSimulator.maxNoisyQubits + 1)
        do {
            _ = try await sim.run(grande, options: options)
            XCTFail("Debió lanzar tooManyQubits")
        } catch CircuitError.tooManyQubits(_, let max) {
            XCTAssertEqual(max, LocalSimulator.maxNoisyQubits)
        }
    }

    /// Sin ruido ese mismo circuito sí corre: el techo alto sigue disponible.
    func testIdealRunKeepsHighCeiling() async throws {
        let grande = QuantumCircuit.ghz(LocalSimulator.maxNoisyQubits + 1)
        let run = try await sim.run(grande, shots: 16)
        XCTAssertEqual(run.counts.total, 16)
    }

    func testResetWorksUnderNoise() throws {
        var circuito = QuantumCircuit(qubits: 1)
        circuito.x(0)
        circuito.reset(0)
        let rho = try sim.densityMatrix(circuito, noise: .ideal)
        XCTAssertEqual(rho.probability(of: "0"), 1, accuracy: 1e-12)
    }

    func testSwapAndRZZUnderDensityPath() throws {
        var circuito = QuantumCircuit(qubits: 2)
        circuito.x(0)
        circuito.swap(0, 1)
        let rho = try sim.densityMatrix(circuito, noise: .ideal)
        XCTAssertEqual(rho.probability(of: "01"), 1, accuracy: 1e-12)

        var conRZZ = QuantumCircuit(qubits: 2)
        conRZZ.h(0)
        conRZZ.h(1)
        conRZZ.rzz(0, 1, 0.7)
        let rho2 = try sim.densityMatrix(conRZZ, noise: .ideal)
        for base in ["00", "01", "10", "11"] {
            XCTAssertEqual(rho2.probability(of: base), 0.25, accuracy: 1e-12)
        }
    }
}

/// El camino rápido en forma cerrada debe coincidir con los operadores de
/// Kraus, que son la definición de referencia de cada canal.
final class ChannelEquivalenceTests: XCTestCase {

    /// Estado de prueba con coherencias en ambos cúbits, no un estado trivial.
    private func estadoDePrueba() -> NoisyEngine {
        var engine = NoisyEngine(qubitCount: 2)
        engine.apply(.h, target: 0)
        engine.apply(Matrix2(Complex(cos(0.6)), Complex(-sin(0.6)),
                             Complex(sin(0.6)), Complex(cos(0.6))), target: 1)
        engine.apply(.x, target: 1, controls: [0])
        engine.apply(Matrix2(.one, .zero, .zero, .phase(0.9)), target: 0)
        return engine
    }

    private func assertIguales(_ a: NoisyEngine, _ b: NoisyEngine,
                               _ etiqueta: String, file: StaticString = #filePath,
                               line: UInt = #line) {
        XCTAssertEqual(a.rho.count, b.rho.count, etiqueta, file: file, line: line)
        for index in a.rho.indices {
            XCTAssertEqual(a.rho[index].real, b.rho[index].real,
                           accuracy: 1e-12, "\(etiqueta) real[\(index)]", file: file, line: line)
            XCTAssertEqual(a.rho[index].imaginary, b.rho[index].imaginary,
                           accuracy: 1e-12, "\(etiqueta) imag[\(index)]", file: file, line: line)
        }
    }

    func testDepolarizingMatchesKraus() {
        for p in [0.05, 0.3, 0.75] {
            var rapido = estadoDePrueba(), referencia = estadoDePrueba()
            rapido.applyDepolarizing(p, qubit: 1)
            referencia.applyKraus(NoisyEngine.depolarizing(p), qubit: 1)
            assertIguales(rapido, referencia, "despolarizante p=\(p)")
        }
    }

    func testDephasingMatchesKraus() {
        for p in [0.1, 0.4] {
            var rapido = estadoDePrueba(), referencia = estadoDePrueba()
            rapido.applyDephasing(p, qubit: 0)
            referencia.applyKraus(NoisyEngine.dephasing(p), qubit: 0)
            assertIguales(rapido, referencia, "desfase p=\(p)")
        }
    }

    func testAmplitudeDampingMatchesKraus() {
        for gamma in [0.15, 0.6, 1.0] {
            var rapido = estadoDePrueba(), referencia = estadoDePrueba()
            rapido.applyAmplitudeDamping(gamma, qubit: 1)
            referencia.applyKraus(NoisyEngine.amplitudeDamping(gamma), qubit: 1)
            assertIguales(rapido, referencia, "amortiguamiento gamma=\(gamma)")
        }
    }

    func testResetMatchesKraus() {
        var rapido = estadoDePrueba(), referencia = estadoDePrueba()
        rapido.applyReset(qubit: 0)
        referencia.applyKraus(NoisyEngine.resetChannel, qubit: 0)
        assertIguales(rapido, referencia, "reinicio")
    }

    /// Todo canal físico conserva la traza.
    func testChannelsPreserveTrace() {
        for p in [0.2, 0.5, 0.9] {
            var engine = estadoDePrueba()
            engine.applyDepolarizing(p, qubit: 0)
            engine.applyDephasing(p / 2, qubit: 1)
            engine.applyAmplitudeDamping(p / 3, qubit: 0)
            XCTAssertEqual(engine.densityMatrix.trace, 1, accuracy: 1e-12)
        }
    }
}
