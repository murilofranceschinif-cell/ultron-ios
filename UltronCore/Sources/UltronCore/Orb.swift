import Foundation

// Portado de OpenUltron, frontend/src/lib/orbStates.ts e neuralOrb.ts (Apache-2.0).

public enum OrbState: String, CaseIterable, Sendable {
    case idle, wake, listen, easy, normal, hard, tool, speak, success, error

    //  morph ring spin flow fire pulse heat ember ripple glitch bright core effort energy flush scatter
    var row: [Float] {
        switch self {
        case .idle: [0.00, 0.0, 0.35, 0.10, 0.10, 0.5, 0.00, 0.00, 0.0, 0, 0.85, 0.15, 0, 0.05, 0.00, 0.00]
        case .wake: [0.04, 0.0, 0.70, 0.20, 0.35, 1.0, 0.15, 0.00, 0.3, 0, 1.15, 0.45, 0, 0.60, 1.00, 0.00]
        case .listen: [0.08, 0.0, 0.45, 0.20, 0.20, 0.8, 0.05, 0.00, 1.0, 0, 1.00, 0.30, 0, 0.20, 0.00, 0.12]
        case .easy: [0.40, 0.0, 0.60, 0.35, 0.25, 1.0, 0.12, 0.00, 0.0, 0, 1.00, 0.35, 1, 0.30, 0.00, 0.00]
        case .normal: [0.70, 0.0, 1.00, 0.60, 0.50, 1.6, 0.35, 0.15, 0.0, 0, 1.10, 0.50, 2, 0.55, 0.00, 0.00]
        case .hard: [1.00, 0.0, 2.00, 1.10, 0.97, 2.8, 0.95, 1.00, 0.0, 0, 1.30, 1.00, 3, 0.80, 0.00, 0.00]
        case .tool: [0.35, 0.9, 1.20, 0.80, 0.45, 2.0, 0.35, 0.00, 0.0, 0, 1.10, 0.55, 0, 0.45, 0.00, 0.00]
        case .speak: [0.62, 0.0, 0.80, 0.50, 0.60, 1.6, 0.30, 0.10, 0.0, 0, 1.15, 0.60, 0, 0.60, 0.00, 0.00]
        case .success: [0.04, 0.0, 0.60, 0.30, 0.30, 1.0, 0.20, 0.00, 0.0, 0, 1.30, 0.70, 0, 0.80, 0.60, 0.00]
        case .error: [0.05, 0.0, 0.20, 0.10, 0.05, 0.3, 0.00, 0.00, 0.0, 1, 0.70, 0.10, 0, 0.00, 0.00, 0.45]
        }
    }
}

/// Os números que os shaders leem. A ordem e os tipos são iguais aos de `Uniforms` em `OrbShader.source`.
public struct OrbUniforms: Sendable {
    public var th: Float = 0, phi: Float = 0, yaw: Float = 0, pitch: Float = 0
    public var ringAng: Float = 0, swirl: Float = 0, time: Float = 0, vl: Float = 0
    public var amp: Float = 0, wk: Float = -1, breathe: Float = 0, morph: Float = 0
    public var ring: Float = 0, heat: Float = 0, bright: Float = 0, ripple: Float = 0
    public var scatter: Float = 0, energy: Float = 0, flush: Float = 0, ember: Float = 0
    public var emberPhase: Float = 0, radius: Float = 0, gain: Float = 1, kind: Float = 0
    public var center: Float = 0, size: Float = 0, scale: Float = 0, core: Float = 0
    public var glitch: Float = 0, wakeU: Float = -1, doneU: Float = -1, pad: Float = 0
}

/// O movimento da esfera: leva os parâmetros de um estado ao outro e monta a rede de sinapses.
public final class OrbEngine {
    static let tau = Float.pi * 2
    static let loop: Float = 24.2
    static let maxStrand = 200
    static let grainDensity: Float = 288_000 / (1080 * 1080)
    static let dustDensity: Float = 12_000 / (1080 * 1080)

    public let grains: Int
    public let dust: Int
    public private(set) var uniforms = OrbUniforms()
    /// Pontos das sinapses: x, y (em pixels), densidade, calor.
    public private(set) var points: [SIMD4<Float>] = []

    private var live = OrbState.idle.row
    private var state = OrbState.idle
    private var age: Float = 0
    private var time: Float = 0
    private var yaw: Float = 0, field: Float = 0, pulse: Float = 0, ringspin: Float = 0, swirl: Float = 0
    private let web = Web()

