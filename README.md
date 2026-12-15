# HarmoniQ · Swift

[![Pruebas](https://github.com/AntonioNog/HarmoniQ-Swift/actions/workflows/test.yml/badge.svg)](https://github.com/AntonioNog/HarmoniQ-Swift/actions/workflows/test.yml)

[Python](https://github.com/AntonioNog/HarmoniQ-Python) · [C++](https://github.com/AntonioNog/HarmoniQ-CPP) · [JavaScript](https://github.com/AntonioNog/HarmoniQ-JavaScript) · [Swift](https://github.com/AntonioNog/HarmoniQ-Swift)

Crea y simula circuitos con Swift Package Manager. El ejemplo local genera muestras de un par de Bell sin credenciales.

```swift
import HarmoniQ

let sim = HarmoniQ.local(seed: 42)
let run = try await sim.run(.bell, shots: 1024)
print(run.counts)
```

Ejecuta `swift test` desde la raíz con Xcode y Swift 5.9 o posterior. Para la extensión de grupos de clases consulta la edición Python.

## Formato nativo · [HQC 1](HQC.md)

Guarda el circuito en **.hqc** para editarlo como texto o en **.hqcj** para intercambiar JSON. Ambas opciones conservan las posiciones de la rejilla. No requieren OpenQASM ni un servicio remoto. La exportación OpenQASM sigue disponible para herramientas externas.

## Instalación

Xcode ▸ **File ▸ Add Package Dependencies…**

```
https://github.com/AntonioNog/HarmoniQ-Swift.git
```

O en tu `Package.swift`:

```swift
.package(url: "https://github.com/AntonioNog/HarmoniQ-Swift.git", branch: "main")
```

Swift 5.9 · iOS 16 · macOS 13 · tvOS 16 · watchOS 9 · visionOS 1. Sin dependencias externas.

## Empezar: tres líneas

```swift
import HarmoniQ

let q = try await HarmoniQ.connect(apiKey: "qk_live_…")
let run = try await q.run(.bell, shots: 1024)
print(run.counts)
```

```
11 │████████████████████████████████  50.1% (513)
00 │███████████████████████████████   49.9% (511)
```

`connect` valida la credencial contra el backend antes de devolverte el cliente,
así que una key equivocada falla ahí y no a mitad de un experimento. La
validación **no consume créditos**.

## Escribir circuitos

```swift
let circuito = QuantumCircuit(qubits: 3) {
    $0.h(0)
    $0.cx(0, 1)
    $0.ccx(0, 1, 2)
    $0.measureAll()
}

print(circuito.diagram())
```

```
q0 ├──H────●────●──┤
q1 ├───────X────●──┤
q2 ├────────────X──┤
meas: 0,1,2
```

Compuertas: `x y z h s t sdg tdg sx sxdg i`, rotaciones `rx ry rz phase u`,
de varios cúbits `cx cz swap rxx rzz ccx cphase`, y
`controlled(_:controls:target:)` para cualquier versión controlada. Más
`barrier`, `reset`, `measure(_:into:)` y `measureAll()`.

Circuitos listos: `.bell`, `.ghz(n)`, `.uniform(n)`, `.qft(n)`, `.rotation(θ)`.

```swift
var registro = QuantumCircuit(qubits: 4)
registro.append(.bell, on: [2, 3])   // remapea los cúbits
try registro.validate()              // ángulos, objetivos y repetidos
```

Si ejecutas un circuito sin mediciones, HarmoniQ mide todos los cúbits por ti
(sin medición el motor no devuelve conteos). Se desactiva con
`RunOptions(autoMeasure: false)`.

## Leer resultados

`run.counts` trae el análisis incorporado:

```swift
run.counts.probabilities          // ["00": 0.499, "11": 0.501]
run.counts.mostLikely             // "11"
run.counts.ranked                 // ordenados por frecuencia
run.counts.marginal(keeping: [0]) // reduce a posiciones de bit
run.counts.expectationZ(bit: 0)   // ⟨Z⟩ en ese cúbit
run.counts.parity                 // paridad global
run.counts.entropy                // entropía de Shannon, en bits
run.counts.histogram()            // el gráfico de arriba
```

El índice 0 es el carácter de más a la izquierda de la cadena que devuelve el motor.

## Simulador local

HarmoniQ trae un simulador de vector de estado que corre en el dispositivo:
sin red, sin credenciales y sin costo. Es la forma de aprender, iterar y
escribir pruebas.

```swift
let sim = HarmoniQ.local(seed: 42)        // la semilla lo hace reproducible

let run = try await sim.run(.bell, shots: 1024)
print(run.counts)
```

A diferencia del backend remoto, además expone **el estado completo**:

```swift
let estado = try sim.statevector(.bell)

print(estado)                              // |00⟩ 0.7071 · |11⟩ 0.7071
estado.probability(of: "11")               // 0.5
estado.amplitude(of: "00")                 // Complex
estado.probabilityOfOne(qubit: 0)          // 0.5
estado.bloch(qubit: 0)                     // (0, 0, 0) ← señal de entrelazamiento
estado.norm                                // 1
```

El cúbit 0 es el carácter de más a la izquierda, la misma convención que
`Counts` y `measureAll()`.

Admite hasta 22 cúbits sin ruido (`LocalSimulator.maxQubits`) y 10 con ruido
(`LocalSimulator.maxNoisyQubits`); más allá lanza `CircuitError.tooManyQubits`.

### Ruido

El simulador modela ruido de verdad. Sin ruido evoluciona un **vector de
estado** (barato, hasta 22 cúbits); con ruido evoluciona una **matriz de
densidad** (exacta, hasta 10 cúbits). El camino se elige solo.

```swift
var options = RunOptions(shots: 2048)
options.noise = NoiseModel(
    depolarizingSingle: 0.001,   // error por compuerta de 1 cúbit
    depolarizingTwo: 0.01,       // error por compuerta de 2+ cúbits
    dephasing: 0.002,            // pérdida de coherencia
    amplitudeDamping: 0.001,     // decaimiento de |1⟩ a |0⟩
    readoutError: 0.01           // bit volteado al medir
)
let run = try await sim.run(.bell, options: options)
```

Y el estado mezclado queda disponible:

```swift
let rho = try sim.densityMatrix(.bell, noise: options.noise!)
rho.purity                       // 1 si es puro, menos con ruido
rho.probability(of: "01")        // fuga hacia resultados incorrectos
rho.bloch(qubit: 0)
rho.trace                        // siempre 1
```

Los parámetros físicos de iones atrapados que acepta el backend remoto también
actúan en local: si fijas `temperature`, `magneticFieldStability` o
`laserIntensityNoise` y no das un `NoiseModel` explícito, el simulador deriva
uno con `NoiseModel.trappedIon(...)`.

```swift
var options = RunOptions(shots: 1024)
options.magneticFieldStability = 0.98
options.temperature = 2.0            // milikelvin
let run = try await sim.run(circuito, options: options)
```

Esa traducción es la convención de HarmoniQ, con coeficientes que se calibran
mediante `TrappedIonCalibration`. **No reproduce número por número el modelo de
ningún backend remoto**: para que coincidan hay que calibrarla contra él.

Rendimiento medido: un GHZ de 20 cúbits sin ruido tarda 34 ms; con ruido, 10
cúbits tardan 74 ms. Los canales están implementados en forma cerrada por
bloques, y las pruebas verifican que coincidan con sus operadores de Kraus
dentro de 1e-12.

El simulador y el cliente remoto comparten el protocolo `CircuitRunner`, así que
el mismo código sirve para los dos:

```swift
func experimento(en runner: some CircuitRunner) async throws -> Counts {
    try await runner.run(.bell, shots: 1024).counts
}

try await experimento(en: HarmoniQ.local())              // en el dispositivo
try await experimento(en: HarmoniQ.connect(apiKey: k))   // en la plataforma
```

Soporta medición en base Z, X e Y: medir en otra base equivale a rotar antes de
muestrear, y el simulador lo hace por ti.

## Backends

```swift
// PlanQ, por omisión
let q = try await HarmoniQ.connect(apiKey: clave)

// Otro destino: tu servidor local, un staging, otro proveedor
let local = Backend(name: "Local", url: "http://localhost:8000")!
let dev = try await HarmoniQ.connect(apiKey: clave, backend: local)
```

Dentro de un backend, el **servicio** elige el procesador:

```swift
try await q.run(circuito, shots: 1024, on: .curiosity)
try await q.run(circuito, shots: 1024, on: .discovery)
try await q.run(circuito, shots: 1024, on: Service("ServicioNuevo"))
```

`Service` y `Backend` son tipos abiertos: cuando aparezca uno nuevo, funciona
sin actualizar la librería.

## Costo antes de ejecutar

```swift
let costo = try await q.estimate(circuito, shots: 4096, on: .discovery)
print(costo)                      // ≈ 12.5 créditos
```

El cobro lo decide el espacio de trabajo de la credencial: pool de tokens
compartido si es de equipo, créditos si es personal.

```swift
do {
    let run = try await q.run(circuito, shots: 8192)
} catch HarmoniQError.insufficientCredits(let detalle) {
    print("Sin saldo:", detalle ?? "")
} catch HarmoniQError.invalidAPIKey {
    print("Revisa la key")
}
```

## Control fino

```swift
var opciones = RunOptions(shots: 4096, service: .discovery)
opciones.method = .statevector
opciones.priority = .high
opciones.seed = 42
let run = try await q.run(circuito, options: opciones)
```

## Cuenta y plataforma

Con sesión se abren las operaciones de gestión del backend:

```swift
let q = try await HarmoniQ.signIn(email: "tú@correo.com", password: "…")

let yo = try await q.account.me()
let saldo = try await q.credits.balance()

for ws in try await q.workspaces.list() {
    let uso = try await q.workspaces.usage(id: ws.id)
    print(ws.name ?? ws.id, uso.consumedFraction ?? 0)
}

let guardado = try await q.circuits.save(circuito, name: "GHZ de 3")
let job = try await q.jobs.submit(circuitID: guardado.id, simulator: .curiosity)

let key = try await q.apiKeys.create(name: "CI")
print(key.fullKey ?? "")   // solo llega aquí: guárdala
```

## Viaje redondo con el compositor

Un circuito guardado desde Swift se abre en el compositor web, y lo que se armó
en el compositor vuelve a Swift listo para seguir trabajándolo.

```swift
// Guardar
let guardado = try await q.circuits.save(circuito, name: "GHZ de 3")

// Cargar de vuelta, ya como QuantumCircuit
var recuperado = try await q.circuits.load(id: guardado.id)

recuperado.x(0)                     // se puede seguir editando
try await sim.run(recuperado, shots: 1024)   // y simular en local
```

Se conserva la posición de cada compuerta en la rejilla, así que al volver a
guardarlo el compositor lo muestra igual que antes. Las columnas siguientes
continúan donde quedaron las restauradas.

Las mediciones se persisten como compuertas `measure` sobre su cúbit. Ese
formato no lleva el bit clásico de destino, de modo que **un mapeo distinto del
identidad no sobrevive al viaje**: `measure(0, into: 4)` vuelve como
`measure(0, into: 0)`. `measureAll()` viaja intacto.

Si la respuesta del servidor no trae las compuertas, `circuit()` lanza
`CircuitError.missingCircuitData` en lugar de devolver un circuito vacío;
`hasCircuitData` permite comprobarlo antes.

## HQC, el formato nativo

HQC es el formato propio de HarmoniQ para guardar, compartir y editar
circuitos. Dos superficies del mismo modelo, las dos **sin pérdida**: texto
(`.hqc`) para leer y editar a mano, JSON (`.hqcj`) para la web y las APIs. La
especificación está en [HQC.md](HQC.md).

```swift
let text = try HQC.toHQC(.bell, run: RunOptions(shots: 1024))
try text.write(toFile: "bell.hqc", atomically: true, encoding: .utf8)
```

```
harmoniq 1
circuit "Bell" qubits 2 clbits 2

h       q0 @0,0
cx      q0 -> q1 @1,0
measure q0 q1 -> c0 c1

run shots=1024 basis=Z method=auto priority=normal
```

Y de vuelta:

```swift
let documento = try HQC.fromHQC(text)
documento.circuit   // el circuito, con su rejilla intacta
documento.run       // RunOptions(shots: 1024, …)
```

El JSON lleva el mismo contenido, para la plataforma y el compositor:

```swift
try HQC.toHQCJSON(.bell)   // y HQC.fromHQCJSON(texto)
```

### Qué carga HQC que OpenQASM 2.0 no puede

| | OpenQASM 2.0 | HQC 1 |
|---|---|---|
| Rejilla del compositor (columna, fila) | no | sí |
| Parámetros de ruido | no | sí |
| Configuración de ejecución (disparos, base, servicio, semilla) | no | sí |
| Metadatos | no | sí |
| Vocabulario completo (`cxx`, `rccx`, `rc3x`, `cmult`, `phase_disk`, `q`) | no | sí |
| Lectura, no solo escritura | no la implementamos | sí |
| Ángulos que vuelven idénticos al doble original | no garantizado | sí |

Lo que HQC **no** mejora es la interoperabilidad: OpenQASM lo lee todo el
mundo y eso es efecto de red, no una propiedad del diseño. Por eso el puente a
OpenQASM se queda.

### Garantías, verificadas

- **Round-trip exacto.** Compuertas, controles, ángulos, mediciones y rejilla
  vuelven idénticos. Los ángulos, bit a bit: comprobado con 50 010 valores,
  subnormales y extremos incluidos.
- **El mismo archivo en los cuatro lenguajes**, byte por byte, en las dos
  superficies. Por eso la serialización JSON está definida en la
  especificación y no delegada a la librería del lenguaje: si se delegara,
  Python escribiría `1.0` donde JavaScript escribe `1`.
- **Cada puerto lee el archivo de los otros tres** y lo reescribe idéntico.
- **Errores con línea y columna.** Un archivo mal formado nunca produce un
  circuito a medias: o sale completo, o sale un error.

## OpenQASM, como puente

```swift
let qasm = try circuito.openQASM()
```

```qasm
OPENQASM 2.0;
include "qelib1.inc";
qreg q[2];
creg c[2];
h q[0];
cx q[0],q[1];
measure q[0] -> c[0];
measure q[1] -> c[1];
```

Los ángulos salen en notación de π (`rx(pi/2)`). Las compuertas sin equivalente
en OpenQASM 2.0 producen un error explícito, no una traducción equivocada.

## Registro: saber qué pasa

La librería cuenta lo que hace. Por omisión imprime en consola con nivel
`.info`: cada operación informa si salió bien o mal, con la causa y qué hacer.

```swift
let q = try await HarmoniQ.connect(apiKey: clave, logLevel: .debug)
```

```
HarmoniQ 19:33:11 · ejecución   enviando circuito a Curiosity
    cúbits       2
    compuertas   2 (1 de 1 cúbit, 1 de varios)
    profundidad  2
    disparos     1024
    ruta         /api-keys/backends
HarmoniQ 19:33:12 ✓ red         POST /api-keys/backends → 200
    duración     412 ms
    respuesta    1.2 KB
HarmoniQ 19:33:12 ✓ ejecución   circuito ejecutado
    estado       completed
    resultados   11 50% · 00 49%
```

Y cuando algo falla, dice la causa y la salida:

```
HarmoniQ 19:33:11 ✗ circuito    el circuito no pasó la validación local
    causa  La compuerta rx espera 1 ángulo(s) y recibió 0
    nota   no se gastó ninguna llamada ni crédito

HarmoniQ 19:33:12 ✗ ejecución   no se pudo ejecutar el circuito
    causa       Saldo insuficiente para ejecutar la simulación
    sugerencia  recarga créditos o reduce los disparos y los cúbits
```

Niveles: `.silent`, `.error`, `.warning`, `.info` (por omisión), `.debug`
(cada petición con ruta, tamaño y duración) y `.trace` (los cuerpos JSON,
recortados). Para callarla del todo: `configuration.logger = SilentLogger()`.
Para enviarla a tu sistema, implementa `HarmoniQLogHandler`; `MemoryLogger`
guarda los sucesos para adjuntarlos a un reporte.

**Las credenciales nunca se imprimen.** Una API key aparece como
`apiKey(qk_live_abc…)` y un token como `bearer(…)`, con una prueba que lo
verifica.

## Diagnóstico contra tu backend

Una llamada revisa que la librería y el servidor se entiendan:

```swift
let d = await q.diagnose(service: .curiosity)
print(d.report)
```

```
┌─ Diagnóstico de HarmoniQ 1.0.0
│  backend      PlanQ (https://api-planq.dev.com.pro)
│  credencial   apiKey(qk_live_abc…)
├─
│  ✓ Configuración        PlanQ · https://api-planq.dev.com.pro  (1 ms)
│  ✓ Credencial           API key aceptada  (284 ms)
│  ✓ Estimación de costo  ≈ 2.4 créditos por 128 disparos  (190 ms)
│  – Saldo                el endpoint de saldo requiere sesión
│  ✓ Ejecución real       8 disparos · resultado 10  (630 ms)
│  ✓ Orden de bits        coincide con el simulador local (cúbit 0 a la izquierda: 10)
├─
│  Todo en orden: la librería habla bien con el backend
└─
```

La revisión de **orden de bits** es la que más importa: ejecuta `x(0)` en dos
cúbits y compara el resultado del servidor con el del simulador local. Si no
coinciden, todos los resultados asimétricos salen invertidos y nadie lo nota,
porque los circuitos simétricos como Bell o GHZ dan lo mismo en ambas
convenciones.

`diagnose` ejecuta un circuito real de 2 cúbits y 8 disparos, que consume una
cantidad pequeña de créditos. Con `runLiveCircuit: false` se evita, a costa de
no verificar el orden de bits.

## Errores

`CircuitError` cubre la validación local del circuito. `HarmoniQError` cubre la
ejecución: `invalidAPIKey`, `insufficientCredits`, `forbidden`, `notFound`,
`invalidRequest`, `rateLimited(retryAfter:)`, `serverError`, `transport`,
`decoding`, `invalidCircuit`. Cada caso trae `statusCode` y `isRetryable`.

El cliente reintenta solo ante 429 y 5xx, con retroceso exponencial y
respetando `Retry-After`. Se ajusta en
`HarmoniQConfiguration(maxRetries:retryBaseDelay:)`.

## Diseño

- **El lenguaje no sabe de red.** Circuitos, simulador, OpenQASM y análisis de resultados
  funcionan sin servidor y se prueban sin él.
- **El proveedor es un detalle.** `Backend` describe a dónde se ejecuta; PlanQ
  es la implementación de referencia, no un supuesto del diseño.
- **Credenciales inmutables.** Un cliente nace autenticado; no hay estado
  mutable compartido.
- **Decodificación tolerante.** Campos nuevos o ausentes no rompen al cliente.
  Los enums expuestos (`Service`, `Backend`, `JobStatus`, `APIKeyStatus`) son abiertos.
- **Concurrencia.** El transporte es un `actor` y los modelos son `Sendable`.
  Compila sin advertencias con verificación estricta de concurrencia.

## Pruebas

```bash
swift test
```

162 pruebas cubren la construcción de circuitos, la aritmética de resultados, HQC, la
exportación a OpenQASM, el contrato de serialización con el servidor, el mapeo
de errores HTTP, la independencia de backend y la física del simulador local,
contrastada contra valores calculados a mano (sin²(θ/2) en rotaciones, tablas de
verdad, vectores de Bloch, QFT uniforme) y la de los canales de ruido
(despolarizante, desfase, amortiguamiento, lectura), verificados contra sus
operadores de Kraus y contra sus fórmulas analíticas, además del viaje redondo
de serialización con el compositor, el registro y el reporte de diagnóstico.

## Límites, sin adornos

- HQC no mejora la interoperabilidad y no pretende hacerlo: OpenQASM lo lee
  todo el ecosistema y eso es efecto de red. El puente a OpenQASM sigue ahí, y
  sigue siendo solo de salida: no hay lector de OpenQASM en ninguno de los
  cuatro puertos.
- Los ángulos parametrizados por nombre (`ry q0 angle=theta`) están reservados
  para HQC 2. La versión 1 los rechaza; no están implementados y no se simula
  que lo estén.
- El simulador local es un vector de estado denso. No hay ventaja cuántica
  aquí, es álgebra lineal, y su aleatoriedad es pseudoaleatoria, reproducible
  con semilla, no apta para criptografía.
- El modelo de ruido de iones atrapados es una convención de HarmoniQ,
  calibrable, que no reproduce número por número el de ningún backend remoto.

## Autoría

© 2026 José Antonio Noguerón Méndez. Todos los derechos reservados.

HarmoniQ es una librería independiente. PlanQ es el backend de referencia que
implementa, no su propietario.
