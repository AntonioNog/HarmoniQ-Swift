import Foundation

/// Generador reproducible (SplitMix64): mismo `seed`, mismos resultados.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Simulador que corre en el dispositivo: sin red, sin credenciales y sin costo.
///
/// Tiene dos caminos. Sin ruido evoluciona un **vector de estado**, que es
/// barato en memoria y llega a 22 cúbits. Con ruido evoluciona una **matriz de
/// densidad**, que es exacta pero cuesta el cuadrado y se limita a 10 cúbits.
/// El camino se elige solo según el modelo de ruido.
///
/// ```swift
/// let sim = HarmoniQ.local(seed: 42)
/// let estado = try sim.statevector(.bell)        // ideal
///
/// var options = RunOptions(shots: 2048)
/// options.noise = NoiseModel(depolarizingTwo: 0.02)
/// let run = try await sim.run(.bell, options: options)   // con ruido
/// ```
public struct LocalSimulator: CircuitRunner, Sendable {
    /// Tope sin ruido: el vector ocupa 16 bytes por amplitud.
    public static let maxQubits = 22
    /// Tope con ruido: la matriz de densidad ocupa 16 bytes por elemento de 4^n.
    public static let maxNoisyQubits = 10

    public let seed: UInt64?

    public init(seed: UInt64? = nil) {
        self.seed = seed
    }

    // MARK: - Estado

    /// Vector de estado tras aplicar las compuertas, sin ruido y sin medir.
    public func statevector(_ circuit: QuantumCircuit) throws -> Statevector {
        try check(circuit, limit: Self.maxQubits)
        return Statevector(amplitudes: try evolveStatevector(circuit),
                           qubitCount: circuit.qubitCount)
    }

    /// Matriz de densidad tras aplicar las compuertas y el ruido.
    public func densityMatrix(_ circuit: QuantumCircuit,
                              noise: NoiseModel) throws -> DensityMatrix {
        try check(circuit, limit: Self.maxNoisyQubits)
        return try evolveDensity(circuit, noise: noise).densityMatrix
    }

    // MARK: - Ejecución

    public func run(_ circuit: QuantumCircuit, options: RunOptions) async throws -> RunResult {
        let started = Date()
        let noise = Self.resolveNoise(options)

        var prepared = circuit
        if options.autoMeasure, !prepared.hasMeasurements { prepared.measureAll() }

        let probabilities: [Double]
        var purity: Double?

        if noise.affectsEvolution {
            try check(prepared, limit: Self.maxNoisyQubits)
            var engine = try evolveDensity(prepared, noise: noise)
            rotateForBasis(options.basis, circuit: prepared, engine: &engine)
            probabilities = engine.probabilities
            purity = engine.densityMatrix.purity
        } else {
            try check(prepared, limit: Self.maxQubits)
            var amplitudes = try evolveStatevector(prepared)
            rotateForBasis(options.basis, circuit: prepared, state: &amplitudes)
            probabilities = amplitudes.map(\.magnitudeSquared)
        }

        let counts = sample(probabilities: probabilities, circuit: prepared,
                            shots: options.shots, readoutError: noise.readoutError)
        let gateCounts = prepared.gateCounts

        var stats: [String: JSONValue] = [
            "simulator": .string("local"),
            "method": .string(noise.affectsEvolution ? "density-matrix" : "statevector"),
            "exact": .bool(true)
        ]
        if !noise.isIdeal { stats["noise"] = .string(noise.description) }
        if let purity { stats["purity"] = .number(purity) }

        return RunResult(
            counts: Counts(counts),
            status: "completed",
            jobID: nil,
            measurementBasis: options.basis.rawValue,
            timestamp: ISO8601DateFormatter().string(from: started),
            systemInfo: SystemInfo(
                numQubits: prepared.qubitCount,
                numClassicalBits: prepared.clbitCount,
                gatesApplied: prepared.placedGates.count,
                singleQubitGates: gateCounts.single,
                twoQubitGates: gateCounts.multi,
                priority: options.priority.rawValue
            ),
            hardwareStats: stats,
            elapsed: Date().timeIntervalSince(started)
        )
    }

