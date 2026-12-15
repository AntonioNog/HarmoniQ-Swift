import Foundation

/// HQC: el formato nativo de HarmoniQ para circuitos.
///
/// Dos serializaciones del mismo modelo, las dos sin pérdida: texto (.hqc)
/// para leer y editar a mano, JSON (.hqcj) para la web y las APIs. La
/// especificación completa está en HQC.md.
public enum HQC {
    public static let version = 1

    /// Denominadores que se escriben en notación de pi; cubren lo que aparece
    /// en circuitos reales, tercios y sextos incluidos.
    static let piDenominators = [1, 2, 3, 4, 6, 8, 12, 16]

    static let runKeys: Set<String> = ["shots", "basis", "method", "priority",
                                       "service", "seed", "workspace"]
    static let noiseKeys: Set<String> = ["depolarizing1", "depolarizing2", "dephasing",
                                         "damping", "readout"]
}

/// Archivo HQC mal formado, con línea y columna de lo que falló.
public struct HqcError: Error, LocalizedError, Equatable, Sendable {
    public let reason: String
    public let line: Int
    public let column: Int

    public init(_ reason: String, line: Int = 0, column: Int = 0) {
        self.reason = reason
        self.line = line
        self.column = column
    }

    public var errorDescription: String? {
        line > 0 ? "\(reason) (línea \(line), columna \(column))" : reason
    }

    public var hint: String {
        "revisa esa posición del archivo contra la especificación de HQC"
    }
}

/// Lo que trae un archivo HQC: el circuito y, si venían, sus acompañantes.
public struct HqcDocument: Sendable {
    public let circuit: QuantumCircuit
    public let run: RunOptions?
    public let noise: NoiseModel?
    public let meta: [String: String]

    public init(circuit: QuantumCircuit, run: RunOptions? = nil,
                noise: NoiseModel? = nil, meta: [String: String] = [:]) {
        self.circuit = circuit
        self.run = run
        self.noise = noise
        self.meta = meta
    }
}

// MARK: - Ángulos

extension HQC {
    /// La misma expresión que evalúa el lector, para que el round-trip sea exacto.
    static func piValue(_ numerator: Int, _ denominator: Int) -> Double {
        (Double(numerator) * Double.pi) / Double(denominator)
    }

    static func piText(_ numerator: Int, _ denominator: Int) -> String {
        let head = numerator == 1 ? "pi" : (numerator == -1 ? "-pi" : "\(numerator)*pi")
        return denominator == 1 ? head : "\(head)/\(denominator)"
    }

    static func formatG(_ value: Double, _ precision: Int) -> String {
        String(format: "%.\(precision)g", value)
    }

    /// Texto del ángulo que vuelve al mismo doble, exacto.
    ///
    /// Usa notación de pi solo cuando la reconstrucción coincide bit a bit; si
    /// no, el decimal más corto que round-trippea.
    public static func formatAngle(_ value: Double) throws -> String {
        if value == 0 { return "0" }
        guard value.isFinite else {
            throw HqcError("HQC no puede representar el ángulo \(value)")
        }
        for denominator in piDenominators {
            let scaled = value * Double(denominator) / Double.pi
            // El umbral se mira antes de redondear: con valores enormes el
            // producto se desborda y redondear infinito no da nada útil.
            guard scaled.isFinite, abs(scaled) <= 512.5 else { continue }
            let numerator = Int(scaled.rounded())
            if numerator == 0 { continue }
            if piValue(numerator, denominator) != value { continue }
            return piText(numerator, denominator)
        }
        for precision in 1...17 {
            let text = formatG(value, precision)
            if Double(text) == value { return text }
        }
        return formatG(value, 17)
    }

