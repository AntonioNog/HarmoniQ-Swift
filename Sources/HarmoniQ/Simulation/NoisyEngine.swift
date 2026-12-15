import Foundation

extension Matrix2 {
    static let identity = Matrix2(.one, .zero, .zero, .one)
    static let pauliX = Matrix2(.zero, .one, .one, .zero)
    static let pauliY = Matrix2(.zero, Complex(0, -1), Complex(0, 1), .zero)
    static let pauliZ = Matrix2(.one, .zero, .zero, Complex(-1))

    func scaled(by s: Double) -> Matrix2 {
        Matrix2(a * s, b * s, c * s, d * s)
    }
}

/// Evolución de matriz de densidad con canales de ruido.
///
/// Se usa solo cuando hay ruido: sin él, el simulador se queda en el vector de
/// estado, que es mucho más barato en memoria.
struct NoisyEngine {
    let qubitCount: Int
    let dimension: Int
    private(set) var rho: [Complex]

    init(qubitCount: Int) {
        self.qubitCount = qubitCount
        self.dimension = 1 << qubitCount
        self.rho = [Complex](repeating: .zero, count: dimension * dimension)
        self.rho[0] = .one          // |0…0⟩⟨0…0|
    }

    var densityMatrix: DensityMatrix {
        DensityMatrix(elements: rho, qubitCount: qubitCount)
    }

    /// Diagonal de ρ: las probabilidades de cada estado base.
    var probabilities: [Double] {
        (0..<dimension).map { rho[$0 * dimension + $0].real }
    }

    private func mask(_ qubit: Int) -> Int { 1 << (qubitCount - 1 - qubit) }

    private func controlMask(_ controls: [Int]) -> Int {
        controls.reduce(0) { $0 | mask($1) }
    }

    /// ρ → M ρ M†, con M actuando en `target` y condicionada por `controls`.
    ///
    /// Sirve igual para una compuerta unitaria y para un operador de Kraus.
    mutating func apply(_ m: Matrix2, target: Int, controls: [Int] = []) {
        let targetMask = mask(target)
        let controls = controlMask(controls)
        let dim = dimension

        // Izquierda: M ρ
        for column in 0..<dim {
            for row in 0..<dim where row & targetMask == 0 {
                guard row & controls == controls else { continue }
                let lowIndex = row * dim + column
                let highIndex = (row | targetMask) * dim + column
                let low = rho[lowIndex], high = rho[highIndex]
                rho[lowIndex] = m.a * low + m.b * high
                rho[highIndex] = m.c * low + m.d * high
            }
        }
        // Derecha: ρ M†
        for row in 0..<dim {
            let base = row * dim
            for column in 0..<dim where column & targetMask == 0 {
                guard column & controls == controls else { continue }
                let lowIndex = base + column
                let highIndex = base + (column | targetMask)
                let low = rho[lowIndex], high = rho[highIndex]
                rho[lowIndex] = low * m.a.conjugate + high * m.b.conjugate
                rho[highIndex] = low * m.c.conjugate + high * m.d.conjugate
            }
        }
    }

    /// ρ → P ρ P†, con P el intercambio de dos cúbits.
    mutating func applySwap(_ a: Int, _ b: Int) {
        let maskA = mask(a), maskB = mask(b)
        func permute(_ index: Int) -> Int {
            let hasA = index & maskA != 0, hasB = index & maskB != 0
            if hasA == hasB { return index }
            return hasA ? (index & ~maskA) | maskB : (index & ~maskB) | maskA
        }
        var result = [Complex](repeating: .zero, count: rho.count)
        for row in 0..<dimension {
            let mappedRow = permute(row) * dimension
            let base = row * dimension
            for column in 0..<dimension {
                result[mappedRow + permute(column)] = rho[base + column]
            }
        }
        rho = result
    }

    /// ρ → D ρ D†, con D diagonal.
    mutating func applyDiagonal(_ phase: (Int) -> Complex) {
        let phases = (0..<dimension).map(phase)
        for row in 0..<dimension {
            let base = row * dimension
            for column in 0..<dimension {
                rho[base + column] = rho[base + column] * phases[row] * phases[column].conjugate
            }
        }
    }

    /// ρ → Σ Kᵢ ρ Kᵢ†
    mutating func applyKraus(_ operators: [Matrix2], qubit: Int) {
        guard !operators.isEmpty else { return }
        let original = rho
        var accumulated = [Complex](repeating: .zero, count: rho.count)
        for op in operators {
            rho = original
            apply(op, target: qubit)
            for index in accumulated.indices {
                accumulated[index] = accumulated[index] + rho[index]
            }
        }
        rho = accumulated
    }

