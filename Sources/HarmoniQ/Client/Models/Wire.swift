import Foundation

/// Compuerta tal como viaja al servidor.
struct GateWire: Codable, Sendable, Equatable {
    let name: GateKind
    let targets: [Int]
    let controls: [Int]?
    let angle: Double?
    let params: [Double]?

    init(_ gate: Gate) {
        name = gate.kind
        targets = gate.targets
        controls = gate.controls.isEmpty ? nil : gate.controls
        angle = gate.angles.first
        params = gate.angles.count > 1 ? gate.angles : nil
    }
}

/// Medición tal como viaja al servidor.
struct MeasurementWire: Codable, Sendable, Equatable {
    let qubits: [Int]
    let classicalBits: [Int]

    init(_ measurement: QubitMeasurement) {
        qubits = measurement.qubits
        classicalBits = measurement.classicalBits
    }
}

/// Cuerpo de `POST /backends/simulate` y `POST /api-keys/backends`.
struct SimulationBody: Codable, Sendable, Equatable {
    let gates: [GateWire]
    let numQubits: Int
    let shots: Int
    let measurements: [MeasurementWire]?
    let basis: Basis
    let simulationMethod: SimulationMethod
    let priority: JobPriority
    let seed: Int?
    let temperature: Double?
    let magneticFieldStability: Double?
    let laserIntensityNoise: Double?
    let servicio: String?
    let workspaceId: UUID?

    init(circuit: QuantumCircuit, options: RunOptions) {
        gates = circuit.placedGates.map { GateWire($0.gate) }
        numQubits = circuit.qubitCount
        shots = options.shots
        measurements = circuit.measurements.isEmpty
            ? nil
            : circuit.measurements.map(MeasurementWire.init)
        basis = options.basis
        simulationMethod = options.method
        priority = options.priority
        seed = options.seed
        temperature = options.temperature
        magneticFieldStability = options.magneticFieldStability
        laserIntensityNoise = options.laserIntensityNoise
        servicio = options.service?.rawValue
        workspaceId = options.workspaceID
    }
}

/// Cuerpo de `POST /api-keys/calculate-credits`.
struct CreditQuoteBody: Codable, Sendable, Equatable {
    let servicio: String?
    let shots: Int
    let numQubits: Int
}
