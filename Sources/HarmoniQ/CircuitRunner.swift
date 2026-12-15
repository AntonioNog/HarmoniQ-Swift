import Foundation

/// Algo capaz de ejecutar un circuito y devolver conteos.
///
/// Lo implementan el cliente remoto (`HarmoniQClient`) y el simulador local
/// (`LocalSimulator`), de modo que el mismo código sirve para probar en el
/// dispositivo y para correr en la plataforma.
///
/// ```swift
/// func experimento(en runner: some CircuitRunner) async throws -> Counts {
///     try await runner.run(.bell, shots: 1024).counts
/// }
/// ```
public protocol CircuitRunner: Sendable {
    func run(_ circuit: QuantumCircuit, options: RunOptions) async throws -> RunResult
}

extension CircuitRunner {
    /// Ejecuta con los parámetros más comunes.
    @discardableResult
    public func run(_ circuit: QuantumCircuit,
                    shots: Int = 1024,
                    on service: Service? = nil) async throws -> RunResult {
        var options = RunOptions.default
        options.shots = shots
        options.service = service
        return try await run(circuit, options: options)
    }
}
