import AVFoundation
import SwiftUI

struct PairView: View {
    @EnvironmentObject var model: AppModel
    @State private var address = ""
    @State private var code = ""
    @State private var name = "iPhone"
    @State private var busy = false
    @State private var error: String?
    @State private var scanning = false
    @FocusState private var focus: Field?

    enum Field { case address, code, name }

    private var ready: Bool { FolioClient.base(from: address) != nil && code.filter(\.isNumber).count == 6 && !busy }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 28)
                Text("Pair with Folio")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                Text("On the computer Folio runs on, open Settings › Phones and other devices › Pair a device.")
                    .foregroundStyle(Theme.text2)
                if let note = model.note {
                    Text(note)
                        .font(.callout)
                        .foregroundStyle(Theme.warn)
                }
                Button { scanning = true } label: {
                    Label("Scan the QR code", systemImage: "qrcode.viewfinder")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .disabled(busy)

                Text("Or type them in")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.text3)
                    .padding(.top, 6)
                field("Address", text: $address, prompt: "http://computer:8791", which: .address)
                    .keyboardType(.URL)
                field("Code", text: $code, prompt: "000000", which: .code)
                    .keyboardType(.numberPad)
                    .font(.system(.title2, design: .monospaced).weight(.semibold))
                field("Name for this phone", text: $name, prompt: "iPhone", which: .name)

                Button { Task { await pair() } } label: {
                    HStack {
                        if busy { ProgressView().tint(.white) }
                        Text(busy ? "Pairing…" : "Pair").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(ready ? Theme.accent : Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(ready ? .white : Theme.text3)
                }
                .disabled(!ready)

                if let error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(Theme.down)
                }
                if model.pairing != nil {
                    Button("Cancel") { model.screen = .web }
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Theme.text2)
                }
                Text("Your phone needs to reach that computer: on the same network, or with Tailscale on.")
                    .font(.footnote)
                    .foregroundStyle(Theme.text3)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $scanning) {
            ScanSheet { text in
                scanning = false
                guard let found = FolioClient.parse(text), found.code.count == 6 else {
                    error = "That QR code is not a Folio pairing code."
                    return
                }
                address = found.base.absoluteString
                code = found.code
                Task { await pair() }
            }
        }
        .onAppear(perform: take)
        .onChange(of: model.offer?.code) { _, _ in take() }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String, which: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.text2)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.text3))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: which)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(focus == which ? Theme.accent : Theme.line))
                .foregroundStyle(Theme.text)
        }
    }

    /// What a folio:// link brought fills the form; pairing waits for a tap.
    private func take() {
        guard let o = model.offer else { return }
        address = o.base
        code = o.code
        error = nil
    }

    private func pair() async {
        guard let base = FolioClient.base(from: address) else { return }
        focus = nil
        busy = true
        error = nil
        defer { busy = false }
        do {
            let p = try await FolioClient.pair(base: base, code: code.filter(\.isNumber),
                                               name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "iPhone" : name)
            model.paired(p)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The camera, looking for a QR code.
struct ScanSheet: View {
    var found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            if denied {
                Text("Folio may not use the camera. Allow it in Settings › Folio, or type the address and code instead.")
                    .foregroundStyle(Theme.text)
                    .padding(30)
                    .frame(maxHeight: .infinity)
            } else {
                Scanner(found: found, denied: { denied = true }).ignoresSafeArea()
            }
            VStack(spacing: 14) {
                Text("Point the camera at the code on your computer's screen.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                Button("Cancel") { dismiss() }
                    .font(.headline)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(.bottom, 30)
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
    }
}

struct Scanner: UIViewControllerRepresentable {
    var found: (String) -> Void
    var denied: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let c = ScannerController()
        c.found = found
        c.denied = denied
        return c
    }

    func updateUIViewController(_ c: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var found: ((String) -> Void)?
    var denied: (() -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async { ok ? self.start() : self.denied?() }
        }
    }

    private func start() {
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input) else { denied?(); return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { denied?(); return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !done, let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        done = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        found?(text)
    }
}
