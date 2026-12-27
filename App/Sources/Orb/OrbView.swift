import MetalKit
import SwiftUI
import UltronCore

/// A esfera do ULTRON. Sem Metal, ou enquanto ele prepara, mostra uma esfera simples.
struct OrbView: View {
    /// Pausada quando não está à vista.
    var paused = false
    let input: @MainActor () -> OrbInput
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ZStack {
            if MTLCreateSystemDefaultDevice() == nil { SimpleOrb() } else { MetalOrb(paused: paused, calm: calm, input: input) }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct SimpleOrb: View {
    @State private var big = false
    var body: some View {
        GeometryReader { g in
            let r = g.size.width * 0.24
            Circle()
                .fill(RadialGradient(colors: [.white, .ultron, Color(red: 0.35, green: 0, blue: 0.02)], center: .init(x: 0.38, y: 0.34), startRadius: 2, endRadius: r * 1.5))
                .frame(width: r * 2, height: r * 2)
                .shadow(color: .ultron.opacity(0.8), radius: r * 0.5)
                .scaleEffect(big ? 1.05 : 0.97)
                .position(x: g.size.width / 2, y: g.size.height / 2)
                .onAppear { withAnimation(.easeInOut(duration: 2.4).repeatForever()) { big = true } }
        }
    }
}

private struct MetalOrb: UIViewRepresentable {
    let paused: Bool, calm: Bool
    let input: @MainActor () -> OrbInput

    func makeCoordinator() -> OrbRenderer { OrbRenderer() }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: context.coordinator.device)
        v.delegate = context.coordinator
        v.colorPixelFormat = .bgra8Unorm
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        v.isOpaque = false
        v.backgroundColor = .clear
        v.framebufferOnly = true
        v.autoResizeDrawable = false
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        context.coordinator.input = input
        context.coordinator.calm = calm
        v.isPaused = paused
    }
}

@MainActor
final class OrbRenderer: NSObject, MTKViewDelegate {
    let device = MTLCreateSystemDefaultDevice()
    var input: (@MainActor () -> OrbInput)?
    var calm = false

    private let queue: MTLCommandQueue?
    private let engine: OrbEngine
    private var grains: MTLBuffer?, dust: MTLBuffer?
    private var points: [MTLBuffer] = []
    private var frame = 0
    private let inFlight = DispatchSemaphore(value: 3)
    private var pipes: Pipes?
    private var targets: Targets?
    private var sampler: MTLSamplerState?
    private var last = CACurrentMediaTime()

    private struct Pipes: @unchecked Sendable { let grain, synapse, copy, blur, composite: MTLRenderPipelineState }
    private struct Targets { let size: Int; let acc, half, halfTmp, halfBlur, quarter, quarterTmp, quarterBlur: MTLTexture }

    override init() {
        queue = device?.makeCommandQueue()
        engine = OrbEngine(grains: ProcessInfo.processInfo.activeProcessorCount >= 6 ? 60_000 : 36_000)
        super.init()
        guard let device else { return }
        let g = engine.grainData(), d = engine.dustData()
        grains = device.makeBuffer(bytes: g, length: g.count * 16)
        dust = device.makeBuffer(bytes: d, length: d.count * 16)
        points = (0..<3).compactMap { _ in device.makeBuffer(length: engine.maxPoints * 16) }
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        sampler = device.makeSamplerState(descriptor: s)
        Task { self.pipes = await Self.build(device) }
    }