    /// Modelo explícito si lo hay; si no, el derivado de los parámetros físicos.
    static func resolveNoise(_ options: RunOptions) -> NoiseModel {
        if let noise = options.noise { return noise }
        let hasPhysical = options.temperature != nil
            || options.magneticFieldStability != nil
            || options.laserIntensityNoise != nil
        guard hasPhysical else { return .ideal }
        return .trappedIon(
            temperature: options.temperature ?? 0,
            magneticFieldStability: options.magneticFieldStability ?? 1,
            laserIntensityNoise: options.laserIntensityNoise ?? 0
        )
    }

    private func check(_ circuit: QuantumCircuit, limit: Int) throws {
        try circuit.validate()
        guard circuit.qubitCount <= limit else {
            throw CircuitError.tooManyQubits(circuit.qubitCount, max: limit)
        }
    }

    // MARK: - Evolución sin ruido

    private func evolveStatevector(_ circuit: QuantumCircuit) throws -> [Complex] {
        let n = circuit.qubitCount
        var state = [Complex](repeating: .zero, count: 1 << n)
        state[0] = .one

        for placed in circuit.placedGates {
            let gate = placed.gate
            switch gate.kind {
            case .barrier, .phaseDisk, .q, .measure, .control, .conditional:
                continue
            case .reset:
                if let target = gate.targets.first { reset(target, n: n, state: &state) }
            case .swap:
                guard gate.targets.count == 2 else { continue }
                applySwap(gate.targets[0], gate.targets[1], n: n, state: &state)
            case .rzz:
                guard gate.targets.count == 2, let theta = gate.angle else { continue }
                applyRZZ(gate.targets[0], gate.targets[1], theta: theta, n: n, state: &state)
            case .rxx:
                guard gate.targets.count == 2, let theta = gate.angle else { continue }
                let (a, b) = (gate.targets[0], gate.targets[1])
                applySingle(.h, target: a, controls: [], n: n, state: &state)
                applySingle(.h, target: b, controls: [], n: n, state: &state)
                applyRZZ(a, b, theta: theta, n: n, state: &state)
                applySingle(.h, target: a, controls: [], n: n, state: &state)
                applySingle(.h, target: b, controls: [], n: n, state: &state)
            case .cx, .ccx:
                guard let target = gate.targets.first else { continue }
                applySingle(.x, target: target, controls: gate.controls, n: n, state: &state)
            default:
                guard let target = gate.targets.first,
                      let matrix = Self.matrix(for: gate)
                else { throw CircuitError.unsupportedInSimulator(gate: gate.kind) }
                applySingle(matrix, target: target, controls: gate.controls, n: n, state: &state)
            }
        }
        return state
    }

    private func applySingle(_ m: Matrix2, target: Int, controls: [Int],
                             n: Int, state: inout [Complex]) {
        let targetMask = 1 << (n - 1 - target)
        var controlMask = 0
        for control in controls { controlMask |= 1 << (n - 1 - control) }

        for index in state.indices where index & targetMask == 0 {
            guard index & controlMask == controlMask else { continue }
            let partner = index | targetMask
            let lower = state[index], upper = state[partner]
            state[index] = m.a * lower + m.b * upper
            state[partner] = m.c * lower + m.d * upper
        }
    }

    private func applySwap(_ a: Int, _ b: Int, n: Int, state: inout [Complex]) {
        let maskA = 1 << (n - 1 - a), maskB = 1 << (n - 1 - b)
        for index in state.indices {
            if index & maskA != 0 && index & maskB == 0 {
                state.swapAt(index, (index & ~maskA) | maskB)
            }
        }
    }

    private func applyRZZ(_ a: Int, _ b: Int, theta: Double, n: Int, state: inout [Complex]) {
        let maskA = 1 << (n - 1 - a), maskB = 1 << (n - 1 - b)
        let positive = Complex.phase(-theta / 2)
        let negative = Complex.phase(theta / 2)
        for index in state.indices {
            let signA = index & maskA != 0 ? -1 : 1
            let signB = index & maskB != 0 ? -1 : 1
            state[index] = state[index] * (signA * signB == 1 ? positive : negative)
        }
    }

