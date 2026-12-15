import Foundation

/// Conteos de medición y su análisis.
///
/// Las claves son las cadenas de bits tal como las devuelve el motor; el
/// índice 0 es el carácter de más a la izquierda.
public struct Counts: Equatable, Sendable {
    public let values: [String: Int]

    public init(_ values: [String: Int]) {
        self.values = values
    }

    // MARK: - Básicos

    public var total: Int { values.values.reduce(0, +) }
    public var outcomes: [String] { Array(values.keys) }
    public var isEmpty: Bool { values.isEmpty }

    /// Ancho en bits de los resultados (0 si no hay).
    public var width: Int { values.keys.map(\.count).max() ?? 0 }

    public subscript(outcome: String) -> Int { values[outcome] ?? 0 }

    /// Probabilidades normalizadas.
    public var probabilities: [String: Double] {
        let n = total
        guard n > 0 else { return [:] }
        return values.mapValues { Double($0) / Double(n) }
    }

    public func probability(of outcome: String) -> Double {
        let n = total
        guard n > 0 else { return 0 }
        return Double(self[outcome]) / Double(n)
    }

    /// Resultado más frecuente.
    public var mostLikely: String? {
        values.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
        }?.key
    }

    /// Resultados ordenados de mayor a menor frecuencia.
    public var ranked: [(outcome: String, count: Int, probability: Double)] {
        let n = max(total, 1)
        return values
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { ($0.key, $0.value, Double($0.value) / Double(n)) }
    }

    // MARK: - Análisis

    /// Bit en la posición `index` (desde la izquierda) de un resultado.
    public func bit(_ index: Int, of outcome: String) -> Int? {
        guard index >= 0, index < outcome.count else { return nil }
        let char = outcome[outcome.index(outcome.startIndex, offsetBy: index)]
        return char == "1" ? 1 : (char == "0" ? 0 : nil)
    }

    /// Conteos reducidos a un subconjunto de posiciones de bit.
    public func marginal(keeping indices: [Int]) -> Counts {
        var reduced: [String: Int] = [:]
        for (outcome, count) in values {
            let chars = Array(outcome)
            let key = String(indices.compactMap { idx -> Character? in
                idx >= 0 && idx < chars.count ? chars[idx] : nil
            })
            guard key.count == indices.count else { continue }
            reduced[key, default: 0] += count
        }
        return Counts(reduced)
    }

    /// Valor esperado de Z en una posición: +1 para |0>, -1 para |1>.
    public func expectationZ(bit index: Int) -> Double {
        let n = total
        guard n > 0 else { return 0 }
        var sum = 0.0
        for (outcome, count) in values {
            guard let b = bit(index, of: outcome) else { continue }
            sum += Double(count) * (b == 0 ? 1 : -1)
        }
        return sum / Double(n)
    }

    /// Paridad global: +1 si el número de unos es par, -1 si es impar.
    public var parity: Double {
        let n = total
        guard n > 0 else { return 0 }
        var sum = 0.0
        for (outcome, count) in values {
            let ones = outcome.filter { $0 == "1" }.count
            sum += Double(count) * (ones % 2 == 0 ? 1 : -1)
        }
        return sum / Double(n)
    }

    /// Entropía de Shannon en bits.
    public var entropy: Double {
        probabilities.values.reduce(0.0) { acc, p in
            p > 0 ? acc - p * log2(p) : acc
        }
    }

    // MARK: - Presentación

    /// Histograma de texto, útil en consola y en playgrounds.
    public func histogram(width barWidth: Int = 32) -> String {
        guard !isEmpty else { return "(sin resultados)" }
        let rows = ranked
        let labelWidth = rows.map(\.outcome.count).max() ?? 1
        let peak = rows.first?.probability ?? 1
        return rows.map { row in
            let filled = peak > 0 ? Int((row.probability / peak) * Double(barWidth)) : 0
            let bar = String(repeating: "█", count: max(filled, row.count > 0 ? 1 : 0))
            let label = row.outcome.padding(toLength: labelWidth, withPad: " ", startingAt: 0)
            let pct = String(format: "%5.1f%%", row.probability * 100)
            return "\(label) │\(bar) \(pct) (\(row.count))"
        }.joined(separator: "\n")
    }
}

extension Counts: CustomStringConvertible {
    public var description: String { histogram() }
}

extension Counts: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, Int)...) {
        self.init(Dictionary(elements, uniquingKeysWith: +))
    }
}