    /// Lee un ángulo en decimal o en notación de pi.
    public static func parseAngle(_ text: String, line: Int = 0,
                                  column: Int = 0) throws -> Double {
        let raw = text.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { throw HqcError("falta el ángulo", line: line, column: column) }

        if raw.contains("pi") {
            var body = raw
            var denominator = 1
            if let slash = body.firstIndex(of: "/") {
                let divisor = String(body[body.index(after: slash)...])
                    .trimmingCharacters(in: .whitespaces)
                body = String(body[..<slash])
                guard let parsed = Int(divisor) else {
                    throw HqcError("divisor inválido en \"\(raw)\"", line: line, column: column)
                }
                guard parsed != 0 else {
                    throw HqcError("divisor cero en \"\(raw)\"", line: line, column: column)
                }
                denominator = parsed
            }
            body = body.trimmingCharacters(in: .whitespaces)
            let numerator: Int
            if body == "pi" || body == "+pi" {
                numerator = 1
            } else if body == "-pi" {
                numerator = -1
            } else if body.hasSuffix("*pi"), let parsed = Int(body.dropLast(3)) {
                numerator = parsed
            } else {
                throw HqcError(
                    "ángulo inválido: \"\(raw)\"; se esperaba pi, -pi, k*pi o k*pi/n",
                    line: line, column: column)
            }
            return piValue(numerator, denominator)
        }

        guard let value = Double(raw), value.isFinite else {
            throw HqcError("ángulo inválido: \"\(raw)\"", line: line, column: column)
        }
        return value
    }
}

// MARK: - Escritura de texto

extension HQC {
    static func escapeText(_ text: String) -> String {
        var out = ""
        for character in text {
            if character == "\\" || character == "\"" { out.append("\\") }
            out.append(character)
        }
        return out
    }

    /// Serializa el circuito al texto .hqc.
    public static func toHQC(_ circuit: QuantumCircuit, run: RunOptions? = nil,
                             noise: NoiseModel? = nil,
                             meta: [String: String] = [:]) throws -> String {
        var lines = ["harmoniq \(version)"]

        var head = "circuit"
        if let name = circuit.name, !name.isEmpty { head += " \"\(escapeText(name))\"" }
        head += " qubits \(circuit.qubitCount) clbits \(circuit.clbitCount)"
        lines.append(head)

        if !meta.isEmpty {
            let pairs = meta.keys.sorted().map { "\($0)=\"\(escapeText(meta[$0]!))\"" }
            lines.append("meta " + pairs.joined(separator: " "))
        }

        lines.append("")

        let width = max(7, circuit.placedGates.map { $0.gate.kind.rawValue.count }.max() ?? 0)
        func pad(_ text: String) -> String {
            text.count < width ? text + String(repeating: " ", count: width - text.count) : text
        }

        for placed in circuit.placedGates {
            let gate = placed.gate
            var parts = [pad(gate.kind.rawValue)]
            var qubits = ""
            if !gate.controls.isEmpty {
                qubits = gate.controls.map { "q\($0)" }.joined(separator: " ") + " -> "
            }
            qubits += gate.targets.map { "q\($0)" }.joined(separator: " ")
            if !qubits.isEmpty { parts.append(qubits) }
            if gate.angles.count == 1 {
                parts.append("angle=" + (try formatAngle(gate.angles[0])))
            } else if !gate.angles.isEmpty {
                let angles = try gate.angles.map { try formatAngle($0) }
                parts.append("angles=" + angles.joined(separator: ","))
            }
            parts.append("@\(placed.column),\(placed.row)")
            lines.append(parts.joined(separator: " "))
        }

        for measurement in circuit.measurements {
            let qubits = measurement.qubits.map { "q\($0)" }.joined(separator: " ")
            let clbits = measurement.classicalBits.map { "c\($0)" }.joined(separator: " ")
            lines.append("\(pad("measure")) \(qubits) -> \(clbits)")
        }

        var runLine = ""
        if let run {
            runLine = "run shots=\(run.shots) basis=\(run.basis.rawValue)"
                + " method=\(run.method.rawValue) priority=\(run.priority.rawValue)"
            if let service = run.service { runLine += " service=\"\(escapeText(service.rawValue))\"" }
            if let seed = run.seed { runLine += " seed=\(seed)" }
            if let workspace = run.workspaceID {
                runLine += " workspace=\"\(workspace.uuidString.lowercased())\""
            }
        }
        var noiseLine = ""
        if let noise, !noise.isIdeal {
            let channels: [(String, Double)] = [
                ("depolarizing1", noise.depolarizingSingle),
                ("depolarizing2", noise.depolarizingTwo),
                ("dephasing", noise.dephasing),
                ("damping", noise.amplitudeDamping),
                ("readout", noise.readoutError),
            ]
            for (key, value) in channels where value != 0 {
                noiseLine += noiseLine.isEmpty ? "noise " : " "
                noiseLine += "\(key)=" + (try formatAngle(value))
            }
        }
        if !runLine.isEmpty || !noiseLine.isEmpty {
            lines.append("")
            if !runLine.isEmpty { lines.append(runLine) }
            if !noiseLine.isEmpty { lines.append(noiseLine) }
        }

        var out = lines.joined(separator: "\n")
        while out.hasSuffix("\n") { out.removeLast() }
        return out + "\n"
    }
}

