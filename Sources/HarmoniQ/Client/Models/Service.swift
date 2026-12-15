import Foundation

/// Servicio o procesador donde corre el circuito.
///
/// Es un tipo abierto: el servidor puede añadir servicios sin que haya que
/// actualizar el SDK.
public struct Service: RawRepresentable, Codable, Sendable, Hashable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    // Procesadores de PlanQ
    public static let curiosity = Service("Curiosity")
    public static let discovery = Service("Discovery")
    public static let opportunity = Service("Opportunity")
}

/// Base de medición.
public enum Basis: String, Codable, Sendable, CaseIterable {
    case z = "Z", x = "X", y = "Y"
}

/// Prioridad del trabajo en la cola.
public enum JobPriority: String, Codable, Sendable, CaseIterable {
    case high, normal, low
}

/// Estrategia de simulación.
public enum SimulationMethod: String, Codable, Sendable, CaseIterable {
    case auto, full, tensor, stochastic, statevector
}

/// Parámetros de una ejecución. Los valores por omisión sirven para la mayoría.
public struct RunOptions: Sendable, Equatable {
    public var shots: Int
    public var service: Service?
    public var basis: Basis
    public var method: SimulationMethod
    public var priority: JobPriority
    public var seed: Int?
    public var temperature: Double?
    public var magneticFieldStability: Double?
    public var laserIntensityNoise: Double?
    public var workspaceID: UUID?
    /// Modelo de ruido del simulador local.
    ///
    /// Si es `nil` y se fijó alguno de los parámetros físicos de arriba, el
    /// simulador deriva el modelo con `NoiseModel.trappedIon(...)`. El backend
    /// remoto ignora este campo: allá manda el motor del servidor.
    public var noise: NoiseModel?
    /// Si el circuito no mide nada, mide todos los cúbits antes de ejecutar.
    /// Sin mediciones el motor no devuelve conteos.
    public var autoMeasure: Bool

    public init(shots: Int = 1024,
                service: Service? = nil,
                basis: Basis = .z,
                method: SimulationMethod = .auto,
                priority: JobPriority = .normal,
                seed: Int? = nil,
                temperature: Double? = nil,
                magneticFieldStability: Double? = nil,
                laserIntensityNoise: Double? = nil,
                workspaceID: UUID? = nil,
                noise: NoiseModel? = nil,
                autoMeasure: Bool = true) {
        self.shots = shots
        self.service = service
        self.basis = basis
        self.method = method
        self.priority = priority
        self.seed = seed
        self.temperature = temperature
        self.magneticFieldStability = magneticFieldStability
        self.laserIntensityNoise = laserIntensityNoise
        self.workspaceID = workspaceID
        self.noise = noise
        self.autoMeasure = autoMeasure
    }

    public static let `default` = RunOptions()
}
