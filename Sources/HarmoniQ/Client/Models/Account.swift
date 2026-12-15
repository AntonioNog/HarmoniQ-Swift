import Foundation

/// Usuario autenticado (`UserRead`).
public struct User: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let email: String
    public let firstName: String?
    public let lastName: String?
    public let username: String?
    public let isActive: Bool?
    public let isVerified: Bool?
    public let isSuperuser: Bool?

    public var displayName: String {
        let full = [firstName, lastName].compactMap { $0 }.joined(separator: " ")
        return full.isEmpty ? (username ?? email) : full
    }

    enum CodingKeys: String, CodingKey {
        case id, email, username
        case firstName = "first_name"
        case lastName = "last_name"
        case isActive = "is_active"
        case isVerified = "is_verified"
        case isSuperuser = "is_superuser"
    }
}

/// Respuesta del login.
struct BearerToken: Codable, Sendable {
    let accessToken: String
    let tokenType: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
    }
}

/// Estado de una API key. Abierto, por si el servidor añade estados.
public struct APIKeyStatus: RawRepresentable, Codable, Sendable, Hashable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let active = APIKeyStatus(rawValue: "active")
    public static let revoked = APIKeyStatus(rawValue: "revoked")
    public static let expired = APIKeyStatus(rawValue: "expired")
    public static let suspended = APIKeyStatus(rawValue: "suspended")

    public var isUsable: Bool { self == .active }
}

/// API key de desarrollador. `fullKey` solo llega al crearla.
public struct APIKey: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let name: String?
    public let description: String?
    public let keyPrefix: String?
    /// La clave completa; el servidor solo la entrega una vez, al crearla.
    public let fullKey: String?
    public let status: APIKeyStatus?
    public let createdAt: String?
    public let lastUsedAt: String?
    public let expiresAt: String?
    public let workspaceID: String?
    public let workspaceName: String?
    public let isSelected: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, description, status
        case keyPrefix = "key_prefix"
        case fullKey = "full_key"
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
        case expiresAt = "expires_at"
        case workspaceID = "workspace_id"
        case workspaceName = "workspace_name"
        case isSelected = "is_selected"
    }
}

struct APIKeyCreateBody: Encodable, Sendable {
    let name: String
    let description: String?
    let workspace_id: String?
}

/// Saldo de créditos de la cuenta.
public struct CreditBalance: Codable, Sendable, Equatable {
    public let balance: Double
    public let lastUpdated: String?

    enum CodingKeys: String, CodingKey {
        case balance
        case lastUpdated = "last_updated"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decode(Double.self, forKey: .balance) {
            balance = value
        } else if let text = try? container.decode(String.self, forKey: .balance),
                  let value = Double(text) {
            balance = value
        } else {
            balance = 0
        }
        lastUpdated = try? container.decodeIfPresent(String.self, forKey: .lastUpdated)
    }
}
