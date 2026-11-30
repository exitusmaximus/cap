import Cocoa
import AVFoundation

func logError(_ message: String) {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
}

func logWarning(_ message: String) {
    FileHandle.standardError.write(("warning: " + message + "\n").data(using: .utf8)!)
}

func dumpTimestamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}

final class Win: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// Per-recording delegate for AVCaptureMovieFileOutput, as in the cap CLI tool.
final class MovieDelegate: NSObject, AVCaptureFileOutputRecordingDelegate {
    var onFinished: ((URL) -> Void)?
    var onError: ((Error) -> Void)?

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        if let error = error {
            onError?(error)
        } else {
            onFinished?(outputFileURL)
        }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "capapp.session")
    let deviceMenu = NSMenu(title: "Device")
    var win: Win!
    var current: AVCaptureDevice?

    let movieOutput = AVCaptureMovieFileOutput()
    let movieDelegate = MovieDelegate()
    var dumpAvailable = false
    var isDumping = false
    var recordItem: NSMenuItem!

    var fullRes = false
    var fullResItem: NSMenuItem!

    func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .deskViewCamera, .external],
            mediaType: .video,
            position: .unspecified).devices
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        buildWindow()
        setupMovieOutput()
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                guard ok else { logError("camera access denied"); NSApp.terminate(nil); return }
                let devs = self.devices()
                guard !devs.isEmpty else { logError("no devices found"); NSApp.terminate(nil); return }
                let saved = UserDefaults.standard.string(forKey: "device")
                let dev = devs.first { $0.uniqueID == saved }
                    ?? devs.first { !$0.localizedName.contains("iPhone") }
                    ?? devs.first
                if let dev = dev { self.select(dev) }
                self.queue.async { self.session.startRunning() }
            }
        }
    }

    func buildWindow() {
        win = Win(contentRect: NSRect(x: 100, y: 100, width: 960, height: 540),
                  styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        win.isMovableByWindowBackground = true
        win.backgroundColor = .black
        win.collectionBehavior = [.fullScreenPrimary]
        let view = NSView(frame: win.contentView!.bounds)
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer!.addSublayer(layer)
        win.contentView!.addSubview(view)
        win.makeKeyAndOrderFront(nil)
    }

    // Adds the MP4 movie output once at startup, mirroring the cap CLI tool.
    func setupMovieOutput() {
        session.beginConfiguration()
        dumpAvailable = session.canAddOutput(movieOutput)
        if dumpAvailable {
            session.addOutput(movieOutput)
        } else {
            logWarning("dump unavailable: movie output not supported by this session")
        }
        session.commitConfiguration()
        movieDelegate.onFinished = { url in
            print("Dump saved: \(url.path)")
        }
        movieDelegate.onError = { error in
            logWarning("dump failed: \(error.localizedDescription)")
        }
    }

    func buildMenu() {
        let main = NSMenu()
        func add(_ title: String, _ sub: NSMenu) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = sub
            main.addItem(i)
        }
        let appM = NSMenu()
        appM.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add("Cap", appM)

        deviceMenu.delegate = self
        add("Device", deviceMenu)

        let viewM = NSMenu(title: "View")
        viewM.addItem(withTitle: "Fullscreen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        let top = NSMenuItem(title: "Always on Top", action: #selector(toggleTop(_:)), keyEquivalent: "t")
        top.target = self
        viewM.addItem(top)
        fullResItem = NSMenuItem(title: "Full Resolution", action: #selector(toggleFullRes(_:)), keyEquivalent: "u")
        fullResItem.target = self
        fullResItem.state = fullRes ? .on : .off
        viewM.addItem(fullResItem)
        add("View", viewM)

        let captureM = NSMenu(title: "Capture")
        recordItem = NSMenuItem(title: "Record", action: #selector(toggleRecording(_:)), keyEquivalent: "r")
        recordItem.target = self
        captureM.addItem(recordItem)
        add("Capture", captureM)

        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for d in devices() {
            let i = NSMenuItem(title: d.localizedName, action: #selector(pick(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = d.uniqueID
            i.state = d.uniqueID == current?.uniqueID ? .on : .off
            menu.addItem(i)
        }
    }

    @objc func pick(_ s: NSMenuItem) {
        if let id = s.representedObject as? String, let d = AVCaptureDevice(uniqueID: id) { select(d) }
    }

    @objc func toggleTop(_ s: NSMenuItem) {
        win.level = win.level == .floating ? .normal : .floating
        s.state = win.level == .floating ? .on : .off
    }

    @objc func toggleFullRes(_ s: NSMenuItem) {
        fullRes.toggle()
        s.state = fullRes ? .on : .off
        if current != nil { resizeWindowForCurrentDevice() }
    }

    @objc func toggleRecording(_ s: NSMenuItem) {
        guard dumpAvailable else { logWarning("dump unavailable"); return }
        if !isDumping {
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let url = dir.appendingPathComponent("capture-\(dumpTimestamp()).mp4")
            movieOutput.startRecording(to: url, recordingDelegate: movieDelegate)
            isDumping = true
            print("Dumping to \(url.path)")
        } else {
            movieOutput.stopRecording()
            isDumping = false
            print("Dump stopped")
        }
        s.state = isDumping ? .on : .off
    }

    // Centers the window on the main screen at either full or half the
    // device's active-format resolution, matching the cap CLI tool's sizing.
    func resizeWindowForCurrentDevice() {
        guard let dev = current else { return }
        let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        guard dims.width > 0 && dims.height > 0, let screen = NSScreen.main else { return }
        win.contentAspectRatio = NSSize(width: Int(dims.width), height: Int(dims.height))

        let scale: CGFloat = fullRes ? 1.0 : 0.5
        let width = CGFloat(dims.width) * scale
        let height = CGFloat(dims.height) * scale
        let origin = screen.frame.origin
        let x = origin.x + (screen.frame.width - width) / 2
        let y = origin.y + (screen.frame.height - height) / 2
        win.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    func select(_ dev: AVCaptureDevice) {
        guard let input = try? AVCaptureDeviceInput(device: dev) else { return }
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()

        // highest resolution, then highest fps
        func score(_ f: AVCaptureDevice.Format) -> (Int, Double) {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return (Int(d.width) * Int(d.height),
                    f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
        }
        if let fmt = dev.formats.max(by: { score($0) < score($1) }) {
            if (try? dev.lockForConfiguration()) != nil {
                dev.activeFormat = fmt

                // Verify the format change actually took effect. Some devices
                // silently reject a requested format.
                let applied = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
                let requested = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
                if applied.width != requested.width || applied.height != requested.height {
                    logWarning("format change failed; keeping existing format (\(applied.width)x\(applied.height))")
                }

                dev.unlockForConfiguration()
            } else {
                logWarning("could not lock device for configuration; keeping existing format")
            }
        }

        current = dev
        resizeWindowForCurrentDevice()
        UserDefaults.standard.set(dev.uniqueID, forKey: "device")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
