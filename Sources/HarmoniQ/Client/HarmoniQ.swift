import Foundation

/// Punto de entrada de HarmoniQ.
///
/// ```swift
/// let q = try await HarmoniQ.connect(apiKey: "qk_live_…")
/// let run = try await q.run(.bell, shots: 1024)
/// print(run.counts)
/// ```
public enum HarmoniQ {

    /// Versión de la librería.
    public static let version = "1.0.0"

    /// Conecta con una API key y la valida contra el backend.
    ///
    /// - Parameters:
    ///   - apiKey: credencial del servicio.
    ///   - backend: dónde se ejecutan los circuitos. Por omisión, PlanQ.
    ///   - validate: comprueba la credencial antes de devolver el cliente, de
    ///     modo que un error salga aquí y no a mitad de un experimento. No
    ///     consume créditos.
    public static func connect(apiKey: String,
                               backend: Backend = .planq,
                               logLevel: LogLevel = .info,
                               validate: Bool = true) async throws -> HarmoniQClient {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            ConsoleLogger(level: logLevel).failure("credencial", "la API key viene vacía", [
                ("sugerencia", "pega la clave completa, empieza con qk_live_ o qk_test_")
            ])
            throw HarmoniQError.invalidAPIKey
        }

        let client = HarmoniQClient(
            configuration: HarmoniQConfiguration(backend: backend, credential: .apiKey(key),
                                                 logger: ConsoleLogger(level: logLevel))
        )
        if validate { try await client.validateCredential() }
        return client
    }

    /// Inicia sesión como usuario del backend y devuelve el cliente listo.
    public static func signIn(email: String, password: String,
                              backend: Backend = .planq,
                              logLevel: LogLevel = .info) async throws -> HarmoniQClient {
        let logger = ConsoleLogger(level: logLevel)
        let anonymous = Transport(
            configuration: HarmoniQConfiguration(backend: backend, credential: .none,
                                                 logger: logger)
        )
        let token: BearerToken = try await anonymous.postForm(
            "/auth/login", fields: ["username": email, "password": password]
        )
        logger.success("credencial", "sesión iniciada", [("correo", email)])
        return HarmoniQClient(
            configuration: HarmoniQConfiguration(backend: backend,
                                                 credential: .bearer(token.accessToken),
                                                 logger: logger)
        )
    }

    /// Cliente con un token de sesión ya obtenido.
    public static func client(bearerToken: String,
                              backend: Backend = .planq) -> HarmoniQClient {
        HarmoniQClient(
            configuration: HarmoniQConfiguration(backend: backend,
                                                 credential: .bearer(bearerToken))
        )
    }

    /// Cliente con configuración completa, para casos avanzados.
    public static func client(configuration: HarmoniQConfiguration) -> HarmoniQClient {
        HarmoniQClient(configuration: configuration)
    }

    /// Simulador que corre en el dispositivo: sin red, sin credenciales y sin costo.
    ///
    /// - Parameter seed: fija la semilla para que el muestreo sea reproducible.
    public static func local(seed: UInt64? = nil) -> LocalSimulator {
        LocalSimulator(seed: seed)
    }
}
