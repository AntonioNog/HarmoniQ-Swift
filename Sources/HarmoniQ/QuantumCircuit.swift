import Foundation

/// Un circuito cuántico.
///
/// La forma más corta de escribir uno:
/// ```swift
/// let bell = QuantumCircuit(qubits: 2) {
///     $0.h(0)
///     $0.cx(0, 1)
///     $0.measureAll()
/// }
/// ```
public struct QuantumCircuit: Equatable, Sendable {
    public let qubitCount: Int
    public private(set) var clbitCount: Int
    public private(set) var placedGates: [PlacedGate]
    public private(set) var measurements: [QubitMeasurement]
    public var name: String?

    /// Siguiente columna libre por cúbit; define la profundidad de la rejilla.
    private var nextColumn: [Int]

    // MARK: - Creación

    public init(qubits: Int, clbits: Int? = nil, name: String? = nil) {
        precondition(qubits > 0, "Un circuito necesita al menos un cúbit")
        self.qubitCount = qubits
        self.clbitCount = clbits ?? qubits
        self.placedGates = []
        self.measurements = []
        self.name = name
        self.nextColumn = Array(repeating: 0, count: qubits)
    }

    public init(qubits: Int, clbits: Int? = nil, name: String? = nil,
                _ build: (inout QuantumCircuit) -> Void) {
        self.init(qubits: qubits, clbits: clbits, name: name)
        build(&self)
    }

    /// Reconstruye un circuito conservando la posición original de cada
    /// compuerta en la rejilla.
    ///
    /// Lo usa la carga desde la plataforma, para que un circuito creado en el
    /// compositor conserve su distribución al volver a Swift. Las columnas
    /// siguientes continúan después de lo restaurado.
    public init(qubits: Int, clbits: Int, name: String? = nil,
                restoring placedGates: [PlacedGate],
                measurements: [QubitMeasurement] = []) {
        precondition(qubits > 0, "Un circuito necesita al menos un cúbit")
        self.qubitCount = qubits
        self.clbitCount = max(clbits, 0)
        self.placedGates = placedGates
        self.measurements = measurements
        self.name = name
        self.nextColumn = Array(repeating: 0, count: qubits)

        for placed in placedGates {
            let involved = placed.gate.qubits.isEmpty ? Array(0..<qubits) : placed.gate.qubits
            for qubit in involved where qubit >= 0 && qubit < qubits {
                nextColumn[qubit] = max(nextColumn[qubit], placed.column + 1)
            }
        }
        for measurement in measurements {
            clbitCount = max(clbitCount, (measurement.classicalBits.max() ?? -1) + 1)
        }
    }

    // MARK: - Propiedades derivadas

    /// Compuertas en orden de aplicación.
    public var gates: [Gate] { placedGates.map(\.gate) }

    /// Columnas ocupadas en la rejilla.
    public var depth: Int { nextColumn.max() ?? 0 }

    /// Rango de cúbits válidos.
    public var qubits: Range<Int> { 0..<qubitCount }

    public var isEmpty: Bool { placedGates.isEmpty && measurements.isEmpty }

    /// Conteo de compuertas por número de cúbits involucrados.
    public var gateCounts: (single: Int, multi: Int) {
        var single = 0, multi = 0
        for placed in placedGates where !placed.gate.kind.isStructural {
            if placed.gate.qubits.count <= 1 { single += 1 } else { multi += 1 }
        }
        return (single, multi)
    }

    // MARK: - Aplicación de compuertas

    /// Aplica una compuerta ya construida. Toda la API pasa por aquí.
    public mutating func apply(_ gate: Gate) {
        for q in gate.qubits {
            precondition(qubits.contains(q), "Cúbit \(q) fuera de rango (0..<\(qubitCount))")
        }
        let involved = gate.qubits.isEmpty ? Array(qubits) : gate.qubits
        let column = involved.map { nextColumn[$0] }.max() ?? 0
        for q in involved { nextColumn[q] = column + 1 }
        placedGates.append(
            PlacedGate(gate: gate, column: column, row: involved.min() ?? 0)
        )
    }

    private mutating func apply(_ kind: GateKind, _ targets: [Int],
                                controls: [Int] = [], angles: [Double] = []) {
        apply(Gate(kind, targets: targets, controls: controls, angles: angles))
    }

    // MARK: - Un cúbit

    public mutating func i(_ q: Int) { apply(.i, [q]) }
    public mutating func x(_ q: Int) { apply(.x, [q]) }
    public mutating func y(_ q: Int) { apply(.y, [q]) }
    public mutating func z(_ q: Int) { apply(.z, [q]) }
    public mutating func h(_ q: Int) { apply(.h, [q]) }
    public mutating func s(_ q: Int) { apply(.s, [q]) }
    public mutating func sdg(_ q: Int) { apply(.sdg, [q]) }
    public mutating func t(_ q: Int) { apply(.t, [q]) }
    public mutating func tdg(_ q: Int) { apply(.tdg, [q]) }
    public mutating func sx(_ q: Int) { apply(.sx, [q]) }
    public mutating func sxdg(_ q: Int) { apply(.sxdg, [q]) }

