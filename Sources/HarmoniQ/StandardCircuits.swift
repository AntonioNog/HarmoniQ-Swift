import Foundation

/// Circuitos listos para usar: el camino más corto a un primer resultado.
extension QuantumCircuit {

    /// Par de Bell |Φ+⟩: 50% `00`, 50% `11`.
    public static var bell: QuantumCircuit {
        QuantumCircuit(qubits: 2, name: "Bell") {
            $0.h(0)
            $0.cx(0, 1)
            $0.measureAll()
        }
    }

    /// Estado GHZ de `qubits` cúbits entrelazados.
    public static func ghz(_ qubits: Int) -> QuantumCircuit {
        precondition(qubits >= 2, "GHZ necesita al menos 2 cúbits")
        return QuantumCircuit(qubits: qubits, name: "GHZ-\(qubits)") {
            $0.h(0)
            for q in 1..<qubits { $0.cx(q - 1, q) }
            $0.measureAll()
        }
    }

    /// Superposición uniforme sobre todos los estados.
    public static func uniform(_ qubits: Int) -> QuantumCircuit {
        QuantumCircuit(qubits: qubits, name: "Uniforme-\(qubits)") {
            $0.hAll()
            $0.measureAll()
        }
    }

    /// Transformada cuántica de Fourier, sin medición.
    public static func qft(_ qubits: Int, swaps: Bool = true) -> QuantumCircuit {
        QuantumCircuit(qubits: qubits, name: "QFT-\(qubits)") { circuit in
            for j in 0..<qubits {
                circuit.h(j)
                for k in (j + 1)..<qubits {
                    let angle = Double.pi / pow(2, Double(k - j))
                    circuit.cphase(k, j, angle)
                }
            }
            if swaps {
                for j in 0..<(qubits / 2) {
                    circuit.swap(j, qubits - 1 - j)
                }
            }
        }
    }

    /// Un cúbit rotado un ángulo arbitrario, para calibración rápida.
    public static func rotation(_ theta: Double) -> QuantumCircuit {
        QuantumCircuit(qubits: 1, name: "RY") {
            $0.ry(0, theta)
            $0.measureAll()
        }
    }
}