    /// Compila os shaders fora da tela para o app abrir sem engasgar.
    private nonisolated static func build(_ device: MTLDevice) async -> Pipes? {
        do {
            let lib = try await device.makeLibrary(source: OrbShader.source, options: nil)
            func pipe(_ v: String, _ f: String, _ format: MTLPixelFormat, adds: Bool = false) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = lib.makeFunction(name: v)
                d.fragmentFunction = lib.makeFunction(name: f)
                let c = d.colorAttachments[0]!
                c.pixelFormat = format
                if adds {
                    d.inputPrimitiveTopology = .point
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one
                    c.destinationRGBBlendFactor = .one
                    c.sourceAlphaBlendFactor = .one
                    c.destinationAlphaBlendFactor = .one
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            return Pipes(grain: try pipe("orb_grain", "orb_add", .rgba16Float, adds: true), synapse: try pipe("orb_synapse", "orb_add", .rgba16Float, adds: true),
                         copy: try pipe("orb_quad", "orb_copy", .rgba16Float), blur: try pipe("orb_quad", "orb_blur", .rgba16Float),
                         composite: try pipe("orb_quad", "orb_composite", .bgra8Unorm))
        } catch {
            NSLog("ULTRON esfera: \(error)")
            return nil
        }
    }

    private func targets(_ size: Int) -> Targets? {
        if let targets, targets.size == size { return targets }
        guard let device else { return nil }
        func make(_ s: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(1, s), height: max(1, s), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let a = make(size), let h = make(size / 2), let ht = make(size / 2), let hb = make(size / 2),
              let q = make(size / 4), let qt = make(size / 4), let qb = make(size / 4) else { return nil }
        targets = Targets(size: size, acc: a, half: h, halfTmp: ht, halfBlur: hb, quarter: q, quarterTmp: qt, quarterBlur: qb)
        return targets
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // Mais que isto só gasta bateria: o brilho já é difuso.
        let side = min(960, (min(view.bounds.width, view.bounds.height) * view.contentScaleFactor).rounded(.down))
        guard side >= 32, let pipes, let queue, let sampler, let grains, let dust, let input else { return }
        if view.drawableSize.width != side { view.drawableSize = CGSize(width: side, height: side) }
        let now = CACurrentMediaTime()
        let dt = Float(now - last) * (calm ? 0.35 : 1)
        last = now
        let i = input()
        let resting = i.state == .idle
        let slow = calm || ProcessInfo.processInfo.isLowPowerModeEnabled || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let fps = slow ? 20 : resting ? 30 : 60
        if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }

        guard let t = targets(Int(side)), inFlight.wait(timeout: .now()) == .success else { return }
        guard let commands = queue.makeCommandBuffer() else { inFlight.signal(); return }
        commands.addCompletedHandler { [inFlight] _ in inFlight.signal() }

        engine.step(i.state, dt: dt, size: Float(side), amp: i.amp, listen: i.listen, sinceWake: i.sinceWake, sinceDone: i.sinceDone)
        var u = engine.uniforms
        let web = points[frame % 3]
        frame += 1
        let n = min(engine.points.count, engine.maxPoints)
        engine.points.withUnsafeBytes { if let from = $0.baseAddress { web.contents().copyMemory(from: from, byteCount: n * 16) } }

        // 1. soma todos os grãos em um quadro de luz
        pass(commands, t.acc, clear: true) { e in
            e.setRenderPipelineState(pipes.grain)
            func draw(_ buffer: MTLBuffer, _ kind: Float, _ gain: Float, _ count: Int) {
                u.kind = kind
                u.gain = gain
                e.setVertexBuffer(buffer, offset: 0, index: 0)
                e.setVertexBytes(&u, length: MemoryLayout<OrbUniforms>.stride, index: 1)
                e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            }
            draw(grains, 0, engine.grainGain, engine.grains)
            draw(dust, 1, engine.dustGain, engine.dust)
            if u.ember > 0.01 { draw(dust, 2, engine.emberGain, engine.dust) }
            if n > 0 {
                e.setRenderPipelineState(pipes.synapse)
                e.setVertexBuffer(web, offset: 0, index: 0)
                e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: n)
            }
        }

        // 2. dois brilhos: um médio e um largo
        func quad(_ to: MTLTexture, _ pipe: MTLRenderPipelineState, _ from: MTLTexture, _ dir: SIMD4<Float>? = nil) {
            pass(commands, to) { e in
                e.setRenderPipelineState(pipe)
                e.setFragmentTexture(from, index: 0)
                e.setFragmentSamplerState(sampler, index: 0)
                if var dir { e.setFragmentBytes(&dir, length: 16, index: 0) }
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        func blur(_ from: MTLTexture, _ tmp: MTLTexture, _ to: MTLTexture, _ sigma: Float) {
            let texel = 1 / Float(from.width)
            quad(tmp, pipes.blur, from, SIMD4(texel, 0, sigma, 0))
            quad(to, pipes.blur, tmp, SIMD4(0, texel, sigma, 0))
        }
        quad(t.half, pipes.copy, t.acc)
        blur(t.half, t.halfTmp, t.halfBlur, max(0.5, 5.5 * u.scale / 2))
        quad(t.quarter, pipes.copy, t.half)
        blur(t.quarter, t.quarterTmp, t.quarterBlur, max(0.5, 10 * u.scale))

        // 3. pinta de vermelho e branco
        guard let final = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let e = commands.makeRenderCommandEncoder(descriptor: final) else { return commands.commit() }
        e.setRenderPipelineState(pipes.composite)
        e.setFragmentTexture(t.acc, index: 0)
        e.setFragmentTexture(t.halfBlur, index: 1)
        e.setFragmentTexture(t.quarterBlur, index: 2)
        e.setFragmentSamplerState(sampler, index: 0)
        e.setFragmentBytes(&u, length: MemoryLayout<OrbUniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    private func pass(_ c: MTLCommandBuffer, _ to: MTLTexture, clear: Bool = false, _ body: (MTLRenderCommandEncoder) -> Void) {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = to
        d.colorAttachments[0].loadAction = clear ? .clear : .dontCare
        d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        d.colorAttachments[0].storeAction = .store
        guard let e = c.makeRenderCommandEncoder(descriptor: d) else { return }
        body(e)
        e.endEncoding()
    }
}
