import Cocoa
import AVFoundation

final class Win: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "capapp.session")
    let deviceMenu = NSMenu(title: "Device")
    var win: Win!
    var current: AVCaptureDevice?

    func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .continuityCamera],
            mediaType: .video,
            position: .unspecified).devices
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        buildWindow()
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                guard ok else { NSApp.terminate(nil); return }
                let devs = self.devices()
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
        add("View", viewM)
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
        if let fmt = dev.formats.max(by: { score($0) < score($1) }),
           (try? dev.lockForConfiguration()) != nil {
            dev.activeFormat = fmt
            dev.unlockForConfiguration()
        }

        let d = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        if d.width > 0 && d.height > 0 {
            win.contentAspectRatio = NSSize(width: Int(d.width), height: Int(d.height))
            var f = win.frame
            f.size.height = f.size.width * CGFloat(d.height) / CGFloat(d.width)
            win.setFrame(f, display: true)
        }

        current = dev
        UserDefaults.standard.set(dev.uniqueID, forKey: "device")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
