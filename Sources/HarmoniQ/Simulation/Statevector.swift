import Foundation

/// Estado cuántico completo tras ejecutar un circuito en el simulador local.
///
/// Convención de orden: el cúbit 0 es el carácter de más a la izquierda de la
/// cadena de bits, la misma que usan `Counts` y `measureAll()`.
public struct Statevector: Sendable, Equatable {
    public let amplitudes: [Complex]
    public let qubitCount: Int

    init(amplitudes: [Complex], qubitCount: Int) {
        self.amplitudes = amplitudes
        self.qubitCount = qubitCount
    }

    /// Probabilidad de cada estado base, en orden de índice.
    public var probabilities: [Double] {
        amplitudes.map(\.magnitudeSquared)
    }

    /// Amplitud de un estado base escrito como cadena, por ejemplo `"011"`.
    public func amplitude(of basisState: String) -> Complex? {
        guard basisState.count == qubitCount,
              let index = Int(basisState, radix: 2),
              amplitudes.indices.contains(index)
        else { return nil }
        return amplitudes[index]
    }

    public func probability(of basisState: String) -> Double {
        amplitude(of: basisState)?.magnitudeSquared ?? 0
    }

    /// Estados con amplitud apreciable, por cadena de bits.
    public func significantAmplitudes(threshold: Double = 1e-9) -> [String: Complex] {
        var result: [String: Complex] = [:]
        for (index, amplitude) in amplitudes.enumerated()
        where amplitude.magnitudeSquared > threshold {
            result[Self.label(index, width: qubitCount)] = amplitude
        }
        return result
    }

    /// Probabilidad de medir 1 en un cúbit.
    public func probabilityOfOne(qubit: Int) -> Double {
        precondition(qubit >= 0 && qubit < qubitCount, "Cúbit fuera de rango")
        let mask = 1 << (qubitCount - 1 - qubit)
        var total = 0.0
        for (index, amplitude) in amplitudes.enumerated() where index & mask != 0 {
            total += amplitude.magnitudeSquared
        }
        return total
    }

    /// Vector de Bloch de un cúbit: útil para visualizarlo.
    ///
    /// Para un cúbit entrelazado el vector queda dentro de la esfera; su
    /// longitud menor que 1 es precisamente la señal del entrelazamiento.
    public func bloch(qubit: Int) -> (x: Double, y: Double, z: Double) {
        precondition(qubit >= 0 && qubit < qubitCount, "Cúbit fuera de rango")
        let mask = 1 << (qubitCount - 1 - qubit)
        var x = 0.0, y = 0.0, z = 0.0

        for index in amplitudes.indices where index & mask == 0 {
            let a0 = amplitudes[index]            // componente |0>
            let a1 = amplitudes[index | mask]     // componente |1>
            // rho01 = a0 * conj(a1)
            let rho01 = a0 * a1.conjugate
            x += 2 * rho01.real
            y += -2 * rho01.imaginary
            z += a0.magnitudeSquared - a1.magnitudeSquared
        }
        return (x, y, z)
    }

    /// Norma al cuadrado; debe mantenerse en 1.
    public var norm: Double { amplitudes.reduce(0) { $0 + $1.magnitudeSquared } }

    static func label(_ index: Int, width: Int) -> String {
        let binary = String(index, radix: 2)
        return String(repeating: "0", count: max(0, width - binary.count)) + binary
    }
}

extension Statevector: CustomStringConvertible {
    public var description: String {
        let entries = significantAmplitudes(threshold: 1e-10)
            .sorted { $0.key < $1.key }
            .map { "|\($0.key)⟩  \($0.value)" }
        return entries.isEmpty ? "(estado vacío)" : entries.joined(separator: "\n")
    }
}
