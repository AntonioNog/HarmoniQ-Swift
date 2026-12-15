import Foundation

/// Número complejo mínimo, para no arrastrar dependencias.
public struct Complex: Equatable, Sendable {
    public var real: Double
    public var imaginary: Double

    public init(_ real: Double, _ imaginary: Double = 0) {
        self.real = real
        self.imaginary = imaginary
    }

    public static let zero = Complex(0, 0)
    public static let one = Complex(1, 0)
    public static let i = Complex(0, 1)

    /// Número de módulo 1 y fase `theta`.
    public static func phase(_ theta: Double) -> Complex {
        Complex(cos(theta), sin(theta))
    }

    /// Módulo al cuadrado: la probabilidad antes de normalizar.
    public var magnitudeSquared: Double { real * real + imaginary * imaginary }
    public var magnitude: Double { magnitudeSquared.squareRoot() }
    public var conjugate: Complex { Complex(real, -imaginary) }

    public static func + (a: Complex, b: Complex) -> Complex {
        Complex(a.real + b.real, a.imaginary + b.imaginary)
    }
    public static func - (a: Complex, b: Complex) -> Complex {
        Complex(a.real - b.real, a.imaginary - b.imaginary)
    }
    public static func * (a: Complex, b: Complex) -> Complex {
        Complex(a.real * b.real - a.imaginary * b.imaginary,
                a.real * b.imaginary + a.imaginary * b.real)
    }
    public static func * (a: Complex, s: Double) -> Complex {
        Complex(a.real * s, a.imaginary * s)
    }
    public static func / (a: Complex, s: Double) -> Complex {
        Complex(a.real / s, a.imaginary / s)
    }
}

extension Complex: CustomStringConvertible {
    public var description: String {
        if imaginary == 0 { return String(format: "%.4f", real) }
        let sign = imaginary < 0 ? "-" : "+"
        return String(format: "%.4f %@ %.4fi", real, sign, abs(imaginary))
    }
}

/// Matriz 2x2 de una compuerta de un cúbit.
struct Matrix2: Sendable {
    let a: Complex, b: Complex, c: Complex, d: Complex

    init(_ a: Complex, _ b: Complex, _ c: Complex, _ d: Complex) {
        self.a = a; self.b = b; self.c = c; self.d = d
    }
}
