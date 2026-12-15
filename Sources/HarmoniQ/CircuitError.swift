import Foundation

/// Errores de construcción de circuitos, independientes de la red.
public enum CircuitError: Error, LocalizedError, Equatable, Sendable {
    case emptyCircuit
    case wrongTargetCount(gate: GateKind, expected: Int, got: Int)
    case wrongAngleCount(gate: GateKind, expected: Int, got: Int)
    case repeatedQubit(gate: GateKind)
    case unsupportedInQASM(gate: GateKind)
    case unsupportedInSimulator(gate: GateKind)
    case tooManyQubits(Int, max: Int)
    case missingCircuitData

    public var errorDescription: String? {
        switch self {
        case .emptyCircuit:
            return "El circuito no tiene cúbits"
        case .wrongTargetCount(let gate, let expected, let got):
            return "La compuerta \(gate.rawValue) espera \(expected) objetivo(s) y recibió \(got)"
        case .wrongAngleCount(let gate, let expected, let got):
            return "La compuerta \(gate.rawValue) espera \(expected) ángulo(s) y recibió \(got)"
        case .repeatedQubit(let gate):
            return "La compuerta \(gate.rawValue) repite un cúbit entre objetivos y controles"
        case .unsupportedInQASM(let gate):
            return "La compuerta \(gate.rawValue) no tiene equivalente en OpenQASM 2.0; "
                + "usa HQC, el formato nativo, que no pierde nada"
        case .unsupportedInSimulator(let gate):
            return "El simulador local todavía no implementa la compuerta \(gate.rawValue)"
        case .tooManyQubits(let count, let max):
            return "El simulador local admite hasta \(max) cúbits y el circuito tiene \(count)"
        case .missingCircuitData:
            return "La respuesta no trae las compuertas del circuito; revisa que el endpoint las devuelva"
        }
    }
}
