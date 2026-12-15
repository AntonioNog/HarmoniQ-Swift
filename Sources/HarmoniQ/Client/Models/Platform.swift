import Foundation

/// Espacio de trabajo. Define contra qué bolsa se cobra: el pool de tokens del
/// equipo o los créditos personales.
public struct Workspace: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String?
    public let isPersonal: Bool?
    public let role: String?
    public let membersCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, role
        case isPersonal = "is_personal"
        case membersCount = "members_count"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid.uuidString
        } else {
            id = ""
        }
        name = try? container.decodeIfPresent(String.self, forKey: .name)
        isPersonal = try? container.decodeIfPresent(Bool.self, forKey: .isPersonal)
        role = try? container.decodeIfPresent(String.self, forKey: .role)
        membersCount = try? container.decodeIfPresent(Int.self, forKey: .membersCount)
    }
}

/// Consumo del espacio de trabajo: el pool de tokens y su periodo.
public struct WorkspaceUsage: Codable, Sendable, Equatable {
    public let usedTotal: Double?
    public let poolRemaining: Double?
    public let poolTotal: Double?
    public let monthlyCredits: Double?
    public let maxMembers: Int?
    public let periodStart: String?
    public let periodEnd: String?

    enum CodingKeys: String, CodingKey {
        case usedTotal = "used_total"
        case poolRemaining = "pool_remaining"
        case poolTotal = "pool_total"
        case monthlyCredits = "monthly_credits"
        case maxMembers = "max_members"
        case periodStart = "period_start"
        case periodEnd = "period_end"
    }

    /// Fracción del pool ya consumida, de 0 a 1.
    public var consumedFraction: Double? {
        guard let total = poolTotal, total > 0, let used = usedTotal else { return nil }
        return min(max(used / total, 0), 1)
    }
}

/// Estado de un trabajo asíncrono. Abierto a nuevos estados del servidor.
public struct JobStatus: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let queued = JobStatus(rawValue: "queued")
    public static let running = JobStatus(rawValue: "running")
    public static let completed = JobStatus(rawValue: "completed")
    public static let failed = JobStatus(rawValue: "failed")

    public var isTerminal: Bool { self == .completed || self == .failed }
}

/// Trabajo asíncrono enviado a la cola.
public struct QuantumJob: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let circuitID: String?
    public let simulatorName: String?
    public let status: JobStatus?
    public let shots: Int?
    public let executionTimeMS: Double?
    public let creditsConsumed: Double?
    public let errorMessage: String?
    public let createdAt: String?
    public let completedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, status, shots
        case circuitID = "circuit_id"
        case simulatorName = "simulator_name"
        case executionTimeMS = "execution_time_ms"
        case creditsConsumed = "credits_consumed"
        case errorMessage = "error_message"
        case createdAt = "created_at"
        case completedAt = "completed_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid.uuidString
        } else {
            id = ""
        }
        circuitID = try? container.decodeIfPresent(String.self, forKey: .circuitID)
        simulatorName = try? container.decodeIfPresent(String.self, forKey: .simulatorName)
        status = try? container.decodeIfPresent(JobStatus.self, forKey: .status)
        shots = try? container.decodeIfPresent(Int.self, forKey: .shots)
        executionTimeMS = try? container.decodeIfPresent(Double.self, forKey: .executionTimeMS)
        creditsConsumed = try? container.decodeIfPresent(Double.self, forKey: .creditsConsumed)
        errorMessage = try? container.decodeIfPresent(String.self, forKey: .errorMessage)
        createdAt = try? container.decodeIfPresent(String.self, forKey: .createdAt)
        completedAt = try? container.decodeIfPresent(String.self, forKey: .completedAt)
    }
}

struct JobCreateBody: Encodable, Sendable {
    let circuit_id: String
    let simulator_name: String
    let shots: Int
    let priority: JobPriority
    let basis: Basis
    let simulation_method: SimulationMethod
    let seed: Int?
}

// MARK: - Circuitos guardados

/// Compuerta en el formato de persistencia del compositor.
///
/// Viaja en los dos sentidos: al guardar desde Swift y al cargar lo que se
/// construyó en el compositor web.
struct PlacedGateWire: Codable, Sendable, Equatable {
    struct Qubits: Codable, Sendable, Equatable {
        let targets: [Int]
        let controls: [Int]?

        init(targets: [Int], controls: [Int]) {
            self.targets = targets
            self.controls = controls.isEmpty ? nil : controls
        }
    }

    struct Parameters: Codable, Sendable, Equatable {
        let theta: Double?
        let phi: Double?
        let lam: Double?
    }

    let type: GateKind
    let column: Int
    let row: Int
    let qubits: Qubits
    let parameters: Parameters?

    private enum CodingKeys: String, CodingKey {
        case type, column, row, qubits, parameters
    }

    init(_ placed: PlacedGate) {
        type = placed.gate.kind
        column = placed.column
        row = placed.row
        qubits = Qubits(targets: placed.gate.targets, controls: placed.gate.controls)
        let angles = placed.gate.angles
        parameters = angles.isEmpty ? nil : Parameters(
            theta: angles.count > 0 ? angles[0] : nil,
            phi: angles.count > 1 ? angles[1] : nil,
            lam: angles.count > 2 ? angles[2] : nil
        )
    }

