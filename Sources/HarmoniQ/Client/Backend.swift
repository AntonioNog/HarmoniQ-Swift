import Foundation

/// Servicio remoto donde HarmoniQ ejecuta los circuitos.
///
/// HarmoniQ es independiente del proveedor: el lenguaje de circuitos, la
/// validación, el export a OpenQASM y el análisis de resultados no dependen de
/// ningún servidor. Un `Backend` describe a dónde se envía la ejecución.
public struct Backend: Sendable, Equatable, Hashable {
    public let name: String
    public let baseURL: URL

    public init(name: String, baseURL: URL) {
        self.name = name
        self.baseURL = baseURL
    }

    /// Crea un backend a partir de una URL en texto.
    ///
    /// Devuelve `nil` si la cadena no es una URL absoluta: `URL(string:)` acepta
    /// cadenas vacías y rutas relativas, que aquí no sirven como destino.
    public init?(name: String, url: String) {
        guard let parsed = URL(string: url),
              parsed.scheme != nil,
              let host = parsed.host, !host.isEmpty
        else { return nil }
        self.init(name: name, baseURL: parsed)
    }

    /// La plataforma de PlanQ. Backend de referencia y el que viene listo.
    public static let planq = Backend(
        name: "PlanQ",
        baseURL: URL(string: "https://api-planq.dev.com.pro")!
    )
}

extension Backend: CustomStringConvertible {
    public var description: String { "\(name) (\(baseURL.absoluteString))" }
}
