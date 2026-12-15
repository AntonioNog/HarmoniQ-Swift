import Foundation

extension QuantumCircuit {
    /// Dibujo ASCII del circuito, para inspeccionarlo sin salir de la consola.
    public func diagram() -> String {
        let columns = max(depth, 1)
        let cell = 5
        var rows = (0..<qubitCount).map { _ in
            [Character](repeating: "─", count: columns * cell)
        }

        for placed in placedGates where !placed.gate.kind.isStructural || placed.gate.kind == .barrier {
            let gate = placed.gate
            let start = placed.column * cell
            let involved = gate.qubits.isEmpty ? Array(qubits) : gate.qubits

            if gate.kind == .barrier {
                for row in involved { rows[row][start + 2] = "┊" }
                continue
            }

            for control in gate.controls {
                Self.write("●", into: &rows[control], at: start, cell: cell)
            }
            for target in gate.targets {
                Self.write(Self.symbol(for: gate), into: &rows[target], at: start, cell: cell)
            }
            if let low = involved.min(), let high = involved.max(), low != high {
                for row in (low + 1)..<high where !involved.contains(row) {
                    rows[row][start + 2] = "│"
                }
            }
        }

        let labelWidth = String(qubitCount - 1).count
        var lines = rows.enumerated().map { index, chars -> String in
            let label = String(index).padding(toLength: labelWidth, withPad: " ", startingAt: 0)
            return "q\(label) ├" + String(chars) + "┤"
        }

        if hasMeasurements {
            let measured = Set(measurements.flatMap(\.qubits)).sorted()
            lines.append("meas: " + measured.map(String.init).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private static func symbol(for gate: Gate) -> String {
        switch gate.kind {
        case .cx: return "X"
        case .swap: return "x"
        case .i: return "I"
        default: return gate.kind.rawValue.uppercased()
        }
    }

    private static func write(_ text: String, into row: inout [Character],
                              at start: Int, cell: Int) {
        let chars = Array(text.prefix(cell - 1))
        let offset = max((cell - chars.count) / 2, 0)
        for (i, char) in chars.enumerated() {
            let position = start + offset + i
            if position < row.count { row[position] = char }
        }
    }
}
