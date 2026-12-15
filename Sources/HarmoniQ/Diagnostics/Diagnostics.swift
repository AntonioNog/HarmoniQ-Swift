import Foundation

/// Resultado de revisar la librería contra un backend real.
public struct Diagnostics: Sendable {

    public struct Check: Sendable {
        public let name: String
        public let passed: Bool
        /// Qué se observó, en una línea.
        public let detail: String
        public let duration: TimeInterval
        /// Si falla, nada más va a funcionar.
        public let critical: Bool
        /// Se omitió porque no aplica a esta credencial o configuración.
        public let skipped: Bool

        public init(name: String, passed: Bool, detail: String,
                    duration: TimeInterval, critical: Bool, skipped: Bool) {
            self.name = name
            self.passed = passed
            self.detail = detail
            self.duration = duration
            self.critical = critical
            self.skipped = skipped
        }

        var symbol: String {
            if skipped { return "–" }
            return passed ? "✓" : "✗"
        }
    }

    public let backend: String
    public let credential: String
    public let checks: [Check]

    public init(backend: String, credential: String, checks: [Check]) {
        self.backend = backend
        self.credential = credential
        self.checks = checks
    }

    public var allPassed: Bool { checks.allSatisfy { $0.passed || $0.skipped } }
    public var criticalFailures: [Check] { checks.filter { !$0.passed && !$0.skipped && $0.critical } }
    public var failures: [Check] { checks.filter { !$0.passed && !$0.skipped } }

    /// Reporte listo para imprimir o pegar en un issue.
    public var report: String {
        var lines = [
            "┌─ Diagnóstico de HarmoniQ \(HarmoniQ.version)",
            "│  backend      \(backend)",
            "│  credencial   \(credential)",
            "├─"
        ]
        let width = checks.map(\.name.count).max() ?? 0
        for check in checks {
            let name = check.name.padding(toLength: width, withPad: " ", startingAt: 0)
            let time = check.skipped ? "" : "  (\(Format.duration(check.duration)))"
            lines.append("│  \(check.symbol) \(name)  \(check.detail)\(time)")
        }
        lines.append("├─")
        if allPassed {
            lines.append("│  Todo en orden: la librería habla bien con el backend")
        } else {
            let criticos = criticalFailures.count
            lines.append("│  \(failures.count) revisión(es) fallaron, \(criticos) crítica(s)")
            for failure in failures {
                lines.append("│  → \(failure.name): \(failure.detail)")
            }
        }
        lines.append("└─")
        return lines.joined(separator: "\n")
    }
}

extension HarmoniQClient {

