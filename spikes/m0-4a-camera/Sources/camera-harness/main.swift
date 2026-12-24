import AVFoundation
import AppKit
import CameraHarnessCore

final class PreviewView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer
    var showNative = false { didSet { needsLayout = true } }

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        if showNative {
            previewLayer.videoGravity = .resizeAspect
            previewLayer.frame = bounds
        } else {
            previewLayer.videoGravity = .resizeAspectFill
            let f = PreviewFrame.fit4x3(in: Size(width: bounds.width, height: bounds.height))
            previewLayer.frame = CGRect(x: f.x, y: f.y, width: f.width, height: f.height)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let outputDirectory: URL
    private let log: HarnessLog
    private let controller: CaptureController
    private let discovery = CameraDevices.discovery()
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 900, height: 760), styleMask: [.titled, .closable, .resizable],
        backing: .buffered, defer: false)
    private let picker = NSPopUpButton()
    private let status = NSTextField(labelWithString: "")
    private let logView = NSTextView()
    private var preview: PreviewView!
    private var cameras: [AVCaptureDevice] = []
    private var kvo: [NSKeyValueObservation] = []
    private var observers: [NSObjectProtocol] = []

    init(outputDirectory: URL, log: HarnessLog) {
        self.outputDirectory = outputDirectory
        self.log = log
        controller = CaptureController(log: log, outputDirectory: outputDirectory)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        log.write("evt launch os=\(ProcessInfo.processInfo.operatingSystemVersionString) out=\(outputDirectory.path)")
        buildWindow()
        log.onLine = { [weak self] line in
            DispatchQueue.main.async { self?.append(line) }
        }
        controller.onChange = { [weak self] in self?.refreshStatus() }
        observeDevices()
        ensureAuthorization()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        refreshAuthorizationLog()
        refreshStatus()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private var authorization: CameraAuthorization {
        CameraAuthorization(statusRawValue: AVCaptureDevice.authorizationStatus(for: .video).rawValue)
    }

    private var lastLoggedAuthorization: CameraAuthorization?

    private func refreshAuthorizationLog() {
        let current = authorization
        guard current != lastLoggedAuthorization else { return }
        lastLoggedAuthorization = current
        log.write("evt authorization=\(current) \(current.guidance)")
        if current.canCapture { reloadCameras() } else { controller.select(nil) }
    }

    private func ensureAuthorization() {
        refreshAuthorizationLog()
        if authorization == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.log.write("evt requestAccess granted=\(granted)")
                        self.refreshAuthorizationLog()
                    }
                }
            }
        }
    }

    private func observeDevices() {
        kvo.append(
            discovery.observe(\.devices, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.reloadCameras() } }
            })
        let center = NotificationCenter.default
        for (name, label) in [
            (AVCaptureDevice.wasConnectedNotification, "device wasConnected"),
            (AVCaptureDevice.wasDisconnectedNotification, "device wasDisconnected"),
        ] {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let d = note.object as? AVCaptureDevice
                    MainActor.assumeIsolated {
                        self?.log.write("evt \(label) \(d?.localizedName ?? "?") id=\(d?.uniqueID ?? "?")")
                        self?.reloadCameras()
                    }
                })
        }
    }

    private func reloadCameras() {
        guard authorization.canCapture else { return }
        let previous = controller.device?.uniqueID
        let infos = discovery.devices.map(CameraDevices.info)
        let pickable = CameraCatalog.pickable(infos)
        log.write("evt cameras found=\(infos.count) pickable=\(pickable.map { "\($0.name)[\($0.kind)]" })")
        cameras = pickable.compactMap { info in discovery.devices.first { $0.uniqueID == info.id } }
        picker.removeAllItems()
        for (info, _) in zip(pickable, cameras) { picker.addItem(withTitle: "\(info.name) (\(info.kind))") }
        let chosen = CameraCatalog.selection(in: pickable, previousID: previous)
        if let chosen, let index = pickable.firstIndex(where: { $0.id == chosen }) {
            picker.selectItem(at: index)
        }
        if chosen != previous || controller.device == nil || !(controller.device?.isConnected ?? false) {
            controller.select(chosen.flatMap { id in cameras.first { $0.uniqueID == id } })
        }
        refreshStatus()
    }

    private func refreshStatus() {
        let auth = authorization
        var text = "authorization: \(auth)"
        if !auth.canCapture { text += " - \(auth.guidance)" }
        if let d = controller.device {
            text += " | camera: \(d.localizedName) | running=\(controller.session.isRunning)"
        } else {
            text += " | no camera selected"
        }
        status.stringValue = text
    }

    private func append(_ line: String) {
        logView.textStorage?.append(
            NSAttributedString(
                string: line + "\n",
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                ]))
        logView.scrollToEndOfDocument(nil)
    }

    @objc private func pick(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        guard cameras.indices.contains(index) else { return }
        controller.select(cameras[index])
    }

    @objc private func capture(_ sender: Any?) { controller.capture() }

    @objc private func toggleNative(_ sender: NSButton) { preview.showNative = sender.state == .on }

    @objc private func toggleLock(_ sender: NSButton) { controller.setLocked(sender.state == .on) }

    @objc private func revealOutput(_ sender: Any?) { NSWorkspace.shared.open(outputDirectory) }

    private func buildWindow() {
        window.title = "Derby M0.4a camera harness"
        preview = PreviewView(session: controller.session)
        preview.translatesAutoresizingMaskIntoConstraints = false
        picker.target = self
        picker.action = #selector(pick)
        let capture = NSButton(title: "Capture", target: self, action: #selector(capture))
        capture.keyEquivalent = " "
        let native = NSButton(
            checkboxWithTitle: "Native preview (no 4:3 crop)", target: self, action: #selector(toggleNative))
        let lock = NSButton(checkboxWithTitle: "Lock focus + exposure", target: self, action: #selector(toggleLock))
        let reveal = NSButton(title: "Show output folder", target: self, action: #selector(revealOutput))
        let controls = NSStackView(views: [picker, capture, native, lock, reveal])
        controls.spacing = 12
        let scroll = NSScrollView()
        scroll.documentView = logView
        scroll.hasVerticalScroller = true
        logView.isEditable = false
        logView.autoresizingMask = [.width]
        scroll.translatesAutoresizingMaskIntoConstraints = false
        status.translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView(views: [controls, status, preview, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        window.contentView = stack
        preview.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 420).isActive = true
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
let outputDirectory = OutputDirectory.resolve(
    override: ProcessInfo.processInfo.environment["CAMERA_OUT"], bundleURL: Bundle.main.bundleURL,
    executableURL: Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
let log: HarnessLog
do {
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    log = try HarnessLog(fileURL: outputDirectory.appendingPathComponent("harness.log"))
} catch {
    let alert = NSAlert()
    alert.messageText = "Cannot use output folder"
    alert.informativeText =
        "\(outputDirectory.path)\n\(error.localizedDescription)\nSet CAMERA_OUT to a writable folder."
    alert.runModal()
    exit(1)
}
let delegate = MainActor.assumeIsolated { AppDelegate(outputDirectory: outputDirectory, log: log) }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()