    private func reset(_ qubit: Int, n: Int, state: inout [Complex]) {
        let mask = 1 << (n - 1 - qubit)
        var probabilityZero = 0.0
        for index in state.indices where index & mask == 0 {
            probabilityZero += state[index].magnitudeSquared
        }
        if probabilityZero < 1e-12 {
            applySingle(.x, target: qubit, controls: [], n: n, state: &state)
            return
        }
        let scale = probabilityZero.squareRoot()
        for index in state.indices {
            state[index] = index & mask != 0 ? .zero : state[index] / scale
        }
    }

    private func rotateForBasis(_ basis: Basis, circuit: QuantumCircuit,
                                state: inout [Complex]) {
        guard basis != .z else { return }
        let n = circuit.qubitCount
        for qubit in Set(circuit.measurements.flatMap(\.qubits)).sorted() {
            if basis == .y { applySingle(.sdg, target: qubit, controls: [], n: n, state: &state) }
            applySingle(.h, target: qubit, controls: [], n: n, state: &state)
        }
    }

    // MARK: - Evolución con ruido

    private func evolveDensity(_ circuit: QuantumCircuit, noise: NoiseModel) throws -> NoisyEngine {
        var engine = NoisyEngine(qubitCount: circuit.qubitCount)

        for placed in circuit.placedGates {
            let gate = placed.gate
            switch gate.kind {
            case .barrier, .phaseDisk, .q, .measure, .control, .conditional:
                continue
            case .reset:
                if let target = gate.targets.first {
                    engine.applyReset(qubit: target)
                }
                continue
            case .swap:
                guard gate.targets.count == 2 else { continue }
                engine.applySwap(gate.targets[0], gate.targets[1])
            case .rzz:
                guard gate.targets.count == 2, let theta = gate.angle else { continue }
                let maskA = 1 << (circuit.qubitCount - 1 - gate.targets[0])
                let maskB = 1 << (circuit.qubitCount - 1 - gate.targets[1])
                engine.applyDiagonal { index in
                    let signA = index & maskA != 0 ? -1.0 : 1.0
                    let signB = index & maskB != 0 ? -1.0 : 1.0
                    return .phase(-theta / 2 * signA * signB)
                }
            case .rxx:
                guard gate.targets.count == 2, let theta = gate.angle else { continue }
                let (a, b) = (gate.targets[0], gate.targets[1])
                let maskA = 1 << (circuit.qubitCount - 1 - a)
                let maskB = 1 << (circuit.qubitCount - 1 - b)
                engine.apply(.h, target: a)
                engine.apply(.h, target: b)
                engine.applyDiagonal { index in
                    let signA = index & maskA != 0 ? -1.0 : 1.0
                    let signB = index & maskB != 0 ? -1.0 : 1.0
                    return .phase(-theta / 2 * signA * signB)
                }
                engine.apply(.h, target: a)
                engine.apply(.h, target: b)
            case .cx, .ccx:
                guard let target = gate.targets.first else { continue }
                engine.apply(.x, target: target, controls: gate.controls)
            default:
                guard let target = gate.targets.first,
                      let matrix = Self.matrix(for: gate)
                else { throw CircuitError.unsupportedInSimulator(gate: gate.kind) }
                engine.apply(matrix, target: target, controls: gate.controls)
            }

            let touched = gate.qubits
            guard !touched.isEmpty else { continue }
            engine.applyNoise(noise, on: touched, multiQubit: touched.count >= 2)
        }
        return engine
    }

    private func rotateForBasis(_ basis: Basis, circuit: QuantumCircuit,
                                engine: inout NoisyEngine) {
        guard basis != .z else { return }
        for qubit in Set(circuit.measurements.flatMap(\.qubits)).sorted() {
            if basis == .y { engine.apply(.sdg, target: qubit) }
            engine.apply(.h, target: qubit)
        }
    }

    // MARK: - Muestreo

