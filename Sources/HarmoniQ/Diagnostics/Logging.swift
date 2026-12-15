import Foundation

/// Cuánto detalle emite la librería.
///
/// Cada nivel incluye los anteriores: `.debug` también imprime errores.
public enum LogLevel: Int, Sendable, Comparable, CaseIterable {
    /// No imprime nada.
    case silent = 0
    /// Solo fallos.
    case error
    /// Fallos y avisos (reintentos, límites, pérdidas de fidelidad).
    case warning
    /// Lo anterior más el resultado de cada operación. Es el valor por omisión.
    case info
    /// Lo anterior más cada petición con su ruta, tamaño y duración.
    case debug
    /// Lo anterior más los cuerpos enviados y recibidos.
    case trace

    public static func < (a: LogLevel, b: LogLevel) -> Bool { a.rawValue < b.rawValue }

    var etiqueta: String {
        switch self {
        case .silent: return "silencio"
        case .error: return "error"
        case .warning: return "aviso"
        case .info: return "info"
        case .debug: return "debug"
        case .trace: return "traza"
        }
    }
}

/// Un suceso que la librería quiere contar.
public struct LogEvent: Sendable {
    public enum Outcome: Sendable {
        case success, failure, warning, neutral

        var symbol: String {
            switch self {
            case .success: return "✓"
            case .failure: return "✗"
            case .warning: return "!"
            case .neutral: return "·"
            }
        }
    }

    public let level: LogLevel
    public let outcome: Outcome
    /// De qué parte viene: `red`, `credencial`, `circuito`, `simulador`…
    public let category: String
    public let message: String
    /// Pares clave-valor en el orden en que conviene leerlos.
    public let details: [(key: String, value: String)]
    public let timestamp: Date

    public init(level: LogLevel, outcome: Outcome = .neutral, category: String,
                message: String, details: [(key: String, value: String)] = [],
                timestamp: Date = Date()) {
        self.level = level
        self.outcome = outcome
        self.category = category
        self.message = message
        self.details = details
        self.timestamp = timestamp
    }
}

/// Destino de los mensajes. Implementa el tuyo para mandarlos a tu sistema.
public protocol HarmoniQLogHandler: Sendable {
    func log(_ event: LogEvent)
}

/// Imprime en consola, alineado y legible.
public struct ConsoleLogger: HarmoniQLogHandler {
    public var level: LogLevel
    public var prefix: String
    public var showsTimestamp: Bool

    public init(level: LogLevel = .info, prefix: String = "HarmoniQ",
                showsTimestamp: Bool = true) {
        self.level = level
        self.prefix = prefix
        self.showsTimestamp = showsTimestamp
    }

    public func log(_ event: LogEvent) {
        guard level != .silent, event.level <= level else { return }

        var head = prefix
        if showsTimestamp { head += " " + Self.formatter.string(from: event.timestamp) }
        let category = event.category.padding(toLength: 11, withPad: " ", startingAt: 0)
        print("\(head) \(event.outcome.symbol) \(category) \(event.message)")

        guard !event.details.isEmpty else { return }
        let indent = String(repeating: " ", count: 4)
        let width = event.details.map(\.key.count).max() ?? 0
        for detail in event.details {
            let key = detail.key.padding(toLength: width, withPad: " ", startingAt: 0)
            print("\(indent)\(key)  \(detail.value)")
        }
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
}

/// No imprime nada. Útil en pruebas y en producción silenciosa.
public struct SilentLogger: HarmoniQLogHandler {
    public init() {}
    public func log(_ event: LogEvent) {}
}

/// Guarda los sucesos en memoria para revisarlos o adjuntarlos a un reporte.
public final class MemoryLogger: HarmoniQLogHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [LogEvent] = []
    public let level: LogLevel

    public init(level: LogLevel = .trace) { self.level = level }

    public func log(_ event: LogEvent) {
        guard level != .silent, event.level <= level else { return }
        lock.lock(); defer { lock.unlock() }
        storage.append(event)
    }

    public var events: [LogEvent] {
        lock.lock(); defer { lock.unlock() }
        return storage
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll()
    }
}

// MARK: - Atajos internos

extension HarmoniQLogHandler {
    func success(_ category: String, _ message: String,
                 _ details: [(key: String, value: String)] = [],
                 level: LogLevel = .info) {
        log(LogEvent(level: level, outcome: .success, category: category,
                     message: message, details: details))
    }

    func failure(_ category: String, _ message: String,
                 _ details: [(key: String, value: String)] = []) {
        log(LogEvent(level: .error, outcome: .failure, category: category,
                     message: message, details: details))
    }

    func warn(_ category: String, _ message: String,
              _ details: [(key: String, value: String)] = []) {
        log(LogEvent(level: .warning, outcome: .warning, category: category,
                     message: message, details: details))
    }

    func note(_ category: String, _ message: String,
              _ details: [(key: String, value: String)] = [],
              level: LogLevel = .debug) {
        log(LogEvent(level: level, outcome: .neutral, category: category,
                     message: message, details: details))
    }
}

/// Formatea tamaños y duraciones igual en toda la librería.
enum Format {
    static func bytes(_ count: Int) -> String {
        if count < 1024 { return "\(count) B" }
        let kilobytes = Double(count) / 1024
        if kilobytes < 1024 { return String(format: "%.1f KB", kilobytes) }
        return String(format: "%.1f MB", kilobytes / 1024)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        seconds < 1
            ? String(format: "%.0f ms", seconds * 1000)
            : String(format: "%.2f s", seconds)
    }
}
