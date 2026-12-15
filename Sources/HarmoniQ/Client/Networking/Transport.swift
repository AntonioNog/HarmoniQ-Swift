import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum HTTPMethod: String, Sendable {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
}

/// Respuesta vacía, para endpoints que devuelven 204.
public struct EmptyResponse: Decodable, Sendable {
    public init() {}
    public init(from decoder: Decoder) throws {}
}

/// Capa HTTP: firma, reintentos, mapeo de errores y decodificación.
actor Transport {
    private let configuration: HarmoniQConfiguration
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var logger: HarmoniQLogHandler { configuration.logger }

    init(configuration: HarmoniQConfiguration) {
        self.configuration = configuration
        let sessionConfiguration = URLSessionConfiguration.default
        sessionConfiguration.timeoutIntervalForRequest = configuration.timeout
        self.session = URLSession(configuration: sessionConfiguration)
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    // MARK: - API interna

    func get<Response: Decodable & Sendable>(_ path: String,
                                             query: [String: String] = [:],
                                             as type: Response.Type = Response.self) async throws -> Response {
        let data = try await perform(method: .get, path: path, query: query, body: nil)
        return try decode(data)
    }

    func send<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        _ method: HTTPMethod, _ path: String, body: Body,
        query: [String: String] = [:], as type: Response.Type = Response.self
    ) async throws -> Response {
        let payload: Data
        do { payload = try encoder.encode(body) }
        catch { throw HarmoniQError.encoding(underlying: error) }
        let data = try await perform(method: method, path: path, query: query, body: payload)
        return try decode(data)
    }

    func send<Response: Decodable & Sendable>(
        _ method: HTTPMethod, _ path: String,
        query: [String: String] = [:], as type: Response.Type = Response.self
    ) async throws -> Response {
        let data = try await perform(method: method, path: path, query: query, body: nil)
        return try decode(data)
    }

    @discardableResult
    func sendIgnoringResponse(_ method: HTTPMethod, _ path: String,
                              query: [String: String] = [:]) async throws -> Data {
        try await perform(method: method, path: path, query: query, body: nil)
    }

    /// Cuerpo `application/x-www-form-urlencoded`, que exige el login OAuth2.
    func postForm<Response: Decodable & Sendable>(_ path: String, fields: [String: String],
                                                  as type: Response.Type = Response.self) async throws -> Response {
        let body = fields
            .map { "\(Self.escape($0.key))=\(Self.escape($0.value))" }
            .joined(separator: "&")
        let data = try await perform(method: .post, path: path, query: [:],
                                     body: Data(body.utf8),
                                     contentType: "application/x-www-form-urlencoded")
        return try decode(data)
    }

    /// Datos crudos, para descargas como el PDF de un job.
    func rawData(_ method: HTTPMethod, _ path: String, query: [String: String] = [:]) async throws -> Data {
        try await perform(method: method, path: path, query: query, body: nil)
    }

    // MARK: - Implementación

    private func decode<Response: Decodable>(_ data: Data) throws -> Response {
        if Response.self == EmptyResponse.self { return EmptyResponse() as! Response }
        if data.isEmpty, let empty = EmptyResponse() as? Response { return empty }
        do { return try decoder.decode(Response.self, from: data) }
        catch {
            logger.failure("decodificación", "la respuesta no coincide con \(Response.self)", [
                ("causa", error.localizedDescription),
                ("recibido", Self.truncate(String(data: data, encoding: .utf8) ?? "(binario)", limit: 300))
            ])
            throw HarmoniQError.decoding(underlying: error)
        }
    }

    private func perform(method: HTTPMethod, path: String, query: [String: String],
                         body: Data?, contentType: String = "application/json") async throws -> Data {
        let request = try buildRequest(method: method, path: path, query: query,
                                       body: body, contentType: contentType)
        let ruta = "\(method.rawValue) \(path)"

        logger.note("red", "enviando \(ruta)", [
            ("destino", configuration.backend.name),
            ("autenticación", Self.authDescription(configuration.credential)),
            ("cuerpo", body.map { Format.bytes($0.count) } ?? "vacío")
        ])
        if let body, let texto = String(data: body, encoding: .utf8) {
            logger.note("red", "cuerpo enviado", [("json", Self.truncate(texto))], level: .trace)
        }

        var attempt = 0
        while true {
            let started = Date()
            do {
                let (data, response) = try await dataTask(for: request)
                let elapsed = Date().timeIntervalSince(started)
                guard let http = response as? HTTPURLResponse else { return data }

                if (200..<300).contains(http.statusCode) {
                    logger.success("red", "\(ruta) → \(http.statusCode)", [
                        ("duración", Format.duration(elapsed)),
                        ("respuesta", Format.bytes(data.count))
                    ], level: .debug)
                    if let texto = String(data: data, encoding: .utf8), !texto.isEmpty {
                        logger.note("red", "cuerpo recibido",
                                    [("json", Self.truncate(texto))], level: .trace)
                    }
                    return data
                }

                let error = Self.mapError(status: http.statusCode, data: data, response: http)
                if error.isRetryable, attempt < configuration.maxRetries {
                    attempt += 1
                    logger.warn("red", "\(ruta) → \(http.statusCode), reintento \(attempt) de \(configuration.maxRetries)", [
                        ("motivo", error.localizedDescription)
                    ])
                    try await backoff(attempt: attempt, error: error)
                    continue
                }
                logger.failure("red", "\(ruta) → \(http.statusCode)", [
                    ("duración", Format.duration(elapsed)),
                    ("causa", error.localizedDescription),
                    ("reintentable", error.isRetryable ? "sí" : "no")
                ])
                throw error
            } catch let error as HarmoniQError {
                throw error
            } catch {
                if attempt < configuration.maxRetries {
                    attempt += 1
                    logger.warn("red", "fallo de red en \(ruta), reintento \(attempt) de \(configuration.maxRetries)", [
                        ("motivo", error.localizedDescription)
                    ])
                    try await backoff(attempt: attempt, error: nil)
                    continue
                }
                logger.failure("red", "no se pudo conectar con \(ruta)", [
                    ("destino", configuration.baseURL.absoluteString),
                    ("causa", error.localizedDescription)
                ])
                throw HarmoniQError.transport(underlying: error)
            }
        }
    }

    static func authDescription(_ credential: Credential) -> String {
        switch credential {
        case .none: return "ninguna"
        case .apiKey: return "API key"
        case .bearer: return "sesión"
        }
    }

    /// Recorta cuerpos largos para que la traza siga siendo legible.
    static func truncate(_ text: String, limit: Int = 600) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "… (\(text.count) caracteres)"
    }

    private func backoff(attempt: Int, error: HarmoniQError?) async throws {
        var delay = configuration.retryBaseDelay * pow(2, Double(attempt - 1))
        if case .rateLimited(let retryAfter) = error, let retryAfter { delay = retryAfter }
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
    }

    private func buildRequest(method: HTTPMethod, path: String, query: [String: String],
                              body: Data?, contentType: String) throws -> URLRequest {
        var text = configuration.baseURL.absoluteString
        if text.hasSuffix("/") { text.removeLast() }
        text += path.hasPrefix("/") ? path : "/" + path

        if !query.isEmpty {
            let items = query
                .sorted { $0.key < $1.key }
                .map { "\(Self.escape($0.key))=\(Self.escape($0.value))" }
                .joined(separator: "&")
            text += "?" + items
        }
        guard let url = URL(string: text) else {
            throw HarmoniQError.invalidBaseURL(text)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.timeoutInterval = configuration.timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        request.httpBody = body

        switch configuration.credential {
        case .none: break
        case .apiKey(let key): request.setValue(key, forHTTPHeaderField: "X-API-Key")
        case .bearer(let token): request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (field, value) in configuration.additionalHeaders {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }

    /// Envoltura por continuación: disponible en todas las plataformas, incluido Linux.
    private func dataTask(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let response {
                    continuation.resume(returning: (data ?? Data(), response))
                } else {
                    continuation.resume(throwing: URLError(.badServerResponse))
                }
            }
            task.resume()
        }
    }

    static func mapError(status: Int, data: Data, response: HTTPURLResponse) -> HarmoniQError {
        let problem = try? JSONDecoder().decode(ProblemDetails.self, from: data)
        let detail = problem?.detail ?? String(data: data, encoding: .utf8).flatMap {
            $0.isEmpty ? nil : $0
        }

        switch status {
        case 400:
            if let detail, detail.lowercased().contains("insufficient") {
                return .insufficientCredits(detail: detail)
            }
            return .invalidRequest(detail: detail)
        case 401:
            return .invalidAPIKey
        case 403:
            return .forbidden(detail: detail)
        case 404:
            return .notFound(detail: detail)
        case 422:
            return .invalidRequest(detail: detail)
        case 429:
            let header = response.value(forHTTPHeaderField: "Retry-After")
            return .rateLimited(retryAfter: header.flatMap(TimeInterval.init))
        case 500...599:
            return .serverError(status: status, detail: detail)
        default:
            return .unexpectedStatus(status: status, detail: detail)
        }
    }

    private static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
