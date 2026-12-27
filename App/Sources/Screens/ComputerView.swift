@preconcurrency import AVFoundation
import SwiftUI
import UltronCore

struct ComputerView: View {
    @Environment(AppModel.self) private var model
    @State private var tools: [PCLink.Tool] = []
    @State private var message: String?
    @State private var unlinking = false

    var body: some View {
        NightList {
            if let host = model.pcHost {
                Section {
                    Label(model.pcState.title, systemImage: "circle.fill").foregroundStyle(model.pcState.color)
                    if case .online(let m) = model.pcState { LabeledContent("Modelo do computador", value: m) }
                    LabeledContent("Endereço", value: host)
                    Button("Verificar agora") { Task { await model.checkPC(); await load() } }
                    if case .offline = model.pcState { Explain("Confira se o computador está ligado, com o OpenUltron aberto, e se o Tailscale está conectado nos dois. Ele reconecta sozinho.") }
                    if case .unpaired = model.pcState { Explain("A chave mudou no computador. Leia o QR Code de novo.") }
                }
                Section {
                    Button("Copiar as chaves gratuitas para este iPhone") { copy() }.disabled(!model.pcState.isOnline)
                    Explain("Assim o ULTRON continua respondendo quando o computador estiver desligado. As chaves pagas não são copiadas.")
                    if let message { Text(message).font(.callout) }
                }
                if !tools.isEmpty {
                    Section("O que o computador oferece") {
                        ForEach(tools) { t in LabeledContent(t.name.replacingOccurrences(of: "_", with: " "), value: t.on ? "Ligada" : "Desligada") }
                        Explain("Ligue ou desligue cada uma nos ajustes do OpenUltron, no computador. Antes de agir lá, o ULTRON pede sua confirmação aqui.")
                    }
                }
                Section { Button("Desconectar este computador", role: .destructive) { unlinking = true } }
            }
            PairingSection()
        }
        .navigationTitle("Computador").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Desconectar este computador?", isPresented: $unlinking, titleVisibility: .visible) {
            Button("Desconectar", role: .destructive) { Task { do { try await model.unlink() } catch { message = error.localizedDescription }; tools = [] } }
        }
        .task { await load() }
    }

    private func load() async { if model.pcState.isOnline { tools = (try? await model.pcTools()) ?? [] } }
    private func copy() {
        Task {
            do {
                let got = try await model.copyFreeKeys()
                message = got.isEmpty ? "O computador não tem chaves gratuitas guardadas." : "Copiadas: \(got.map(\.name).joined(separator: ", "))."
            } catch { message = "Não consegui copiar agora. \(error.localizedDescription)" }
        }
    }
}

/// Ler o QR Code ou colar o código. Também usada na apresentação.
struct PairingSection: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var code = ""
    @State private var busy = false
    @State private var result: String?

    var body: some View {
        Section(model.pcHost == nil ? "Conectar um computador" : "Trocar de computador") {
            Explain("1. No computador, abra o OpenUltron.\n2. Instale o Tailscale no computador e no iPhone, com a mesma conta. Ele cria um caminho cifrado só entre os seus aparelhos: nada fica aberto na internet.\n3. No OpenUltron, abra Settings › Phone e toque em Pair my phone.")
            Button("Ler o QR Code", systemImage: "qrcode.viewfinder") { scanning = true }.disabled(busy)
            HStack {
                TextField("ou cole o código ultron-link:…", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled().font(.callout)
                Button("Conectar") { pair(code) }.disabled(busy || code.isEmpty)
            }
            if busy { ProgressView("Conectando") }
            if let result { Text(result).font(.callout).accessibilityIdentifier("resultadoPar") }
        }
        .buttonStyle(.borderless)
        .fullScreenCover(isPresented: $scanning) {
            ScannerView { found in
                scanning = false
                if let found { pair(found) }
            }
        }
    }

    private func pair(_ text: String) {
        guard let a = PCAddress(code: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            result = "Este não é um código do OpenUltron. Ele começa com “ultron-link:” e termina com a chave."
            return
        }
        busy = true
        result = nil
        Task {
            defer { busy = false }
            do {
                switch try await model.link(a) {
                case .online: result = "Conectado a \(a.host)."; code = ""
                case .unpaired: result = "O computador recusou a chave. Mostre um QR Code novo e leia de novo."
                default: result = "Guardei o endereço, mas o computador não respondeu. Veja se o Tailscale está conectado nos dois; quando estiver, a conexão é automática."
                }
            } catch { result = error.localizedDescription }
        }
    }
}

struct ScannerView: View {
    let done: (String?) -> Void
    @State private var denied = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if denied {
                ContentUnavailableView("Câmera indisponível", systemImage: "camera.fill", description: Text("Libere a câmera em Ajustes › Apps › ULTRON, ou cole o código."))
            } else {
                Camera(found: done) { denied = true }.ignoresSafeArea()
                RoundedRectangle(cornerRadius: 28).stroke(Color.ultron, lineWidth: 3).frame(width: 250, height: 250)
            }
            VStack {
                Text("Aponte para o QR Code do OpenUltron").font(.headline).padding(.top, 24)
                Spacer()
                Button("Cancelar") { done(nil) }.buttonStyle(QuietButton()).padding(24)
            }
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let found: (String) -> Void
    let failed: () -> Void
    func makeUIViewController(context: Context) -> Controller { Controller(found, failed) }
    func updateUIViewController(_ c: Controller, context: Context) {}

    final class Controller: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        private let found: (String) -> Void, failed: () -> Void
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var over = false

        init(_ found: @escaping (String) -> Void, _ failed: @escaping () -> Void) {
            self.found = found
            self.failed = failed
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            Task {
                guard await AVCaptureDevice.requestAccess(for: .video), let d = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: d),
                      session.canAddInput(input) else { return failed() }
                session.addInput(input)
                let out = AVCaptureMetadataOutput()
                guard session.canAddOutput(out) else { return failed() }
                session.addOutput(out)
                out.setMetadataObjectsDelegate(self, queue: .main)
                out.metadataObjectTypes = [.qr]
                let p = AVCaptureVideoPreviewLayer(session: session)
                p.videoGravity = .resizeAspectFill
                p.frame = view.bounds
                view.layer.addSublayer(p)
                preview = p
                Self.run(session, true)
            }
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            Self.run(session, false)
        }
        /// Ligar a câmera trava a fila onde é chamada; não pode ser a da tela.
        private nonisolated static func run(_ s: AVCaptureSession, _ on: Bool) {
            DispatchQueue.global(qos: .userInitiated).async { if on { s.startRunning() } else { s.stopRunning() } }
        }

        func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from c: AVCaptureConnection) {
            guard !over, let s = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, s.hasPrefix("ultron-link:") else { return }
            over = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found(s)
        }
    }
}