    /// Aplica los canales del modelo a los cúbits que tocó una compuerta.
    mutating func applyNoise(_ noise: NoiseModel, on qubits: [Int], multiQubit: Bool) {
        let depolarizing = multiQubit ? noise.depolarizingTwo : noise.depolarizingSingle
        for qubit in qubits {
            applyDepolarizing(depolarizing, qubit: qubit)
            applyDephasing(noise.dephasing, qubit: qubit)
            applyAmplitudeDamping(noise.amplitudeDamping, qubit: qubit)
        }
    }

    // MARK: - Canales en forma cerrada
    //
    // Cada canal de un cúbit actúa sobre los cuatro bloques que define ese
    // cúbit, así que se resuelve en una pasada en lugar de sumar operadores de
    // Kraus. Las definiciones de Kraus se conservan abajo como referencia y
    // las pruebas verifican que ambos caminos coincidan.

    /// Recorre los cuatro bloques de un cúbit y los reemplaza de una vez.
    mutating func transformBlocks(
        qubit: Int,
        _ transform: (Complex, Complex, Complex, Complex) -> (Complex, Complex, Complex, Complex)
    ) {
        let bit = mask(qubit)
        let dim = dimension
        for row in 0..<dim where row & bit == 0 {
            let baseLow = row * dim
            let baseHigh = (row | bit) * dim
            for column in 0..<dim where column & bit == 0 {
                let columnHigh = column | bit
                let i00 = baseLow + column, i01 = baseLow + columnHigh
                let i10 = baseHigh + column, i11 = baseHigh + columnHigh
                let (n00, n01, n10, n11) = transform(rho[i00], rho[i01], rho[i10], rho[i11])
                rho[i00] = n00; rho[i01] = n01; rho[i10] = n10; rho[i11] = n11
            }
        }
    }

    /// Despolarizante: mezcla poblaciones y encoge coherencias.
    mutating func applyDepolarizing(_ p: Double, qubit: Int) {
        guard p > 0 else { return }
        let keep = 1 - 2 * p / 3
        let exchange = 2 * p / 3
        let coherence = 1 - 4 * p / 3
        transformBlocks(qubit: qubit) { a00, a01, a10, a11 in
            (a00 * keep + a11 * exchange,
             a01 * coherence,
             a10 * coherence,
             a11 * keep + a00 * exchange)
        }
    }

    /// Desfase: solo encoge coherencias.
    mutating func applyDephasing(_ p: Double, qubit: Int) {
        guard p > 0 else { return }
        let factor = 1 - 2 * p
        transformBlocks(qubit: qubit) { a00, a01, a10, a11 in
            (a00, a01 * factor, a10 * factor, a11)
        }
    }

    /// Amortiguamiento: pasa población de |1⟩ a |0⟩.
    mutating func applyAmplitudeDamping(_ gamma: Double, qubit: Int) {
        guard gamma > 0 else { return }
        let keep = (1 - gamma).squareRoot()
        transformBlocks(qubit: qubit) { a00, a01, a10, a11 in
            (a00 + a11 * gamma, a01 * keep, a10 * keep, a11 * (1 - gamma))
        }
    }

    /// Reinicio a |0⟩ descartando la información del cúbit.
    mutating func applyReset(qubit: Int) {
        transformBlocks(qubit: qubit) { a00, _, _, a11 in
            (a00 + a11, .zero, .zero, .zero)
        }
    }

    // MARK: - Canales de Kraus (referencia de las pruebas)

    /// Despolarizante: ρ → (1-p)ρ + p/3 (XρX + YρY + ZρZ).
    /// Con p = 3/4 el estado de un cúbit queda máximamente mezclado.
    static func depolarizing(_ p: Double) -> [Matrix2] {
        guard p > 0 else { return [] }
        let keep = (1 - p).squareRoot()
        let each = (p / 3).squareRoot()
        return [
            Matrix2.identity.scaled(by: keep),
            Matrix2.pauliX.scaled(by: each),
            Matrix2.pauliY.scaled(by: each),
            Matrix2.pauliZ.scaled(by: each)
        ]
    }

    /// Desfase puro: destruye coherencia sin mover poblaciones.
    static func dephasing(_ p: Double) -> [Matrix2] {
        guard p > 0 else { return [] }
        return [
            Matrix2.identity.scaled(by: (1 - p).squareRoot()),
            Matrix2.pauliZ.scaled(by: p.squareRoot())
        ]
    }

    /// Amortiguamiento de amplitud: |1⟩ decae hacia |0⟩.
    static func amplitudeDamping(_ gamma: Double) -> [Matrix2] {
        guard gamma > 0 else { return [] }
        return [
            Matrix2(.one, .zero, .zero, Complex((1 - gamma).squareRoot())),
            Matrix2(.zero, Complex(gamma.squareRoot()), .zero, .zero)
        ]
    }

    /// Reinicio: lleva el cúbit a |0⟩ descartando su información.
    static let resetChannel: [Matrix2] = [
        Matrix2(.one, .zero, .zero, .zero),
        Matrix2(.zero, .one, .zero, .zero)
    ]
}