// MARK: - Lectura de texto

extension HQC {
    static func stripComment(_ line: String) -> String {
        var inside = false
        var previous: Character = " "
        var out = ""
        for character in line {
            if character == "\"" && previous != "\\" {
                inside.toggle()
            } else if character == "#" && !inside {
                return out
            }
            out.append(character)
            previous = character
        }
        return out
    }

    static func readQuoted(_ body: String, line: Int,
                           column: Int) throws -> (String, String) {
        var out = ""
        var index = body.index(after: body.startIndex)
        while index < body.endIndex {
            let character = body[index]
            if character == "\\", body.index(after: index) < body.endIndex {
                out.append(body[body.index(after: index)])
                index = body.index(index, offsetBy: 2)
                continue
            }
            if character == "\"" {
                let rest = String(body[body.index(after: index)...])
                return (out, rest.trimmingCharacters(in: .whitespaces))
            }
            out.append(character)
            index = body.index(after: index)
        }
        throw HqcError("falta cerrar la comilla", line: line, column: column)
    }

    static func readInt(_ token: String, line: Int, column: Int) throws -> Int {
        guard let value = Int(token.trimmingCharacters(in: .whitespaces)) else {
            throw HqcError("se esperaba un entero y llegó \"\(token)\"",
                           line: line, column: column)
        }
        return value
    }

    static func readRegister(_ token: String, prefix: Character,
                             line: Int) throws -> Int {
        guard token.count > 1, token.first == prefix else {
            throw HqcError("se esperaba \(prefix)0, \(prefix)1, … y llegó \"\(token)\"",
                           line: line, column: 1)
        }
        return try readInt(String(token.dropFirst()), line: line, column: 1)
    }

    static func readPairs(_ rest: String, line: Int) throws -> [String: String] {
        var pairs: [String: String] = [:]
        var body = rest.trimmingCharacters(in: .whitespaces)
        while !body.isEmpty {
            guard let equals = body.firstIndex(of: "=") else {
                throw HqcError("se esperaba clave=valor y llegó \"\(body)\"",
                               line: line, column: 1)
            }
            let key = String(body[..<equals]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                throw HqcError("falta el nombre de la clave", line: line, column: 1)
            }
            var remainder = String(body[body.index(after: equals)...])
            while remainder.hasPrefix(" ") { remainder.removeFirst() }
            let value: String
            if remainder.hasPrefix("\"") {
                let (quoted, next) = try readQuoted(remainder, line: line, column: 1)
                value = quoted
                body = next
            } else if let space = remainder.firstIndex(of: " ") {
                value = String(remainder[..<space])
                body = String(remainder[remainder.index(after: space)...])
                    .trimmingCharacters(in: .whitespaces)
            } else {
                value = remainder
                body = ""
            }
            guard pairs[key] == nil else {
                throw HqcError("la clave \"\(key)\" aparece dos veces", line: line, column: 1)
            }
            pairs[key] = value
        }
        return pairs
    }