    public init(grains: Int = 60_000) {
        self.grains = grains
        dust = grains / 24
    }

    /// Três vetores por grão: direção e profundidade; brilho, atraso e posição no anel.
    public func grainData() -> [SIMD4<Float>] {
        var rnd = Mulberry(11)
        var out: [SIMD4<Float>] = []
        out.reserveCapacity(grains * 3)
        for i in 0..<grains {
            var v = SIMD3(rnd.gauss(), rnd.gauss(), rnd.gauss())
            v /= max(1e-6, (v * v).sum().squareRoot())
            out.append(SIMD4(v, pow(rnd.next(), 3) * 0.1))
            out.append(SIMD4(pow(rnd.next(), 2) * 0.9 + 0.1, pow(rnd.next(), 3), rnd.next(), rnd.next()))
            out.append(SIMD4(i % 2 == 0 ? 1 : 0, rnd.next(), rnd.gauss(), rnd.gauss()))
        }
        return out
    }

    public func dustData() -> [SIMD4<Float>] {
        var rnd = Mulberry(12)
        var out: [SIMD4<Float>] = []
        for _ in 0..<dust {
            out.append(SIMD4(rnd.next().squareRoot(), acos(rnd.next() * 2 - 1), rnd.next() * Self.tau, rnd.next() < 0.5 ? -1 : 1))
            out.append(SIMD4(rnd.next(), 0.6 + rnd.next() * 1.1, 0, 0))
            out.append(.zero)
        }
        return out
    }

    public var grainGain: Float { Self.grainDensity / (Float(grains) / (uniforms.size * uniforms.size)) }
    public var dustGain: Float { Self.dustDensity / (Float(dust) / (uniforms.size * uniforms.size)) }
    public var emberGain: Float { (12_000 / Float(dust)).squareRoot() }

    /// Avança `dt` segundos. `size` é o lado do quadro em pixels; `amp` a voz do ULTRON e `listen` a sua, de 0 a 1.
    public func step(_ next: OrbState, dt rawDt: Float, size: Float, amp: Float, listen: Float, sinceWake: Float, sinceDone: Float) {
        let dt = min(max(rawDt, 0), 0.1)
        if next != state {
            state = next
            age = 0
        }
        age += dt
        time += dt
        let k = 1 - exp(-dt / 0.32)
        let target = next.row
        for i in live.indices { live[i] += (target[i] - live[i]) * k }

        let (morph, ring, spin, flow) = (live[0], live[1], live[2], live[3])
        let heat = live[6]
        yaw += spin * 0.55 * dt
        field += flow * 0.32 * dt
        pulse += live[5] * dt
        ringspin += ring * 1.2 * dt
        swirl += spin * 0.3 * dt

        let th = Self.tau * time / Self.loop
        let a = min(1, max(0, amp)), vl = min(1, max(0, listen))
        let breathe = sin(10 * th)
        let wk: Float = sinceWake >= 0 && sinceWake <= 0.6 ? sinceWake / 0.6 : -1
        let pop: Float = wk >= 0 ? sin(.pi * wk) * 0.12 : 0
        let flash: Float = sinceDone >= 0 && sinceDone < 1.7 ? smooth(sinceDone / 0.18) * exp(-max(0, sinceDone - 0.18) / 0.35) : 0

        var u = OrbUniforms()
        u.th = th
        u.phi = Self.tau * field
        u.yaw = yaw
        u.pitch = 0.42 + 0.12 * sin(th)
        u.ringAng = ringspin * Self.tau
        u.swirl = swirl
        u.time = time
        u.vl = vl
        u.amp = a
        u.wk = wk
        u.breathe = breathe
        u.morph = morph
        u.ring = ring
        u.heat = heat
        u.ember = live[7]
        u.ripple = live[8]
        u.glitch = live[9]
        u.bright = live[10]
        u.core = live[11] + 1.4 * a + 2.5 * flash
        u.energy = live[13]
        u.flush = live[14]
        u.scatter = live[15]
        u.emberPhase = 16 * time / Self.loop
        u.radius = size * 0.24 * (1 + 0.02 * breathe + 0.1 * a + pop + 0.04 * heat - 0.05 * flash)
        u.center = size / 2
        u.size = size
        u.scale = size / 1080
        u.wakeU = sinceWake >= 0 && sinceWake <= 0.9 ? sinceWake / 0.9 : -1
        u.doneU = sinceDone >= 0 && sinceDone <= 0.9 ? sinceDone / 0.9 : -1
        uniforms = u
        weave(flash: flash)
    }

