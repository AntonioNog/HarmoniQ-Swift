import Foundation

/// Compuerta soportada por el motor de HarmoniQ.
///
/// El `rawValue` es el identificador que viaja al servidor, por lo que este
/// enum es la fuente de verdad del contrato de compuertas.
public enum GateKind: String, Codable, Sendable, CaseIterable, Hashable {
    // Un cúbit, sin parámetros
    case i = "id"
    case x, y, z, h, s, t
    case sdg, tdg
    case sx, sxdg

    // Un cúbit, con parámetros
    case rx, ry, rz, p, u

    // Dos o más cúbits
    case cx, swap, rxx, rzz
    case ccx = "cxx"
    case rccx, rc3x, cmult

    // Estructurales
    case barrier, reset, measure, control
    case conditional = "if"
    case phaseDisk = "phase_disk"
    case q

    /// Cuántos ángulos consume la compuerta.
    public var angleCount: Int {
        switch self {
        case .rx, .ry, .rz, .p, .rxx, .rzz: return 1
        case .u: return 3
        default: return 0
        }
    }

    /// Cúbits objetivo que exige la compuerta (`nil` = variable).
    public var targetCount: Int? {
        switch self {
        case .i, .x, .y, .z, .h, .s, .t, .sdg, .tdg, .sx, .sxdg,
             .rx, .ry, .rz, .p, .u, .reset, .measure, .phaseDisk, .q:
            return 1
        case .cx:
            return 1
        case .swap, .rxx, .rzz:
            return 2
        case .ccx, .rccx:
            return 1
        case .rc3x:
            return 1
        case .barrier, .control, .conditional, .cmult:
            return nil
        }
    }

    /// Compuertas que no alteran el estado y solo ordenan el dibujo.
    public var isStructural: Bool {
        switch self {
        case .barrier, .phaseDisk, .q, .control, .conditional: return true
        default: return false
        }
    }
}