    /// Lee el texto .hqc y devuelve el circuito con lo que lo acompañe.
    public static func fromHQC(_ text: String) throws -> HqcDocument {
        var qubits: Int?
        var clbits: Int?
        var name: String?
        var placed: [PlacedGate] = []
        var measurements: [QubitMeasurement] = []
        var meta: [String: String] = [:]
        var run: RunOptions?
        var noise: NoiseModel?
        var seenHeader = false

        func autoColumn(_ gate: Gate) -> Int {
            let involved = gate.qubits.isEmpty ? Array(0..<(qubits ?? 0)) : gate.qubits
            var column = 0
            for previous in placed {
                let used = previous.gate.qubits.isEmpty
                    ? Array(0..<(qubits ?? 0)) : previous.gate.qubits
                if involved.contains(where: { used.contains($0) }) {
                    column = max(column, previous.column + 1)
                }
            }
            return column
        }

        let rawLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, raw) in rawLines.enumerated() {
            let number = index + 1
            let line = stripComment(String(raw)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if !seenHeader {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count == 2, parts[0] == "harmoniq" else {
                    throw HqcError(
                        "se esperaba la cabecera 'harmoniq \(version)' y llegó \"\(line)\"",
                        line: number, column: 1)
                }
                let fileVersion = try readInt(String(parts[1]), line: number, column: 10)
                guard fileVersion == version else {
                    throw HqcError(
                        "este lector entiende HQC \(version) y el archivo dice \(fileVersion)",
                        line: number, column: 10)
                }
                seenHeader = true
                continue
            }

            let keyword: String
            let rest: String
            if let space = line.firstIndex(of: " ") {
                keyword = String(line[..<space])
                rest = String(line[line.index(after: space)...])
            } else {
                keyword = line
                rest = ""
            }

            switch keyword {
            case "circuit":
                guard qubits == nil else {
                    throw HqcError("la línea 'circuit' aparece dos veces", line: number, column: 1)
                }
                var body = rest.trimmingCharacters(in: .whitespaces)
                if body.hasPrefix("\"") {
                    let (quoted, remainder) = try readQuoted(body, line: number, column: 9)
                    name = quoted
                    body = remainder
                }
                let tokens = body.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                var values: [String: Int] = [:]
                var position = 0
                while position < tokens.count {
                    let key = tokens[position]
                    guard key == "qubits" || key == "clbits" else {
                        throw HqcError("'circuit' no reconoce \"\(key)\"; usa qubits y clbits",
                                       line: number, column: 1)
                    }
                    guard position + 1 < tokens.count else {
                        throw HqcError("falta el valor de \"\(key)\"", line: number, column: 1)
                    }
                    values[key] = try readInt(tokens[position + 1], line: number, column: 1)
                    position += 2
                }
                guard let count = values["qubits"] else {
                    throw HqcError("'circuit' necesita 'qubits'", line: number, column: 1)
                }
                guard count > 0 else {
                    throw HqcError("el circuito necesita al menos un cúbit",
                                   line: number, column: 1)
                }
                qubits = count
                // Ausente vale lo mismo que qubits; cero es cero de verdad.
                clbits = values["clbits"]

            case "meta":
                guard meta.isEmpty else {
                    throw HqcError("la línea 'meta' aparece dos veces", line: number, column: 1)
                }
                meta = try readPairs(rest, line: number)

            case "run":
                guard run == nil else {
                    throw HqcError("la línea 'run' aparece dos veces", line: number, column: 1)
                }
                let pairs = try readPairs(rest, line: number)
                for key in pairs.keys where !runKeys.contains(key) {
                    throw HqcError(
                        "'run' no reconoce \"\(key)\"; usa \(runKeys.sorted().joined(separator: ", "))",
                        line: number, column: 1)
                }
                var options = RunOptions()
                if let shots = pairs["shots"] {
                    options.shots = try readInt(shots, line: number, column: 1)
                }
                if let basis = pairs["basis"] {
                    guard let parsed = Basis(rawValue: basis) else {
                        throw HqcError("base desconocida: \"\(basis)\"", line: number, column: 1)
                    }
                    options.basis = parsed
                }
                if let method = pairs["method"] {
                    guard let parsed = SimulationMethod(rawValue: method) else {
                        throw HqcError("método desconocido: \"\(method)\"",
                                       line: number, column: 1)
                    }
                    options.method = parsed
                }
                if let priority = pairs["priority"] {
                    guard let parsed = JobPriority(rawValue: priority) else {
                        throw HqcError("prioridad desconocida: \"\(priority)\"",
                                       line: number, column: 1)
                    }
                    options.priority = parsed
                }
                if let service = pairs["service"] { options.service = Service(service) }
                if let seed = pairs["seed"] {
                    options.seed = try readInt(seed, line: number, column: 1)
                }
                if let workspace = pairs["workspace"] {
                    guard let parsed = UUID(uuidString: workspace) else {
                        throw HqcError("el espacio de trabajo debe ser un UUID: \"\(workspace)\"",
                                       line: number, column: 1)
                    }
                    options.workspaceID = parsed
                }
                run = options

            case "noise":
                guard noise == nil else {
                    throw HqcError("la línea 'noise' aparece dos veces", line: number, column: 1)
                }
                let pairs = try readPairs(rest, line: number)
                for key in pairs.keys where !noiseKeys.contains(key) {
                    throw HqcError(
                        "'noise' no reconoce \"\(key)\"; usa \(noiseKeys.sorted().joined(separator: ", "))",
                        line: number, column: 1)
                }
                func channel(_ key: String) throws -> Double {
                    guard let raw = pairs[key] else { return 0 }
                    return try parseAngle(raw, line: number, column: 1)
                }
                noise = NoiseModel(
                    depolarizingSingle: try channel("depolarizing1"),
                    depolarizingTwo: try channel("depolarizing2"),
                    dephasing: try channel("dephasing"),
                    amplitudeDamping: try channel("damping"),
                    readoutError: try channel("readout"))

            case "measure":
                guard let arrow = rest.range(of: "->") else {
                    throw HqcError("'measure' necesita '->' entre cúbits y bits",
                                   line: number, column: 1)
                }
                let qubitTokens = rest[..<arrow.lowerBound]
                    .split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                let clbitTokens = rest[arrow.upperBound...]
                    .split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
                let qubitList = try qubitTokens.map { try readRegister($0, prefix: "q", line: number) }
                let clbitList = try clbitTokens.map { try readRegister($0, prefix: "c", line: number) }
                guard !qubitList.isEmpty else {
                    throw HqcError("'measure' no indica qué cúbits medir", line: number, column: 1)
                }
                guard qubitList.count == clbitList.count else {
                    throw HqcError(
                        "'measure' tiene \(qubitList.count) cúbit(s) y \(clbitList.count) bit(s)",
                        line: number, column: 1)
                }
                measurements.append(QubitMeasurement(qubits: qubitList,
                                                     classicalBits: clbitList))

            default:
                guard let kind = GateKind(rawValue: keyword) else {
                    throw HqcError("compuerta desconocida: \"\(keyword)\"",
                                   line: number, column: 1)
                }
                var body = rest
                var column: Int?
                var row = 0
                if let at = body.firstIndex(of: "@") {
                    let position = String(body[body.index(after: at)...])
                        .trimmingCharacters(in: .whitespaces)
                    guard let comma = position.firstIndex(of: ",") else {
                        throw HqcError("la posición se escribe @columna,fila",
                                       line: number, column: 1)
                    }
                    column = try readInt(String(position[..<comma]), line: number, column: 1)
                    row = try readInt(String(position[position.index(after: comma)...]),
                                      line: number, column: 1)
                    body = String(body[..<at])
                }

                var angles: [Double] = []
                var tokens: [String] = []
                for token in body.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init) {
                    if token.hasPrefix("angle=") || token.hasPrefix("angles=") {
                        guard let equals = token.firstIndex(of: "=") else { continue }
                        let values = String(token[token.index(after: equals)...])
                        angles = try values.split(separator: ",", omittingEmptySubsequences: false)
                            .map { try parseAngle(String($0), line: number, column: 1) }
                    } else {
                        tokens.append(token)
                    }
                }

                let joined = tokens.joined(separator: " ")
                var controls: [Int] = []
                var targets: [Int] = []
                if let arrow = joined.range(of: "->") {
                    controls = try joined[..<arrow.lowerBound]
                        .split(whereSeparator: { $0 == " " }).map {
                            try readRegister(String($0), prefix: "q", line: number)
                        }
                    targets = try joined[arrow.upperBound...]
                        .split(whereSeparator: { $0 == " " }).map {
                            try readRegister(String($0), prefix: "q", line: number)
                        }
                } else {
                    targets = try joined.split(whereSeparator: { $0 == " " }).map {
                        try readRegister(String($0), prefix: "q", line: number)
                    }
                }

                guard angles.count == kind.angleCount else {
                    throw HqcError(
                        "la compuerta \(keyword) necesita \(kind.angleCount) ángulo(s) y trae \(angles.count)",
                        line: number, column: 1)
                }

                let gate = Gate(kind, targets: targets, controls: controls, angles: angles)
                placed.append(PlacedGate(gate: gate,
                                         column: column ?? autoColumn(gate), row: row))
            }
        }