    /// Una medición se persiste como compuerta `measure` sobre su cúbit.
    init(measuring qubit: Int, column: Int) {
        type = .measure
        self.column = column
        self.row = qubit
        qubits = Qubits(targets: [qubit], controls: [])
        parameters = nil
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(GateKind.self, forKey: .type)
        column = (try? container.decodeIfPresent(Int.self, forKey: .column)) .flatMap { $0 } ?? 0
        row = (try? container.decodeIfPresent(Int.self, forKey: .row)).flatMap { $0 } ?? 0
        qubits = (try? container.decodeIfPresent(Qubits.self, forKey: .qubits)).flatMap { $0 }
            ?? Qubits(targets: [], controls: [])
        parameters = (try? container.decodeIfPresent(Parameters.self, forKey: .parameters)).flatMap { $0 }
    }

    /// Ángulos en el orden que espera la compuerta, según cuántos consume.
    var angles: [Double] {
        guard let parameters else { return [] }
        switch type.angleCount {
        case 1: return [parameters.theta ?? 0]
        case 3: return [parameters.theta ?? 0, parameters.phi ?? 0, parameters.lam ?? 0]
        default: return []
        }
    }

    var placedGate: PlacedGate {
        PlacedGate(
            gate: Gate(type, targets: qubits.targets,
                       controls: qubits.controls ?? [], angles: angles),
            column: column,
            row: row
        )
    }
}

struct CircuitCreateBody: Encodable, Sendable {
    let name: String
    let num_qubits: Int
    let num_classical_bits: Int
    let num_columns: Int
    let gates: [PlacedGateWire]
    let description: String?
    let is_private: Bool

    init(circuit: QuantumCircuit, name: String, description: String?, isPrivate: Bool) {
        self.name = name
        self.num_qubits = circuit.qubitCount
        self.num_classical_bits = circuit.clbitCount

        var wires = circuit.placedGates.map(PlacedGateWire.init)
        // Las mediciones también se persisten, o el compositor abriría un
        // circuito sin ellas.
        let measurementColumn = circuit.depth
        for measurement in circuit.measurements {
            for qubit in measurement.qubits {
                wires.append(PlacedGateWire(measuring: qubit, column: measurementColumn))
            }
        }
        self.gates = wires
        self.num_columns = max(circuit.depth + (circuit.hasMeasurements ? 1 : 0), 1)
        self.description = description
        self.is_private = isPrivate
    }
}

/// Circuito guardado en la plataforma.
public struct StoredCircuit: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String?
    public let description: String?
    public let numQubits: Int?
    public let numClassicalBits: Int?
    public let numColumns: Int?
    public let isPrivate: Bool?
    public let createdAt: String?
    public let updatedAt: String?
    /// Compuertas tal como las guardó el compositor, si el servidor las envía.
    let gates: [PlacedGateWire]?

    enum CodingKeys: String, CodingKey {
        case id, name, description, gates
        case numQubits = "num_qubits"
        case numClassicalBits = "num_classical_bits"
        case numColumns = "num_columns"
        case isPrivate = "is_private"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .id) {
            id = text
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid.uuidString
        } else {
            id = ""
        }
        name = try? container.decodeIfPresent(String.self, forKey: .name)
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        numQubits = try? container.decodeIfPresent(Int.self, forKey: .numQubits)
        numClassicalBits = try? container.decodeIfPresent(Int.self, forKey: .numClassicalBits)
        numColumns = try? container.decodeIfPresent(Int.self, forKey: .numColumns)
        isPrivate = try? container.decodeIfPresent(Bool.self, forKey: .isPrivate)
        createdAt = try? container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try? container.decodeIfPresent(String.self, forKey: .updatedAt)
        gates = (try? container.decodeIfPresent([PlacedGateWire].self, forKey: .gates)).flatMap { $0 }
    }

    /// `true` si la respuesta trae las compuertas y se puede reconstruir.
    public var hasCircuitData: Bool { gates != nil && numQubits != nil }

    /// Reconstruye el circuito para seguir trabajándolo en Swift.
    ///
    /// Conserva la posición de cada compuerta en la rejilla, de modo que al
    /// volver a guardarlo el compositor lo muestre igual.
    ///
    /// Las mediciones se guardan como compuertas `measure` sobre su cúbit; ese
    /// formato no lleva el bit clásico de destino, así que al reconstruir se
    /// asigna el bit del mismo índice que el cúbit. Un mapeo distinto
    /// (`measure(0, into: 4)`) no sobrevive al viaje.
    public func circuit() throws -> QuantumCircuit {
        guard let gates, let numQubits, numQubits > 0 else {
            throw CircuitError.missingCircuitData
        }
        var placed: [PlacedGate] = []
        var measuredQubits: [Int] = []

        for wire in gates {
            if wire.type == .measure {
                measuredQubits.append(contentsOf: wire.qubits.targets)
            } else {
                placed.append(wire.placedGate)
            }
        }

        let measurements = measuredQubits.isEmpty ? [] : [
            QubitMeasurement(qubits: measuredQubits.sorted(),
                             classicalBits: measuredQubits.sorted())
        ]
        return QuantumCircuit(
            qubits: numQubits,
            clbits: numClassicalBits ?? numQubits,
            name: name,
            restoring: placed,
            measurements: measurements
        )
    }
}
