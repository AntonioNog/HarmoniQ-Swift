import Foundation

/// Matriz de densidad: el estado de un sistema que puede estar mezclado.
///
/// Es lo que devuelve el simulador cuando hay ruido, porque un estado con
/// decoherencia ya no se puede escribir como un vector.
public struct DensityMatrix: Sendable, Equatable {
    /// Elementos en orden por filas, de tamaño 2^n × 2^n.
    public let elements: [Complex]
    public let qubitCount: Int

    init(elements: [Complex], qubitCount: Int) {
        self.elements = elements
        self.qubitCount = qubitCount
    }

    public var dimension: Int { 1 << qubitCount }

    public subscript(row: Int, column: Int) -> Complex {
        elements[row * dimension + column]
    }

    /// Probabilidad de cada estado base: la diagonal.
    public var probabilities: [Double] {
        (0..<dimension).map { self[$0, $0].real }
    }

    public func probability(of basisState: String) -> Double {
        guard basisState.count == qubitCount,
              let index = Int(basisState, radix: 2),
              index < dimension
        else { return 0 }
        return self[index, index].real
    }

    /// Traza: debe valer 1.
    public var trace: Double {
        (0..<dimension).reduce(0) { $0 + self[$1, $1].real }
    }

    /// Pureza tr(ρ²): vale 1 en un estado puro y 1/2^n en el máximamente mezclado.
    ///
    /// Es la medida directa de cuánto ruido acumuló el circuito.
    public var purity: Double {
        elements.reduce(0) { $0 + $1.magnitudeSquared }
    }

    /// `true` si el estado sigue siendo puro dentro de la tolerancia.
    public func isPure(tolerance: Double = 1e-9) -> Bool {
        abs(purity - 1) < tolerance
    }

    public func probabilityOfOne(qubit: Int) -> Double {
        precondition(qubit >= 0 && qubit < qubitCount, "Cúbit fuera de rango")
        let mask = 1 << (qubitCount - 1 - qubit)
        var total = 0.0
        for index in 0..<dimension where index & mask != 0 {
            total += self[index, index].real
        }
        return total
    }

    /// Vector de Bloch de un cúbit, trazando sobre los demás.
    public func bloch(qubit: Int) -> (x: Double, y: Double, z: Double) {
        precondition(qubit >= 0 && qubit < qubitCount, "Cúbit fuera de rango")
        let mask = 1 << (qubitCount - 1 - qubit)
        var r00 = 0.0, r11 = 0.0
        var r01 = Complex.zero

        for index in 0..<dimension where index & mask == 0 {
            let partner = index | mask
            r00 += self[index, index].real
            r11 += self[partner, partner].real
            r01 = r01 + self[index, partner]
        }
        return (2 * r01.real, -2 * r01.imaginary, r00 - r11)
    }

    /// Estados base con población apreciable.
    public func significantPopulations(threshold: Double = 1e-9) -> [String: Double] {
        var result: [String: Double] = [:]
        for index in 0..<dimension where self[index, index].real > threshold {
            result[Statevector.label(index, width: qubitCount)] = self[index, index].real
        }
        return result
    }
}

extension DensityMatrix: CustomStringConvertible {
    public var description: String {
        let lines = significantPopulations()
            .sorted { $0.key < $1.key }
            .map { String(format: "|%@⟩  %.4f", $0.key, $0.value) }
        let header = String(format: "pureza %.4f · traza %.4f", purity, trace)
        return ([header] + lines).joined(separator: "\n")
    }
}