        guard seenHeader else {
            throw HqcError("el archivo está vacío; falta la cabecera 'harmoniq 1'",
                           line: 1, column: 1)
        }
        guard let count = qubits else {
            throw HqcError("falta la línea 'circuit'", line: 1, column: 1)
        }

        let circuit = QuantumCircuit(qubits: count, clbits: clbits ?? count,
                                     name: name, restoring: placed,
                                     measurements: measurements)
        return HqcDocument(circuit: circuit, run: run, noise: noise, meta: meta)
    }
}

// MARK: - JSON

extension HQC {
    /// Número canónico: entero sin punto, y si no, el decimal más corto exacto.
    static func jsonNumber(_ value: Double) throws -> String {
        guard value.isFinite else {
            throw HqcError("HQC no puede representar el número \(value)")
        }
        if value == value.rounded(.towardZero) && abs(value) < 1e16 {
            return String(Int(value))
        }
        for precision in 1...17 {
            let text = formatG(value, precision)
            if Double(text) == value { return text }
        }
        return formatG(value, 17)
    }

    /// Cadena canónica: escapa lo imprescindible y deja el resto en UTF-8.
    static func jsonString(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    /// Los arreglos de escalares van en una línea: se leen mucho mejor.
    static func jsonScalars(_ values: [Int]) -> String {
        "[" + values.map(String.init).joined(separator: ", ") + "]"
    }

    static func jsonScalars(_ values: [Double]) throws -> String {
        "[" + (try values.map { try jsonNumber($0) }).joined(separator: ", ") + "]"
    }

    /// Serializa el circuito al JSON .hqcj.
    ///
    /// La serialización está definida en la especificación, no delegada a
    /// JSONSerialization: así los cuatro puertos escriben el mismo archivo
    /// byte por byte.
    public static func toHQCJSON(_ circuit: QuantumCircuit, run: RunOptions? = nil,
                                 noise: NoiseModel? = nil,
                                 meta: [String: String] = [:]) throws -> String {
        var lines = ["{", "  \"harmoniq\": \(version),", "  \"circuit\": {"]

        var body: [String] = []
        if let name = circuit.name, !name.isEmpty {
            body.append("    \"name\": \(jsonString(name))")
        }
        body.append("    \"qubits\": \(circuit.qubitCount)")
        body.append("    \"clbits\": \(circuit.clbitCount)")

        if circuit.placedGates.isEmpty {
            body.append("    \"gates\": []")
        } else {
            var entries: [String] = []
            for placed in circuit.placedGates {
                let gate = placed.gate
                var fields = ["        \"kind\": \(jsonString(gate.kind.rawValue))",
                              "        \"targets\": \(jsonScalars(gate.targets))"]
                if !gate.controls.isEmpty {
                    fields.append("        \"controls\": \(jsonScalars(gate.controls))")
                }
                if !gate.angles.isEmpty {
                    fields.append("        \"angles\": \(try jsonScalars(gate.angles))")
                }
                fields.append("        \"column\": \(placed.column)")
                fields.append("        \"row\": \(placed.row)")
                entries.append("      {\n" + fields.joined(separator: ",\n") + "\n      }")
            }
            body.append("    \"gates\": [\n" + entries.joined(separator: ",\n") + "\n    ]")
        }

        if !circuit.measurements.isEmpty {
            let entries = circuit.measurements.map { measurement in
                "      {\n        \"qubits\": \(jsonScalars(measurement.qubits)),\n"
                    + "        \"clbits\": \(jsonScalars(measurement.classicalBits))\n      }"
            }
            body.append("    \"measurements\": [\n" + entries.joined(separator: ",\n") + "\n    ]")
        }

        lines.append(body.joined(separator: ",\n"))
        lines.append("  }")

        var tail: [String] = []
        if !meta.isEmpty {
            let pairs = meta.keys.sorted().map {
                "    \(jsonString($0)): \(jsonString(meta[$0]!))"
            }
            tail.append("  \"meta\": {\n" + pairs.joined(separator: ",\n") + "\n  }")
        }
        if let run {
            var pairs = ["    \"shots\": \(run.shots)",
                         "    \"basis\": \(jsonString(run.basis.rawValue))",
                         "    \"method\": \(jsonString(run.method.rawValue))",
                         "    \"priority\": \(jsonString(run.priority.rawValue))"]
            if let service = run.service {
                pairs.append("    \"service\": \(jsonString(service.rawValue))")
            }
            if let seed = run.seed { pairs.append("    \"seed\": \(seed)") }
            if let workspace = run.workspaceID {
                pairs.append("    \"workspace\": \(jsonString(workspace.uuidString.lowercased()))")
            }
            tail.append("  \"run\": {\n" + pairs.joined(separator: ",\n") + "\n  }")
        }
        if let noise, !noise.isIdeal {
            let channels: [(String, Double)] = [
                ("depolarizing1", noise.depolarizingSingle),
                ("depolarizing2", noise.depolarizingTwo),
                ("dephasing", noise.dephasing),
                ("damping", noise.amplitudeDamping),
                ("readout", noise.readoutError),
            ]
            var pairs: [String] = []
            for (key, value) in channels where value != 0 {
                pairs.append("    \(jsonString(key)): \(try jsonNumber(value))")
            }
            tail.append("  \"noise\": {\n" + pairs.joined(separator: ",\n") + "\n  }")
        }

        var document = lines.joined(separator: "\n")
        if !tail.isEmpty { document += ",\n" + tail.joined(separator: ",\n") }
        return document + "\n}\n"
    }

    /// Lee el JSON .hqcj y devuelve el circuito con lo que lo acompañe.
    ///
    /// Usa JSONDecoder y no JSONSerialization: esta última, en Linux, redondea
    /// los números al leerlos y rompía la exactitud que el formato promete.
    public static func fromHQCJSON(_ text: String) throws -> HqcDocument {
        guard let data = text.data(using: .utf8) else {
            throw HqcError("el documento no es UTF-8 válido")
        }
        let wire: WireDocument
        do {
            wire = try JSONDecoder().decode(WireDocument.self, from: data)
        } catch {
            throw HqcError("JSON inválido: \(error)")
        }
        guard wire.harmoniq == version else {
            throw HqcError("este lector entiende HQC \(version) y el archivo dice "
                + (wire.harmoniq.map { "\($0)" } ?? "nada"))
        }
        guard let body = wire.circuit else {
            throw HqcError("falta el objeto 'circuit'")
        }
        guard body.qubits > 0 else {
            throw HqcError("'circuit.qubits' debe ser un entero positivo")
        }

        var placed: [PlacedGate] = []
        for entry in body.gates ?? [] {
            guard let kind = GateKind(rawValue: entry.kind) else {
                throw HqcError("compuerta desconocida: \"\(entry.kind)\"")
            }
            let angles = entry.angles ?? []
            guard angles.count == kind.angleCount else {
                throw HqcError("la compuerta \(entry.kind) necesita \(kind.angleCount) ángulo(s)")
            }
            placed.append(PlacedGate(
                gate: Gate(kind, targets: entry.targets ?? [],
                           controls: entry.controls ?? [], angles: angles),
                column: entry.column ?? 0, row: entry.row ?? 0))
        }

        var measurements: [QubitMeasurement] = []
        for entry in body.measurements ?? [] {
            let qubitList = entry.qubits ?? []
            let clbitList = entry.clbits ?? qubitList
            guard qubitList.count == clbitList.count else {
                throw HqcError("una medición tiene distinto número de cúbits y de bits")
            }
            measurements.append(QubitMeasurement(qubits: qubitList, classicalBits: clbitList))
        }

        let circuit = QuantumCircuit(qubits: body.qubits, clbits: body.clbits ?? body.qubits,
                                     name: body.name, restoring: placed,
                                     measurements: measurements)

        var run: RunOptions?
        if let raw = wire.run {
            var options = RunOptions()
            if let shots = raw.shots { options.shots = shots }
            if let basis = raw.basis {
                guard let parsed = Basis(rawValue: basis) else {
                    throw HqcError("base desconocida: \"\(basis)\"")
                }
                options.basis = parsed
            }
            if let method = raw.method {
                guard let parsed = SimulationMethod(rawValue: method) else {
                    throw HqcError("método desconocido: \"\(method)\"")
                }
                options.method = parsed
            }
            if let priority = raw.priority {
                guard let parsed = JobPriority(rawValue: priority) else {
                    throw HqcError("prioridad desconocida: \"\(priority)\"")
                }
                options.priority = parsed
            }
            if let service = raw.service { options.service = Service(service) }
            if let seed = raw.seed { options.seed = seed }
            if let workspace = raw.workspace {
                guard let parsed = UUID(uuidString: workspace) else {
                    throw HqcError("el espacio de trabajo debe ser un UUID: \"\(workspace)\"")
                }
                options.workspaceID = parsed
            }
            run = options
        }

        var noise: NoiseModel?
        if let raw = wire.noise {
            noise = NoiseModel(depolarizingSingle: raw.depolarizing1 ?? 0,
                               depolarizingTwo: raw.depolarizing2 ?? 0,
                               dephasing: raw.dephasing ?? 0,
                               amplitudeDamping: raw.damping ?? 0,
                               readoutError: raw.readout ?? 0)
        }

        return HqcDocument(circuit: circuit, run: run, noise: noise,
                           meta: wire.meta ?? [:])
    }
}

// MARK: - Forma del documento JSON

extension HQC {
    struct WireDocument: Decodable {
        let harmoniq: Int?
        let circuit: WireCircuit?
        let meta: [String: String]?
        let run: WireRun?
        let noise: WireNoise?
    }

    struct WireCircuit: Decodable {
        let name: String?
        let qubits: Int
        let clbits: Int?
        let gates: [WireGate]?
        let measurements: [WireMeasurement]?
    }

    struct WireGate: Decodable {
        let kind: String
        let targets: [Int]?
        let controls: [Int]?
        let angles: [Double]?
        let column: Int?
        let row: Int?
    }

    struct WireMeasurement: Decodable {
        let qubits: [Int]?
        let clbits: [Int]?
    }

    struct WireRun: Decodable {
        let shots: Int?
        let basis: String?
        let method: String?
        let priority: String?
        let service: String?
        let seed: Int?
        let workspace: String?
    }

    struct WireNoise: Decodable {
        let depolarizing1: Double?
        let depolarizing2: Double?
        let dephasing: Double?
        let damping: Double?
        let readout: Double?
    }
}
