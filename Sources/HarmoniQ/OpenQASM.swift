// Puente de interoperabilidad: exportación a OpenQASM 2.0.
//
// El formato nativo de HarmoniQ es HQC (ver HQC.swift y HQC.md), que no pierde
// nada: rejilla, ruido, configuración de ejecución y el vocabulario completo
// de la plataforma. OpenQASM 2.0 no puede cargar nada de eso y rechaza varias
// compuertas, pero lo lee todo el ecosistema, así que este puente se mantiene
// para llevar circuitos a Qiskit, Cirq o tket. Es solo de salida.

import Foundation

extension QuantumCircuit {
    /// Exporta el circuito a OpenQASM 2.0.
    public func openQASM(qreg: String = "q", creg: String = "c") throws -> String {
        var lines = [
            "OPENQASM 2.0;",
            "include \"qelib1.inc\";",
            "qreg \(qreg)[\(qubitCount)];"
        ]
        if clbitCount > 0 { lines.append("creg \(creg)[\(clbitCount)];") }

        for placed in placedGates {
            lines.append(try Self.qasmLine(for: placed.gate, qreg: qreg, qubitCount: qubitCount))
        }
        for m in measurements {
            for (q, c) in zip(m.qubits, m.classicalBits) {
                lines.append("measure \(qreg)[\(q)] -> \(creg)[\(c)];")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func qasmLine(for gate: Gate, qreg: String, qubitCount: Int) throws -> String {
        func ref(_ q: Int) -> String { "\(qreg)[\(q)]" }
        func args(_ angles: [Double]) -> String {
            angles.isEmpty ? "" : "(" + angles.map { Self.format($0) }.joined(separator: ",") + ")"
        }

        if gate.kind == .barrier {
            return gate.targets.isEmpty
                ? "barrier \(qreg);"
                : "barrier " + gate.targets.map(ref).joined(separator: ",") + ";"
        }
        if gate.kind == .reset, let q = gate.targets.first {
            return "reset \(ref(q));"
        }
        if gate.kind.isStructural {
            throw CircuitError.unsupportedInQASM(gate: gate.kind)
        }

        let targets = gate.targets.map(ref).joined(separator: ",")

        switch gate.controls.count {
        case 0:
            let name = gate.kind == .i ? "id" : gate.kind.rawValue
            return "\(name)\(args(gate.angles)) \(targets);"
        case 1:
            let control = ref(gate.controls[0])
            switch gate.kind {
            case .x, .cx: return "cx \(control),\(targets);"
            case .z:      return "cz \(control),\(targets);"
            case .y:      return "cy \(control),\(targets);"
            case .h:      return "ch \(control),\(targets);"
            case .p:      return "cu1\(args(gate.angles)) \(control),\(targets);"
            case .rz:     return "crz\(args(gate.angles)) \(control),\(targets);"
            default:      throw CircuitError.unsupportedInQASM(gate: gate.kind)
            }
        case 2:
            let controls = gate.controls.map(ref).joined(separator: ",")
            switch gate.kind {
            case .x, .ccx: return "ccx \(controls),\(targets);"
            default:       throw CircuitError.unsupportedInQASM(gate: gate.kind)
            }
        default:
            throw CircuitError.unsupportedInQASM(gate: gate.kind)
        }
    }

    private static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let ratio = value / Double.pi
        for denominator in [1.0, 2.0, 4.0, 8.0, 16.0] {
            let scaled = ratio * denominator
            if abs(scaled.rounded() - scaled) < 1e-9 {
                let numerator = Int(scaled.rounded())
                if numerator == 0 { return "0" }
                let head = numerator == 1 ? "pi" : (numerator == -1 ? "-pi" : "\(numerator)*pi")
                return denominator == 1 ? head : "\(head)/\(Int(denominator))"
            }
        }
        return String(format: "%.10g", value)
    }
}