    // MARK: - Sinapses

    private func weave(flash: Float) {
        let u = uniforms, w = web, th = u.th
        let settle = 0.07 * exp(-age / 0.55) * sin(age * 7.5)
        var at = [SIMD3<Float>](repeating: .zero, count: w.pos.count)
        for i in w.pos.indices {
            let s = w.seed[i]
            let k = 0.72 + 0.1 * max(u.morph, u.ring) + 0.04 * sin(12 * th + s) + 0.05 * u.amp * sin(66 * th + s * 2)
            var p = w.pos[i] * k + settle * w.jit[i]
            p.x += 0.035 * sin(th * 2 + s) + 0.02 * sin(th * 5 + s * 3)
            p.y += 0.035 * sin(th * 3 + s * 2) + 0.02 * cos(th * 4 + s)
            p.z += 0.035 * cos(th * 2 + s * 1.7)
            p = warp(p, u.phi, u.morph, th)
            if u.scatter > 0.001 { p = scattered(p, u.phi, u.scatter * 0.8) }
            let q = turned(p, u.yaw, u.pitch)
            let pp = 3.4 / (3.4 - q.z)
            at[i] = SIMD3(u.center + q.x * u.radius * pp, u.center + q.y * u.radius * pp, min(1, max(0, (q.z + 1.2) / 2.4)))
        }
        let vis = 0.35 + 0.65 * max(u.morph, u.ring)
        let level = live[4] + 0.3 * u.amp + 0.8 * flash
        var hot = [Float](repeating: 0, count: w.pos.count)
        points.removeAll(keepingCapacity: true)
        func put(_ x: Float, _ y: Float, _ d: Float, _ h: Float) {
            if x >= 0, y >= 0, x < u.size, y < u.size { points.append(SIMD4(x, y, d, h)) }
        }
        for e in w.edges.indices {
            var (a, b) = w.edges[e]
            if w.flip[e] { swap(&a, &b) }
            let pa = at[a], pb = at[b]
            let d = (pa.z + pb.z) / 2
            let dx = pb.x - pa.x, dy = pb.y - pa.y
            let bend = w.bend[e] * (1 + 0.35 * sin(th * 3 + Float(e))) + settle * 0.6 * sin(Float(e) * 1.7)
            let mx = (pa.x + pb.x) / 2 - dy * bend, my = (pa.y + pb.y) / 2 + dx * bend
            // Um ponto por pixel de fio (o original usa dois, com metade do peso).
            let m = max(4, min(Self.maxStrand, Int((dx * dx + dy * dy).squareRoot())))
            func on(_ t: Float) -> (Float, Float) {
                let r = 1 - t
                return (r * r * pa.x + 2 * r * t * mx + t * t * pb.x, r * r * pa.y + 2 * r * t * my + t * t * pb.y)
            }
            let dim = (0.05 + 0.16 * d * d) * (vis + 0.4 * u.amp + 0.3 * u.heat) * 4
            for j in 0..<m {
                let p = on(Float(j) / Float(m - 1))
                put(p.0, p.1, dim, 0)
            }
            let gate = smooth((level - w.rank[e]) * 3)
            guard gate > 0 else { continue }
            let head = (w.off[e] + w.speed[e] * pulse).truncatingRemainder(dividingBy: 1)
            let fadeHead = pow(max(0, sin(.pi * head)), 0.6)
            let hw = gate * (0.6 + 1.4 * d) * 0.55 * (0.45 + 0.55 * vis) * (120 / Float(m)) * 0.5
            for j in 0..<m {
                let v = Float(j) / Float(m - 1)
                let p = on(min(1, max(0, head - v * (0.18 + 0.1 * u.heat))))
                put(p.0, p.1, 0, (1 - v) * (1 - v) * fadeHead * hw)
            }
            hot[b] += gate * exp(-pow((1 - head) / 0.12, 2))
            hot[a] += gate * 0.5 * exp(-pow(head / 0.12, 2))
        }
        for i in at.indices {
            put(at[i].x, at[i].y, 0, 0.3 * (0.6 + 1.6 * at[i].z * at[i].z) * (1 + 2.5 * min(1.5, hot[i])) * vis)
        }
    }

    /// O maior número de pontos que `step` pode produzir.
    public var maxPoints: Int { web.edges.count * 2 * Self.maxStrand + web.pos.count }

