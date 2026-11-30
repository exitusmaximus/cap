// swiftc -O cap_v02.swift -o cap_v02
import Cocoa
import AVFoundation
import Foundation

func logError(_ message: String) {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
}

final class Win: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let args = CommandLine.arguments.dropFirst()
let fullRes = args.contains("--full")
if args.contains("--help") || args.contains("-h") {
    print("""
    Usage: cap_v02 [--full] [device name substring]

      --full                     Show the preview window at the capture device's
                                 full resolution (default: half of it)
      device name substring      Only pick a device whose name contains this

    Keys:
      Escape / Cmd+Q    Quit
      f                Toggle fullscreen
      t                Toggle always-on-top
    """)
    exit(0)
}

// Positional argument: device-name substring. Flags start with "-".
let pick = args.first(where: { !$0.hasPrefix("-") })

let devs = AVCaptureDevice.DiscoverySession(
    deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
let dev: AVCaptureDevice?
if let pick {
    dev = devs.first(where: { $0.localizedName.contains(pick) })
} else {
    dev = devs.first
}
guard let dev else {
    logError("devices: " + devs.map(\.localizedName).joined(separator: ", "))
    exit(1)
}

// Request access BEFORE creating any UI: if the user denies, we exit without
// showing an empty window.
AVCaptureDevice.requestAccess(for: .video) { ok in
    // The completion handler is called on an arbitrary dispatch queue.
    DispatchQueue.main.async {
        guard ok else {
            logError("camera access denied")
            exit(1)
        }

        // Pick the highest-resolution format, then the highest fps.
        if let fmt = dev.formats.max(by: {
            let a = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            let b = CMVideoFormatDescriptionGetDimensions($1.formatDescription)
            return (Int(a.width) * Int(a.height),
                    $0.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
                < (Int(b.width) * Int(b.height),
                   $1.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
        }) {
            // Only configure while we hold the lock; if the lock fails,
            // leave the device's active format untouched.
            if (try? dev.lockForConfiguration()) != nil {
                dev.activeFormat = fmt
                dev.unlockForConfiguration()
            }
        }

        guard let input = try? AVCaptureDeviceInput(device: dev) else {
            logError("could not create input for \(dev.localizedName)")
            exit(1)
        }
        let session = AVCaptureSession()
        guard session.canAddInput(input) else {
            logError("session cannot add input for \(dev.localizedName)")
            exit(1)
        }
        session.addInput(input)

        let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        guard dims.width > 0 && dims.height > 0 else {
            logError("capture device reported invalid dimensions")
            exit(1)
        }

        let scale = fullRes ? 1.0 : 0.5
        let win = Win(contentRect: NSRect(
            x: 100, y: 100,
            width: Int(CGFloat(dims.width) * scale),
            height: Int(CGFloat(dims.height) * scale)),
            styleMask: [.borderless, .resizable],
            backing: .buffered, defer: false)
        win.isMovableByWindowBackground = true
        win.backgroundColor = .black
        win.contentAspectRatio = NSSize(width: Int(dims.width), height: Int(dims.height))
        win.level = .floating   // remove for normal stacking

        guard let contentView = win.contentView else {
            logError("could not create window content view")
            exit(1)
        }
        let view = NSView(frame: contentView.bounds)
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        guard let viewLayer = view.layer else {
            logError("could not create window layer")
            exit(1)
        }
        viewLayer.addSublayer(layer)
        contentView.addSubview(view)
        win.makeKeyAndOrderFront(nil)

        var onTop = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let cmd = e.modifierFlags.contains(.command)
            // In fullscreen, Escape must reach the system so it can exit
            // fullscreen — don't consume it.
            if e.keyCode == 53 && !win.styleMask.contains(.fullScreen) {
                NSApp.terminate(nil)
                return nil
            }
            if cmd && e.charactersIgnoringModifiers == "q" {
                NSApp.terminate(nil)
                return nil
            }
            if e.charactersIgnoringModifiers == "f" {
                win.toggleFullScreen(nil)
                return nil
            }
            if e.charactersIgnoringModifiers == "t" {
                onTop.toggle()
                win.level = onTop ? .floating : .normal
                return nil
            }
            return e
        }

        session.startRunning()
    }
}

app.activate(ignoringOtherApps: true)
app.run()
