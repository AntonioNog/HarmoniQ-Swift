import Foundation

/// Información del sistema que reporta el motor.
public struct SystemInfo: Codable, Sendable, Equatable {
    public let numQubits: Int?
    public let numClassicalBits: Int?
    public let gatesApplied: Int?
    public let singleQubitGates: Int?
    public let twoQubitGates: Int?
    public let priority: String?
}

/// Resultado de una ejecución.
public struct RunResult: Sendable {
    /// Conteos con todo su análisis: probabilidades, marginales, histograma.
    public let counts: Counts
    public let status: String
    public let jobID: String?
    public let measurementBasis: String?
    public let timestamp: String?
    public let systemInfo: SystemInfo?
    /// Métricas de hardware, de forma abierta.
    public let hardwareStats: [String: JSONValue]
    /// Cuánto tardó la llamada completa, medido en el cliente.
    public let elapsed: TimeInterval

    /// Atajo a las probabilidades.
    public var probabilities: [String: Double] { counts.probabilities }
    /// Atajo al resultado más frecuente.
    public var mostLikely: String? { counts.mostLikely }
}

extension RunResult: CustomStringConvertible {
    public var description: String {
        var lines = ["Estado: \(status)"]
        if let jobID { lines.append("Job: \(jobID)") }
        lines.append(counts.histogram())
        return lines.joined(separator: "\n")
    }
}

/// Respuesta cruda de simulación (`SimulationPersistedResult`).
struct SimulationResponse: Decodable, Sendable {
    let status: String?
    let counts: [String: Int]?
    let systemInfo: SystemInfo?
    let hardwareStats: [String: JSONValue]?
    let measurementBasis: String?
    let timestamp: String?
    let jobId: String?

    private enum CodingKeys: String, CodingKey {
        case status, counts, systemInfo, hardwareStats, measurementBasis, timestamp, jobId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        counts = try? container.decodeIfPresent([String: Int].self, forKey: .counts)
        systemInfo = try? container.decodeIfPresent(SystemInfo.self, forKey: .systemInfo)
        hardwareStats = try? container.decodeIfPresent([String: JSONValue].self, forKey: .hardwareStats)
        measurementBasis = try? container.decodeIfPresent(String.self, forKey: .measurementBasis)
        timestamp = try? container.decodeIfPresent(String.self, forKey: .timestamp)
        // El servidor puede enviar el id como texto o como número.
        if let text = try? container.decodeIfPresent(String.self, forKey: .jobId) {
            jobId = text
        } else if let value = try? container.decodeIfPresent(JSONValue.self, forKey: .jobId) {
            jobId = value.stringValue
        } else {
            jobId = nil
        }
    }

    func asRunResult(elapsed: TimeInterval) -> RunResult {
        RunResult(
            counts: Counts(counts ?? [:]),
            status: status ?? "unknown",
            jobID: jobId,
            measurementBasis: measurementBasis,
            timestamp: timestamp,
            systemInfo: systemInfo,
            hardwareStats: hardwareStats ?? [:],
            elapsed: elapsed
        )
    }
}

/// Costo estimado de una ejecución, sin cobrar.
public struct CreditQuote: Sendable, Equatable {
    /// Créditos estimados, cuando el servidor los expone.
    public let credits: Double?
    /// Respuesta completa, por si trae campos adicionales.
    public let raw: JSONValue

    init(raw: JSONValue) {
        self.raw = raw
        self.credits = raw["credits"]?.doubleValue
            ?? raw["cost"]?.doubleValue
            ?? raw["estimated_credits"]?.doubleValue
            ?? raw["total_credits"]?.doubleValue
    }
}

extension CreditQuote: CustomStringConvertible {
    public var description: String {
        credits.map { "≈ \($0) créditos" } ?? "costo no reportado"
    }
}