    private func sample(probabilities: [Double], circuit: QuantumCircuit,
                        shots: Int, readoutError: Double) -> [String: Int] {
        var qubitForBit: [Int: Int] = [:]
        for measurement in circuit.measurements {
            for (qubit, bit) in zip(measurement.qubits, measurement.classicalBits) {
                qubitForBit[bit] = qubit
            }
        }
        let bits = qubitForBit.keys.sorted()
        guard !bits.isEmpty, shots > 0 else { return [:] }

        var cumulative = [Double](repeating: 0, count: probabilities.count)
        var running = 0.0
        for (index, probability) in probabilities.enumerated() {
            running += max(0, probability)
            cumulative[index] = running
        }
        guard running > 0 else { return [:] }

        var generator = SeededGenerator(seed: seed ?? UInt64.random(in: .min ... .max))
        let n = circuit.qubitCount
        var counts: [String: Int] = [:]

        for _ in 0..<shots {
            let pick = Double.random(in: 0..<running, using: &generator)
            let index = Self.lowerBound(cumulative, pick)
            var outcome = ""
            outcome.reserveCapacity(bits.count)
            for bit in bits {
                let mask = 1 << (n - 1 - qubitForBit[bit]!)
                var value = index & mask != 0
                if readoutError > 0, Double.random(in: 0..<1, using: &generator) < readoutError {
                    value.toggle()
                }
                outcome.append(value ? "1" : "0")
            }
            counts[outcome, default: 0] += 1
        }
        return counts
    }

    static func lowerBound(_ cumulative: [Double], _ value: Double) -> Int {
        var low = 0, high = cumulative.count - 1
        while low < high {
            let mid = (low + high) / 2
            if cumulative[mid] < value { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: - Matrices

    static func matrix(for gate: Gate) -> Matrix2? {
        let inverseRoot2 = 1 / 2.0.squareRoot()
        switch gate.kind {
        case .i:
            return .identity
        case .x:
            return .pauliX
        case .y:
            return .pauliY
        case .z:
            return .pauliZ
        case .h:
            return Matrix2(Complex(inverseRoot2), Complex(inverseRoot2),
                           Complex(inverseRoot2), Complex(-inverseRoot2))
        case .s:
            return Matrix2(.one, .zero, .zero, .i)
        case .sdg:
            return Matrix2(.one, .zero, .zero, Complex(0, -1))
        case .t:
            return Matrix2(.one, .zero, .zero, .phase(.pi / 4))
        case .tdg:
            return Matrix2(.one, .zero, .zero, .phase(-.pi / 4))
        case .sx:
            return Matrix2(Complex(0.5, 0.5), Complex(0.5, -0.5),
                           Complex(0.5, -0.5), Complex(0.5, 0.5))
        case .sxdg:
            return Matrix2(Complex(0.5, -0.5), Complex(0.5, 0.5),
                           Complex(0.5, 0.5), Complex(0.5, -0.5))
        case .rx:
            guard let theta = gate.angle else { return nil }
            let c = Complex(cos(theta / 2)), s = Complex(0, -sin(theta / 2))
            return Matrix2(c, s, s, c)
        case .ry:
            guard let theta = gate.angle else { return nil }
            let c = Complex(cos(theta / 2)), s = sin(theta / 2)
            return Matrix2(c, Complex(-s), Complex(s), c)
        case .rz:
            guard let theta = gate.angle else { return nil }
            return Matrix2(.phase(-theta / 2), .zero, .zero, .phase(theta / 2))
        case .p:
            guard let lambda = gate.angle else { return nil }
            return Matrix2(.one, .zero, .zero, .phase(lambda))
        case .u:
            guard gate.angles.count == 3 else { return nil }
            let (theta, phi, lambda) = (gate.angles[0], gate.angles[1], gate.angles[2])
            let cosine = cos(theta / 2), sine = sin(theta / 2)
            return Matrix2(
                Complex(cosine),
                Complex.phase(lambda) * (-sine),
                Complex.phase(phi) * sine,
                Complex.phase(phi + lambda) * cosine
            )
        default:
            return nil
        }
    }
}

extension Matrix2 {
    static let h = Matrix2(Complex(1 / 2.0.squareRoot()), Complex(1 / 2.0.squareRoot()),
                           Complex(1 / 2.0.squareRoot()), Complex(-1 / 2.0.squareRoot()))
    static let x = Matrix2.pauliX
    static let sdg = Matrix2(.one, .zero, .zero, Complex(0, -1))
}
