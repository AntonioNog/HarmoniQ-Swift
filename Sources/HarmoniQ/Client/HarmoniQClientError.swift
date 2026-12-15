import Foundation

/// Error del SDK. Cada caso es accionable: dice qué pasó y qué hacer.
public enum HarmoniQError: Error, LocalizedError, Sendable {
    /// La URL base no es válida.
    case invalidBaseURL(String)
    /// La operación exige credencial y no hay ninguna configurada.
    case missingCredential
    /// La API key fue rechazada por el servidor.
    case invalidAPIKey
    /// Credencial válida pero sin permiso para esta operación.
    case forbidden(detail: String?)
    /// Saldo insuficiente de créditos o tokens para ejecutar.
    case insufficientCredits(detail: String?)
    /// El recurso no existe.
    case notFound(detail: String?)
    /// El servidor rechazó el cuerpo enviado.
    case invalidRequest(detail: String?)
    /// Límite de peticiones alcanzado.
    case rateLimited(retryAfter: TimeInterval?)
    /// Error del servidor (5xx) tras agotar reintentos.
    case serverError(status: Int, detail: String?)
    /// Cualquier otro estado HTTP no esperado.
    case unexpectedStatus(status: Int, detail: String?)
    /// Fallo de red o de transporte.
    case transport(underlying: Error)
    /// La respuesta no pudo decodificarse al tipo esperado.
    case decoding(underlying: Error)
    /// El cuerpo de la petición no pudo codificarse.
    case encoding(underlying: Error)
    /// El circuito no pasó la validación local antes de enviarse.
    case invalidCircuit(underlying: Error)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let value):
            return "La URL base no es válida: \(value)"
        case .missingCredential:
            return "Falta credencial: usa HarmoniQ.connect(apiKey:) o HarmoniQ.signIn(email:password:)"
        case .invalidAPIKey:
            return "La API key fue rechazada. Revisa que esté activa y bien copiada"
        case .forbidden(let detail):
            return detail ?? "La credencial no tiene permiso para esta operación"
        case .insufficientCredits(let detail):
            return detail ?? "Saldo insuficiente para ejecutar la simulación"
        case .notFound(let detail):
            return detail ?? "El recurso no existe"
        case .invalidRequest(let detail):
            return detail ?? "El servidor rechazó la petición"
        case .rateLimited(let retryAfter):
            if let seconds = retryAfter {
                return "Límite de peticiones alcanzado. Reintenta en \(Int(seconds)) s"
            }
            return "Límite de peticiones alcanzado"
        case .serverError(let status, let detail):
            return detail.map { "Error del servidor (\(status)): \($0)" } ?? "Error del servidor (\(status))"
        case .unexpectedStatus(let status, let detail):
            return detail.map { "HTTP \(status): \($0)" } ?? "HTTP \(status)"
        case .transport(let error):
            return "Error de red: \(error.localizedDescription)"
        case .decoding(let error):
            return "No se pudo leer la respuesta: \(error.localizedDescription)"
        case .encoding(let error):
            return "No se pudo codificar la petición: \(error.localizedDescription)"
        case .invalidCircuit(let error):
            return "Circuito inválido: \(error.localizedDescription)"
        }
    }

    /// Código HTTP cuando el error viene del servidor.
    public var statusCode: Int? {
        switch self {
        case .invalidAPIKey: return 401
        case .forbidden: return 403
        case .notFound: return 404
        case .insufficientCredits, .invalidRequest: return 400
        case .rateLimited: return 429
        case .serverError(let status, _), .unexpectedStatus(let status, _): return status
        default: return nil
        }
    }

    /// Indica si vale la pena reintentar la misma petición.
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .serverError, .transport: return true
        default: return false
        }
    }
}

/// Cuerpo de error estándar de FastAPI / RFC 7807.
public struct ProblemDetails: Codable, Sendable, Equatable {
    public let detail: String?
    public let title: String?
    public let type: String?
    public let status: Int?

    /// FastAPI a veces devuelve `detail` como objeto o arreglo; se normaliza a texto.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try? container.decodeIfPresent(String.self, forKey: .title)
        type = try? container.decodeIfPresent(String.self, forKey: .type)
        status = try? container.decodeIfPresent(Int.self, forKey: .status)
        if let text = try? container.decodeIfPresent(String.self, forKey: .detail) {
            detail = text
        } else if let value = try? container.decodeIfPresent(JSONValue.self, forKey: .detail) {
            detail = ProblemDetails.flatten(value)
        } else {
            detail = nil
        }
    }

    private static func flatten(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): return text
        case .array(let items): return items.compactMap(flatten).joined(separator: "; ")
        case .object(let dictionary):
            if let message = dictionary["msg"] ?? dictionary["message"] {
                return flatten(message)
            }
            return dictionary.map { "\($0.key): \(flatten($0.value) ?? "")" }.joined(separator: "; ")
        case .number(let number): return String(number)
        case .bool(let flag): return String(flag)
        case .null: return nil
        }
    }

    enum CodingKeys: String, CodingKey { case detail, title, type, status }
}
