import Foundation

/// Utilidad para leer listas que el servidor puede envolver en un objeto.
enum ListReader {
    static func list<T: Decodable>(_ raw: JSONValue, as type: T.Type = T.self) throws -> [T] {
        let candidate: JSONValue
        if raw.arrayValue != nil {
            candidate = raw
        } else if let object = raw.objectValue {
            let wrapped = ["items", "results", "data", "workspaces", "circuits", "jobs"]
                .compactMap { object[$0] }
                .first { $0.arrayValue != nil }
            candidate = wrapped ?? .array([])
        } else {
            candidate = .array([])
        }
        return try reencode(candidate, as: [T].self)
    }

    static func reencode<T: Decodable>(_ value: JSONValue, as type: T.Type = T.self) throws -> T {
        do {
            let data = try JSONEncoder().encode(value)
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw HarmoniQError.decoding(underlying: error)
        }
    }
}

// MARK: - Cuenta

public struct AccountEndpoint: Sendable {
    let transport: Transport

    /// Perfil del usuario autenticado.
    public func me() async throws -> User {
        try await transport.get("/auth/me")
    }
}

// MARK: - API keys

public struct APIKeysEndpoint: Sendable {
    let transport: Transport

    public func list() async throws -> [APIKey] {
        let raw: JSONValue = try await transport.get("/api-keys")
        return try ListReader.list(raw)
    }

    /// Crea una key. `fullKey` solo viene en esta respuesta: guárdala.
    public func create(name: String, description: String? = nil,
                       workspaceID: String? = nil) async throws -> APIKey {
        try await transport.send(
            .post, "/api-keys",
            body: APIKeyCreateBody(name: name, description: description, workspace_id: workspaceID)
        )
    }

    public func revoke(id: String) async throws {
        _ = try await transport.sendIgnoringResponse(.delete, "/api-keys/\(id)")
    }

    public func block(id: String) async throws -> APIKey {
        try await transport.send(.patch, "/api-keys/\(id)/block")
    }

    public func unblock(id: String) async throws -> APIKey {
        try await transport.send(.patch, "/api-keys/\(id)/unblock")
    }

    /// Tráfico de la key por ventana: `hour`, `day` o `week`.
    public func traffic(id: String, window: String = "day") async throws -> JSONValue {
        try await transport.get("/api-keys/\(id)/traffic", query: ["window": window])
    }

    /// Últimas simulaciones ejecutadas con esa key.
    public func recentJobs(id: String, limit: Int = 20) async throws -> [JSONValue] {
        let raw: JSONValue = try await transport.get(
            "/api-keys/\(id)/simulation-jobs", query: ["limit": String(limit)]
        )
        return raw.arrayValue ?? []
    }
}

// MARK: - Créditos

public struct CreditsEndpoint: Sendable {
    let transport: Transport

    /// Saldo de créditos de la cuenta.
    public func balance() async throws -> CreditBalance {
        try await transport.get("/payments/credit-balance")
    }
}

// MARK: - Espacios de trabajo

public struct WorkspacesEndpoint: Sendable {
    let transport: Transport

    public func list() async throws -> [Workspace] {
        let raw: JSONValue = try await transport.get("/workspaces/")
        return try ListReader.list(raw)
    }

    public func detail(id: String) async throws -> Workspace {
        let raw: JSONValue = try await transport.get("/workspaces/\(id)")
        return try ListReader.reencode(raw)
    }

    /// Consumo del pool de tokens del equipo.
    public func usage(id: String) async throws -> WorkspaceUsage {
        try await transport.get("/workspaces/\(id)/usage")
    }
}

// MARK: - Circuitos guardados

public struct CircuitsEndpoint: Sendable {
    let transport: Transport

    public func list(limit: Int = 50) async throws -> [JSONValue] {
        let raw: JSONValue = try await transport.get(
            "/backends/circuits", query: ["limit": String(limit)]
        )
        return raw.arrayValue ?? []
    }

    public func get(id: String) async throws -> StoredCircuit {
        try await transport.get("/backends/circuits/\(id)")
    }

    /// Carga un circuito guardado y lo devuelve listo para seguir trabajándolo.
    ///
    /// Cierra el viaje redondo: lo que se armó en el compositor web vuelve a
    /// Swift conservando la posición de cada compuerta.
    public func load(id: String) async throws -> QuantumCircuit {
        try await get(id: id).circuit()
    }

    /// Guarda un circuito de HarmoniQ en la plataforma.
    @discardableResult
    public func save(_ circuit: QuantumCircuit, name: String,
                     description: String? = nil, isPrivate: Bool = true) async throws -> StoredCircuit {
        let body = CircuitCreateBody(circuit: circuit, name: name,
                                     description: description, isPrivate: isPrivate)
        return try await transport.send(.post, "/backends/circuits", body: body)
    }

    public func delete(id: String) async throws {
        _ = try await transport.sendIgnoringResponse(.delete, "/backends/circuits/\(id)")
    }

    public func history(id: String) async throws -> [JSONValue] {
        let raw: JSONValue = try await transport.get("/backends/circuits/\(id)/history")
        return raw.arrayValue ?? []
    }
}

// MARK: - Trabajos asíncronos

public struct JobsEndpoint: Sendable {
    let transport: Transport

    /// Encola la ejecución de un circuito ya guardado.
    public func submit(circuitID: String, simulator: Service,
                       options: RunOptions = .default) async throws -> QuantumJob {
        let body = JobCreateBody(
            circuit_id: circuitID,
            simulator_name: simulator.rawValue,
            shots: options.shots,
            priority: options.priority,
            basis: options.basis,
            simulation_method: options.method,
            seed: options.seed
        )
        return try await transport.send(.post, "/backends/job", body: body)
    }

    /// Reporte PDF de un trabajo terminado.
    public func pdf(jobID: String) async throws -> Data {
        try await transport.rawData(.get, "/backends/job/\(jobID)/pdf")
    }
}