    /// Revisa de punta a punta que la librería funcione contra el backend.
    ///
    /// Comprueba la credencial, la ruta de ejecución, la estimación de costo y
    /// —lo más importante— que la **convención de orden de bits** del servidor
    /// coincida con la de la librería. Un desacuerdo ahí invierte en silencio
    /// todos los resultados asimétricos.
    ///
    /// - Parameter runLiveCircuit: ejecuta un circuito mínimo de 2 cúbits y 8
    ///   disparos contra el servicio. Consume una cantidad pequeña de créditos;
    ///   ponlo en `false` para evitarlo, a costa de no verificar el orden de bits.
    public func diagnose(service: Service? = nil,
                         runLiveCircuit: Bool = true) async -> Diagnostics {
        var checks: [Diagnostics.Check] = []

        func medir(_ name: String, critical: Bool = false,
                   _ work: () async throws -> String) async {
            let started = Date()
            do {
                let detail = try await work()
                checks.append(.init(name: name, passed: true, detail: detail,
                                    duration: Date().timeIntervalSince(started),
                                    critical: critical, skipped: false))
            } catch {
                let detail = (error as? HarmoniQError)?.localizedDescription
                    ?? error.localizedDescription
                checks.append(.init(name: name, passed: false, detail: detail,
                                    duration: Date().timeIntervalSince(started),
                                    critical: critical, skipped: false))
            }
        }

        func omitir(_ name: String, _ reason: String) {
            checks.append(.init(name: name, passed: true, detail: reason,
                                duration: 0, critical: false, skipped: true))
        }

        let esAPIKey: Bool
        switch configuration.credential {
        case .apiKey: esAPIKey = true
        case .bearer: esAPIKey = false
        case .none: esAPIKey = false
        }

        // 1. Configuración local, sin tocar la red.
        await medir("Configuración", critical: true) {
            guard configuration.credential != .none else {
                throw HarmoniQError.missingCredential
            }
            return "\(configuration.backend.name) · \(configuration.baseURL.absoluteString)"
        }

        // 2. Credencial.
        await medir("Credencial", critical: true) {
            try await self.validateCredential()
            return esAPIKey ? "API key aceptada" : "sesión iniciada"
        }

        // 3. Estimación de costo.
        if esAPIKey {
            await medir("Estimación de costo") {
                let quote = try await self.estimate(.bell, shots: 128, on: service)
                return quote.credits.map { "≈ \($0) créditos por 128 disparos" }
                    ?? "el servidor respondió sin un campo de créditos reconocible"
            }
        } else {
            omitir("Estimación de costo", "solo disponible con API key")
        }

        // 4. Saldo.
        if esAPIKey {
            omitir("Saldo", "el endpoint de saldo requiere sesión")
        } else {
            await medir("Saldo") {
                let balance = try await self.credits.balance()
                return "\(balance.balance) créditos"
            }
        }

        // 5 y 6. Ejecución real y convención de orden de bits.
        if runLiveCircuit {
            var circuito = QuantumCircuit(qubits: 2, name: "diagnóstico")
            circuito.x(0)
            circuito.measureAll()

            var observado: String?
            await medir("Ejecución real", critical: true) {
                let run = try await self.run(circuito, shots: 8, on: service)
                guard let dominante = run.counts.mostLikely else {
                    throw HarmoniQError.invalidRequest(detail: "el servidor no devolvió conteos")
                }
                observado = dominante
                return "\(run.counts.total) disparos · resultado \(dominante)"
            }

            if let observado {
                let local = Self.expectedOutcome(circuito) ?? "10"
                let coincide = observado == local
                checks.append(.init(
                    name: "Orden de bits",
                    passed: coincide,
                    detail: coincide
                        ? "coincide con el simulador local (cúbit 0 a la izquierda: \(local))"
                        : "DESACUERDO: local da \(local) y el servidor da \(observado); "
                          + "los resultados asimétricos salen invertidos",
                    duration: 0, critical: true, skipped: false
                ))
            } else {
                omitir("Orden de bits", "no se pudo ejecutar el circuito de prueba")
            }
        } else {
            omitir("Ejecución real", "desactivada por el llamador")
            omitir("Orden de bits", "requiere ejecutar un circuito")
        }

        let diagnostics = Diagnostics(
            backend: configuration.backend.description,
            credential: configuration.credential.redactedDescription,
            checks: checks
        )

        if diagnostics.allPassed {
            configuration.logger.success("diagnóstico", "todas las revisiones pasaron",
                                         [("backend", configuration.backend.name)])
        } else {
            configuration.logger.failure("diagnóstico",
                "\(diagnostics.failures.count) revisión(es) fallaron",
                diagnostics.failures.map { (key: $0.name, value: $0.detail) })
        }
        return diagnostics
    }
}

extension HarmoniQClient {
    /// Estado base más probable según el simulador local, sin muestrear.
    ///
    /// Es la referencia contra la que se compara la convención del servidor.
    static func expectedOutcome(_ circuit: QuantumCircuit) -> String? {
        guard let state = try? LocalSimulator().statevector(circuit) else { return nil }
        let probabilities = state.probabilities
        guard let index = probabilities.indices.max(by: { probabilities[$0] < probabilities[$1] })
        else { return nil }
        return Statevector.label(index, width: circuit.qubitCount)
    }
}
