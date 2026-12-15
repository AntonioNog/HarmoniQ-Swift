import Foundation

/// Cliente de la API de HarmoniQ.
///
/// Se crea con `HarmoniQ.connect(apiKey:)` o `HarmoniQ.signIn(email:password:)`.
public final class HarmoniQClient: CircuitRunner, @unchecked Sendable {
    public let configuration: HarmoniQConfiguration
    private let transport: Transport

    /// Perfil de la cuenta (requiere sesión).
    public let account: AccountEndpoint
    /// Gestión de API keys (requiere sesión).
    public let apiKeys: APIKeysEndpoint
    /// Saldo de créditos (requiere sesión).
    public let credits: CreditsEndpoint
    /// Espacios de trabajo y pool de tokens (requiere sesión).
    public let workspaces: WorkspacesEndpoint
    /// Circuitos guardados (requiere sesión).
    public let circuits: CircuitsEndpoint
    /// Trabajos asíncronos (requiere sesión).
    public let jobs: JobsEndpoint

    init(configuration: HarmoniQConfiguration) {
        self.configuration = configuration
        let transport = Transport(configuration: configuration)
        self.transport = transport
        self.account = AccountEndpoint(transport: transport)
        self.apiKeys = APIKeysEndpoint(transport: transport)
        self.credits = CreditsEndpoint(transport: transport)
        self.workspaces = WorkspacesEndpoint(transport: transport)
        self.circuits = CircuitsEndpoint(transport: transport)
        self.jobs = JobsEndpoint(transport: transport)
    }

    /// Modo en el que quedó autenticado el cliente.
    public var credential: Credential { configuration.credential }

    private var logger: HarmoniQLogHandler { configuration.logger }

    // MARK: - Ejecutar

    /// Ejecuta un circuito con control fino de los parámetros.
    ///
    /// Con API key cobra al saldo de la key; con sesión, al espacio de trabajo.
    /// El atajo `run(_:shots:on:)` llega por `CircuitRunner`.
    @discardableResult
    public func run(_ circuit: QuantumCircuit, options: RunOptions) async throws -> RunResult {
        let prepared = try prepare(circuit, options: options)
        let body = SimulationBody(circuit: prepared, options: options)
        let path = try executionPath()
        let counts = prepared.gateCounts

        logger.note("ejecución", "enviando circuito a \(options.service?.rawValue ?? "el servicio por omisión")", [
            ("cúbits", "\(prepared.qubitCount)"),
            ("compuertas", "\(prepared.placedGates.count) (\(counts.single) de 1 cúbit, \(counts.multi) de varios)"),
            ("profundidad", "\(prepared.depth)"),
            ("disparos", "\(options.shots)"),
            ("base", options.basis.rawValue),
            ("ruta", path)
        ], level: .info)

        let started = Date()
        do {
            let response: SimulationResponse = try await transport.send(.post, path, body: body)
            let result = response.asRunResult(elapsed: Date().timeIntervalSince(started))

            let cima = result.counts.ranked.prefix(3)
                .map { "\($0.outcome) \(Int($0.probability * 100))%" }
                .joined(separator: " · ")
            logger.success("ejecución", "circuito ejecutado", [
                ("estado", result.status),
                ("duración", Format.duration(result.elapsed)),
                ("resultados", result.counts.outcomes.count == 0 ? "ninguno" : cima),
                ("trabajo", result.jobID ?? "sin id")
            ])
            if result.counts.isEmpty {
                logger.warn("ejecución", "el servidor no devolvió conteos", [
                    ("posible causa", "el circuito no trae mediciones o el servicio las descartó")
                ])
            }
            return result
        } catch let error as HarmoniQError {
            logger.failure("ejecución", "no se pudo ejecutar el circuito", [
                ("causa", error.localizedDescription),
                ("sugerencia", Self.hint(for: error))
            ])
            throw error
        }
    }