    public mutating func rx(_ q: Int, _ theta: Double) { apply(.rx, [q], angles: [theta]) }
    public mutating func ry(_ q: Int, _ theta: Double) { apply(.ry, [q], angles: [theta]) }
    public mutating func rz(_ q: Int, _ theta: Double) { apply(.rz, [q], angles: [theta]) }
    public mutating func phase(_ q: Int, _ lambda: Double) { apply(.p, [q], angles: [lambda]) }
    public mutating func u(_ q: Int, theta: Double, phi: Double, lambda: Double) {
        apply(.u, [q], angles: [theta, phi, lambda])
    }

    /// Hadamard en varios cúbits.
    public mutating func h(_ qs: [Int]) { for q in qs { h(q) } }

    /// Hadamard en todos: el estado de superposición uniforme en una línea.
    public mutating func hAll() { for q in qubits { h(q) } }

    // MARK: - Dos o más cúbits

    public mutating func cx(_ control: Int, _ target: Int) {
        apply(.cx, [target], controls: [control])
    }

    public mutating func cz(_ control: Int, _ target: Int) {
        apply(.z, [target], controls: [control])
    }

    public mutating func swap(_ a: Int, _ b: Int) { apply(.swap, [a, b]) }

    public mutating func rxx(_ a: Int, _ b: Int, _ theta: Double) {
        apply(.rxx, [a, b], angles: [theta])
    }

    public mutating func rzz(_ a: Int, _ b: Int, _ theta: Double) {
        apply(.rzz, [a, b], angles: [theta])
    }

    /// Toffoli.
    public mutating func ccx(_ c1: Int, _ c2: Int, _ target: Int) {
        apply(.ccx, [target], controls: [c1, c2])
    }

    /// Versión controlada de cualquier compuerta.
    public mutating func controlled(_ kind: GateKind, controls: [Int],
                                    target: Int, angles: [Double] = []) {
        apply(kind, [target], controls: controls, angles: angles)
    }

    public mutating func cphase(_ control: Int, _ target: Int, _ lambda: Double) {
        apply(.p, [target], controls: [control], angles: [lambda])
    }

    // MARK: - Estructura y medición

    public mutating func barrier() { apply(.barrier, []) }
    public mutating func reset(_ q: Int) { apply(.reset, [q]) }

    public mutating func measure(_ qubit: Int, into bit: Int) {
        precondition(qubits.contains(qubit), "Cúbit \(qubit) fuera de rango")
        precondition(bit >= 0, "El bit clásico no puede ser negativo")
        measurements.append(QubitMeasurement(qubits: [qubit], classicalBits: [bit]))
        clbitCount = max(clbitCount, bit + 1)
    }

    /// Mide todos los cúbits en el bit clásico del mismo índice.
    public mutating func measureAll() {
        let all = Array(qubits)
        measurements.append(QubitMeasurement(qubits: all, classicalBits: all))
        clbitCount = max(clbitCount, qubitCount)
    }

    public var hasMeasurements: Bool { !measurements.isEmpty }

    // MARK: - Composición

    /// Añade otro circuito al final, opcionalmente remapeando sus cúbits.
    public mutating func append(_ other: QuantumCircuit, on mapping: [Int]? = nil) {
        let map = mapping ?? Array(other.qubits)
        precondition(map.count >= other.qubitCount,
                     "El mapeo necesita \(other.qubitCount) cúbits")
        for placed in other.placedGates {
            let gate = placed.gate
            apply(Gate(gate.kind,
                       targets: gate.targets.map { map[$0] },
                       controls: gate.controls.map { map[$0] },
                       angles: gate.angles))
        }
        for m in other.measurements {
            measurements.append(
                QubitMeasurement(qubits: m.qubits.map { map[$0] }, classicalBits: m.classicalBits)
            )
            clbitCount = max(clbitCount, (m.classicalBits.max() ?? -1) + 1)
        }
    }

    /// Revisa el circuito antes de enviarlo a ejecutar.
    public func validate() throws {
        guard qubitCount > 0 else { throw CircuitError.emptyCircuit }
        for placed in placedGates {
            let gate = placed.gate
            if let expected = gate.kind.targetCount, gate.targets.count != expected {
                throw CircuitError.wrongTargetCount(
                    gate: gate.kind, expected: expected, got: gate.targets.count
                )
            }
            if gate.kind.angleCount != gate.angles.count {
                throw CircuitError.wrongAngleCount(
                    gate: gate.kind, expected: gate.kind.angleCount, got: gate.angles.count
                )
            }
            if Set(gate.qubits).count != gate.qubits.count {
                throw CircuitError.repeatedQubit(gate: gate.kind)
            }
        }
    }
}
