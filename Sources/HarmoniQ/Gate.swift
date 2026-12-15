import Foundation

/// Una compuerta aplicada a cúbits concretos.
public struct Gate: Equatable, Sendable, Hashable {
    public let kind: GateKind
    public let targets: [Int]
    public let controls: [Int]
    public let angles: [Double]

    public init(_ kind: GateKind, targets: [Int], controls: [Int] = [], angles: [Double] = []) {
        self.kind = kind
        self.targets = targets
        self.controls = controls
        self.angles = angles
    }

    /// Todos los cúbits que toca, objetivos y controles.
    public var qubits: [Int] { targets + controls }

    /// Primer ángulo, por conveniencia (`theta`).
    public var angle: Double? { angles.first }
}

/// Una medición de cúbits hacia bits clásicos.
public struct QubitMeasurement: Equatable, Sendable, Hashable {
    public let qubits: [Int]
    public let classicalBits: [Int]

    public init(qubits: [Int], classicalBits: [Int]) {
        self.qubits = qubits
        self.classicalBits = classicalBits
    }
}

/// Compuerta ya ubicada en la rejilla del compositor.
public struct PlacedGate: Equatable, Sendable, Hashable {
    public let gate: Gate
    public let column: Int
    public let row: Int

    public init(gate: Gate, column: Int, row: Int) {
        self.gate = gate
        self.column = column
        self.row = row
    }
}

/// Registro cuántico con nombre.
public struct QuantumRegister: Equatable, Sendable, Hashable {
    public let name: String
    public let size: Int
    public init(name: String, size: Int) {
        self.name = name
        self.size = size
    }
}

/// Registro clásico con nombre.
public struct ClassicalRegister: Equatable, Sendable, Hashable {
    public let name: String
    public let size: Int
    public init(name: String, size: Int) {
        self.name = name
        self.size = size
    }
}