    /// Qué hacer ante cada error, en una línea.
    static func hint(for error: HarmoniQError) -> String {
        switch error {
        case .invalidAPIKey:
            return "revisa que la key esté activa y completa (empieza con qk_live_ o qk_test_)"
        case .insufficientCredits:
            return "recarga créditos o reduce los disparos y los cúbits"
        case .forbidden:
            return "la credencial no cubre esta operación; revisa el espacio de trabajo"
        case .notFound:
            return "revisa el identificador y la URL base"
        case .invalidRequest:
            return "el servidor rechazó el cuerpo; revisa cúbits, disparos y servicio"
        case .rateLimited:
            return "espera y reintenta; sube maxRetries si es frecuente"
        case .serverError:
            return "fallo del servidor, reintentable"
        case .unexpectedStatus:
            return "respuesta inesperada; revisa la ruta y la versión de la API"
        case .transport:
            return "revisa la conexión y la URL base"
        case .decoding:
            return "la respuesta cambió de forma; avisa al equipo de backend"
        case .invalidCircuit:
            return "corrige el circuito antes de enviarlo"
        case .missingCredential:
            return "usa HarmoniQ.connect(apiKey:) o HarmoniQ.signIn(email:password:)"
        case .invalidBaseURL:
            return "revisa la URL del backend"
        case .encoding:
            return "no se pudo serializar la petición"
        }
    }

    /// Estima el costo sin ejecutar ni cobrar. Requiere API key.
    public func estimate(_ circuit: QuantumCircuit,
                         shots: Int = 1024,
                         on service: Service? = nil) async throws -> CreditQuote {
        let body = CreditQuoteBody(servicio: service?.rawValue,
                                   shots: shots,
                                   numQubits: circuit.qubitCount)
        let raw: JSONValue = try await transport.send(.post, "/api-keys/calculate-credits", body: body)
        let quote = CreditQuote(raw: raw)
        logger.success("costo", "estimación obtenida", [
            ("cúbits", "\(circuit.qubitCount)"),
            ("disparos", "\(shots)"),
            ("servicio", service?.rawValue ?? "por omisión"),
            ("créditos", quote.credits.map { "\($0)" } ?? "no reportado por el servidor")
        ])
        return quote
    }

    // MARK: - Validación

    /// Comprueba que la credencial sirve, sin gastar créditos.
    ///
    /// Usa la estimación de costo, que el servidor responde sin cobrar.
    /// Lanza `HarmoniQError.invalidAPIKey` si la rechaza.
    public func validateCredential() async throws {
        do {
            switch configuration.credential {
            case .none:
                throw HarmoniQError.missingCredential
            case .apiKey:
                let body = CreditQuoteBody(servicio: nil, shots: 1, numQubits: 1)
                _ = try await transport.send(.post, "/api-keys/calculate-credits",
                                             body: body, as: JSONValue.self)
                logger.success("credencial", "API key válida", [
                    ("backend", configuration.backend.name),
                    ("clave", configuration.credential.redactedDescription),
                    ("costo de validar", "ninguno")
                ])
            case .bearer:
                let user = try await account.me()
                logger.success("credencial", "sesión válida", [
                    ("usuario", user.displayName),
                    ("correo", user.email)
                ])
            }
        } catch let error as HarmoniQError {
            logger.failure("credencial", "la credencial no sirve", [
                ("causa", error.localizedDescription),
                ("sugerencia", Self.hint(for: error))
            ])
            throw error
        }
    }

    /// Igual que `validateCredential()` pero devolviendo un booleano.
    public func isCredentialValid() async -> Bool {
        do { try await validateCredential(); return true }
        catch { return false }
    }

    // MARK: - Interno

    private func prepare(_ circuit: QuantumCircuit, options: RunOptions) throws -> QuantumCircuit {
        do { try circuit.validate() }
        catch {
            logger.failure("circuito", "el circuito no pasó la validación local", [
                ("causa", error.localizedDescription),
                ("nota", "no se gastó ninguna llamada ni crédito")
            ])
            throw HarmoniQError.invalidCircuit(underlying: error)
        }

        guard options.autoMeasure, !circuit.hasMeasurements else { return circuit }
        logger.note("circuito", "el circuito no medía nada; se miden todos los cúbits",
                    [("cúbits", "\(circuit.qubitCount)")], level: .info)
        var copy = circuit
        copy.measureAll()
        return copy
    }

    private func executionPath() throws -> String {
        switch configuration.credential {
        case .apiKey: return "/api-keys/backends"
        case .bearer: return "/backends/simulate"
        case .none: throw HarmoniQError.missingCredential
        }
    }
}
