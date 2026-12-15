import Foundation

/// Credencial con la que el cliente firma cada petición.
public enum Credential: Sendable, Equatable {
    case none
    /// API key de desarrollador (`qk_live_…` / `qk_test_…`), viaja en `X-API-Key`.
    case apiKey(String)
    /// Token de sesión, viaja en `Authorization: Bearer`.
    case bearer(String)

    var isPresent: Bool { self != .none }

    /// Oculta el secreto al imprimir.
    public var redactedDescription: String {
        switch self {
        case .none: return "none"
        case .apiKey(let key): return "apiKey(\(key.prefix(11))…)"
        case .bearer: return "bearer(…)"
        }
    }
}

/// Configuración del cliente.
public struct HarmoniQConfiguration: Sendable {
    /// Backend por omisión: la plataforma de PlanQ.
    public static var defaultBaseURL: URL { Backend.planq.baseURL }

    public var backend: Backend
    public var credential: Credential
    /// Reintentos ante 429 y 5xx.
    public var maxRetries: Int
    /// Espera base del retroceso exponencial, en segundos.
    public var retryBaseDelay: TimeInterval
    public var timeout: TimeInterval
    /// Cabeceras extra que se añaden a cada petición.
    public var additionalHeaders: [String: String]
    /// A dónde van los mensajes de la librería.
    ///
    /// Por omisión imprime en consola con nivel `.info`: cada operación
    /// informa si salió bien o mal. Para callarla, usa `SilentLogger()`.
    public var logger: HarmoniQLogHandler

    /// URL del backend activo.
    public var baseURL: URL { backend.baseURL }

    public init(backend: Backend = .planq,
                credential: Credential = .none,
                maxRetries: Int = 2,
                retryBaseDelay: TimeInterval = 0.5,
                timeout: TimeInterval = 120,
                additionalHeaders: [String: String] = [:],
                logger: HarmoniQLogHandler = ConsoleLogger()) {
        self.backend = backend
        self.credential = credential
        self.maxRetries = maxRetries
        self.retryBaseDelay = retryBaseDelay
        self.timeout = timeout
        self.additionalHeaders = additionalHeaders
        self.logger = logger
    }

    /// Copia con otro nivel de detalle en consola.
    public func logging(_ level: LogLevel) -> HarmoniQConfiguration {
        var copy = self
        copy.logger = ConsoleLogger(level: level)
        return copy
    }
}

extension HarmoniQConfiguration: CustomStringConvertible {
    public var description: String {
        "HarmoniQConfiguration(backend: \(backend.name), credential: \(credential.redactedDescription))"
    }
}