    private struct Web {
        var pos: [SIMD3<Float>] = [], jit: [SIMD3<Float>] = [], seed: [Float] = []
        var edges: [(Int, Int)] = [], off: [Float] = [], speed: [Float] = [], rank: [Float] = [], bend: [Float] = [], flip: [Bool] = []

        init() {
            var rnd = Mulberry(7)
            for _ in 0..<230 {
                let r = 0.25 + 0.72 * pow(rnd.next(), 0.6)
                let th = acos(rnd.next() * 2 - 1), ph = rnd.next() * OrbEngine.tau
                pos.append(SIMD3(r * sin(th) * cos(ph), r * cos(th), r * sin(th) * sin(ph)))
            }
            var seen = Set<Int>()
            for i in pos.indices {
                let near = pos.indices.filter { $0 != i }
                    .map { j -> (Float, Int) in let v = pos[j] - pos[i]; return ((v * v).sum().squareRoot(), j) }
                    .sorted { $0.0 < $1.0 }.prefix(3)
                for (d, j) in near where d < 0.45 && seen.insert(min(i, j) * 1000 + max(i, j)).inserted {
                    edges.append((min(i, j), max(i, j)))
                }
            }
            for _ in edges {
                off.append(rnd.next())
                speed.append(1 + Float(Int(rnd.next() * 3)))
                rank.append(rnd.next())
                bend.append(rnd.gauss() * 0.18)
                flip.append(rnd.next() < 0.5)
            }
            for _ in pos {
                seed.append(rnd.next() * OrbEngine.tau)
                jit.append(SIMD3(rnd.gauss(), rnd.gauss(), rnd.gauss()))
            }
        }
    }
}

private func smooth(_ v: Float) -> Float {
    let x = min(1, max(0, v))
    return x * x * x * (x * (6 * x - 15) + 10)
}

private func turned(_ p: SIMD3<Float>, _ yaw: Float, _ pitch: Float) -> SIMD3<Float> {
    let x = p.x * cos(yaw) + p.z * sin(yaw), z = -p.x * sin(yaw) + p.z * cos(yaw)
    return SIMD3(x, p.y * cos(pitch) - z * sin(pitch), p.y * sin(pitch) + z * cos(pitch))
}

private func warp(_ p: SIMD3<Float>, _ phi: Float, _ t: Float, _ th: Float) -> SIMD3<Float> {
    guard t > 1e-4 else { return p }
    let ax = cos(th * 2 + 0.6), az = sin(th * 2 + 0.6)
    let d = (p.x * ax + p.z * az) * 0.5 * t
    var x = p.x - d * ax, y = p.y, z = p.z - d * az
    let a = t * (2.6 * y + 1.1 * sin(phi + 1.8 * x))
    (x, z) = (x * cos(a) + z * sin(a), -x * sin(a) + z * cos(a))
    let b = t * (1.5 * sin(phi + 1.4 * y) + 0.9 * x)
    (x, y) = (x * cos(b) - y * sin(b), x * sin(b) + y * cos(b))
    x += t * 0.42 * sin(1.3 * y + phi + 0.7 * z)
    y += t * 0.22 * sin(1.1 * z - phi + x)
    z += t * 0.42 * sin(1.2 * x + phi * 2 + 0.5)
    return SIMD3(x, y, z)
}

private func scattered(_ p: SIMD3<Float>, _ phi: Float, _ s: Float) -> SIMD3<Float> {
    let dx = sin(3.1 * p.y + 1.7 * p.z + phi) + 0.5 * sin(7.3 * p.z - 5.1 * p.x + 2 * phi)
    let dy = sin(2.7 * p.z + 2.3 * p.x - phi) + 0.5 * sin(6.7 * p.x + 4.3 * p.y - phi)
    let dz = sin(3.3 * p.x + 1.9 * p.y + 0.5 * phi) + 0.5 * sin(5.9 * p.y - 6.1 * p.z + phi)
    return p + s * 0.22 * SIMD3(dx, dy, dz)
}

/// O mesmo gerador pequeno do original: a esfera é igual a cada abertura.
struct Mulberry {
    var a: UInt32
    init(_ seed: UInt32) { a = seed }
    mutating func next() -> Float {
        a = a &+ 0x6d2b79f5
        var t = a
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
        return Float(Double(t ^ (t >> 14)) / 4_294_967_296)
    }
    mutating func gauss() -> Float {
        (-2 * log(max(1e-9, next()))).squareRoot() * cos(OrbEngine.tau * next())
    }
}
