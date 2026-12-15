import Foundation

/// Coeficientes que traducen los parámetros físicos de un sistema de iones
/// atrapados a probabilidades de error por compuerta.
///
/// Son valores de calibración, no constantes de la naturaleza: se ajustan
/// comparando contra el hardware o el motor remoto. Los valores por omisión
/// son un punto de partida razonable, no una medición.
public struct TrappedIonCalibration: Sendable, Equatable {
    /// Desfase por unidad de inestabilidad magnética (1 - estabilidad).
    public var dephasingPerUnitInstability: Double
    /// Error de dos cúbits por milikelvin de temperatura de los modos.
    public var twoQubitErrorPerMilliKelvin: Double
    /// Error de un cúbit por unidad de ruido relativo de intensidad láser.
    public var singleQubitErrorPerUnitLaserNoise: Double
    /// Amortiguamiento de amplitud por compuerta.
    public var amplitudeDampingPerGate: Double
    /// Probabilidad de leer mal un bit al medir.
    public var readoutError: Double

    public init(dephasingPerUnitInstability: Double = 0.05,
                twoQubitErrorPerMilliKelvin: Double = 0.002,
                singleQubitErrorPerUnitLaserNoise: Double = 0.02,
                amplitudeDampingPerGate: Double = 0,
                readoutError: Double = 0) {
        self.dephasingPerUnitInstability = dephasingPerUnitInstability
        self.twoQubitErrorPerMilliKelvin = twoQubitErrorPerMilliKelvin
        self.singleQubitErrorPerUnitLaserNoise = singleQubitErrorPerUnitLaserNoise
        self.amplitudeDampingPerGate = amplitudeDampingPerGate
        self.readoutError = readoutError
    }

    public static let `default` = TrappedIonCalibration()
}

/// Modelo de ruido del simulador local.
///
/// Las probabilidades se aplican por compuerta, a cada cúbit que la compuerta
/// toca. Una compuerta de dos o más cúbits usa `depolarizingTwo`; una de un
/// cúbit, `depolarizingSingle`.
///
/// ```swift
/// var options = RunOptions(shots: 2048)
/// options.noise = NoiseModel(depolarizingSingle: 0.001, depolarizingTwo: 0.01)
/// let run = try await HarmoniQ.local().run(circuito, options: options)
/// ```
public struct NoiseModel: Sendable, Equatable {
    /// Canal despolarizante tras cada compuerta de un cúbit.
    public var depolarizingSingle: Double
    /// Canal despolarizante tras cada compuerta de dos o más cúbits.
    public var depolarizingTwo: Double
    /// Desfase puro: pérdida de coherencia sin pérdida de población.
    public var dephasing: Double
    /// Amortiguamiento de amplitud: decaimiento de |1⟩ hacia |0⟩.
    public var amplitudeDamping: Double
    /// Probabilidad de voltear cada bit al leerlo.
    public var readoutError: Double

    public init(depolarizingSingle: Double = 0,
                depolarizingTwo: Double = 0,
                dephasing: Double = 0,
                amplitudeDamping: Double = 0,
                readoutError: Double = 0) {
        self.depolarizingSingle = max(0, min(1, depolarizingSingle))
        self.depolarizingTwo = max(0, min(1, depolarizingTwo))
        self.dephasing = max(0, min(1, dephasing))
        self.amplitudeDamping = max(0, min(1, amplitudeDamping))
        self.readoutError = max(0, min(1, readoutError))
    }

    /// Sin ruido: el simulador usa el camino rápido de vector de estado.
    public static let ideal = NoiseModel()

    /// `true` si no hay ningún canal activo.
    public var isIdeal: Bool {
        depolarizingSingle == 0 && depolarizingTwo == 0 &&
        dephasing == 0 && amplitudeDamping == 0 && readoutError == 0
    }

    /// Solo el error de lectura actúa; la evolución es unitaria.
    var affectsEvolution: Bool {
        depolarizingSingle > 0 || depolarizingTwo > 0 ||
        dephasing > 0 || amplitudeDamping > 0
    }

    /// Modelo derivado de los parámetros físicos de iones atrapados.
    ///
    /// - Parameters:
    ///   - temperature: temperatura de los modos de movimiento, en milikelvin.
    ///     Afecta sobre todo a las compuertas de dos cúbits.
    ///   - magneticFieldStability: de 0 a 1, donde 1 es un campo perfectamente
    ///     estable. La inestabilidad se traduce en desfase.
    ///   - laserIntensityNoise: ruido relativo de intensidad del láser, de 0 a
    ///     1. Se traduce en error de rotación en compuertas de un cúbit.
    ///
    /// La traducción es la convención de HarmoniQ, ajustable mediante
    /// `calibration`. No reproduce número por número el modelo de ningún
    /// backend remoto.
    public static func trappedIon(temperature: Double = 0,
                                  magneticFieldStability: Double = 1,
                                  laserIntensityNoise: Double = 0,
                                  calibration: TrappedIonCalibration = .default) -> NoiseModel {
        let instability = max(0, 1 - magneticFieldStability)
        return NoiseModel(
            depolarizingSingle: max(0, laserIntensityNoise) * calibration.singleQubitErrorPerUnitLaserNoise,
            depolarizingTwo: max(0, temperature) * calibration.twoQubitErrorPerMilliKelvin,
            dephasing: instability * calibration.dephasingPerUnitInstability,
            amplitudeDamping: calibration.amplitudeDampingPerGate,
            readoutError: calibration.readoutError
        )
    }
}

extension NoiseModel: CustomStringConvertible {
    public var description: String {
        if isIdeal { return "NoiseModel.ideal" }
        var parts: [String] = []
        if depolarizingSingle > 0 { parts.append(String(format: "despolarizante 1q %.4f", depolarizingSingle)) }
        if depolarizingTwo > 0 { parts.append(String(format: "despolarizante 2q %.4f", depolarizingTwo)) }
        if dephasing > 0 { parts.append(String(format: "desfase %.4f", dephasing)) }
        if amplitudeDamping > 0 { parts.append(String(format: "amortiguamiento %.4f", amplitudeDamping)) }
        if readoutError > 0 { parts.append(String(format: "lectura %.4f", readoutError)) }
        return parts.joined(separator: " · ")
    }
}
