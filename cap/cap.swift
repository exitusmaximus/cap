// swiftc -O cap_v07.swift -o cap_v07
import Cocoa
import AVFoundation
import Foundation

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

// A device's formats, sorted by (resolution area desc, max fps desc). Both
// --query and the startup selection path use this so the numbered output and
// the N:M reference always agree.
func sortedFormats(for dev: AVCaptureDevice) -> [AVCaptureDevice.Format] {
    dev.formats.sorted {
        let a = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
        let b = CMVideoFormatDescriptionGetDimensions($1.formatDescription)
        let aArea = Int(a.width) * Int(a.height)
        let bArea = Int(b.width) * Int(b.height)
        if aArea != bArea { return aArea > bArea }
        let aFPS = $0.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
        let bFPS = $1.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
        return aFPS > bFPS
    }
}

// The format the app would auto-pick for a device: highest resolution, then
// highest max fps. Mirrors the selection logic used in the main run loop.
func recommendedFormat(for dev: AVCaptureDevice) -> AVCaptureDevice.Format? {
    sortedFormats(for: dev).first
}

// Print everything that can be selected: every device, every format (resolution
// + max fps), numbered, and the format the app would auto-pick for each.
func printQuery(_ devs: [AVCaptureDevice]) {
    print("\(devs.count) device(s) discovered")
    for (i, dev) in devs.enumerated() {
        let formats = sortedFormats(for: dev)
        let rec = formats.first
        print("\n[\(i + 1)] \(dev.localizedName)  (\(dev.deviceType.rawValue))")
        for (j, fmt) in formats.enumerated() {
            let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
            let maxFPS = fmt.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            let marker = (fmt === rec) ? "   <- recommended" : ""
            print("    [\(i + 1).\(j + 1)] \(Int(dims.width))x\(Int(dims.height)) @ \(String(format: "%.1f", maxFPS)) fps\(marker)")
        }
    }
    print("\nStartup: cap_v07 <device>:<format>  e.g. cap_v07 1:2   (or a device-name substring)")
}

// Per-recording delegate for AVCaptureMovieFileOutput. Specified explicitly on
// each recording request via startRecording(to:recordingDelegate:).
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

final class Win: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

// Holds the local key monitor so it stays installed for the app's lifetime.
// (The dump handler depends on the monitor staying active.)
var keyMonitor: Any?

let args = CommandLine.arguments.dropFirst()
let fullRes = args.contains("--full")
if args.contains("--help") || args.contains("-h") {
    print("""
    Usage: cap_v07 [--full] [--query] [device:format | device name substring]

      --full                     Show the preview window at the capture device's
                                 full resolution (default: half of it)
      --query                    List all discoverable devices and their
                                 available formats, then exit
      device:format              Select a numbered device + format from --query
                                 (e.g. 1:2)
      device name substring      Only pick a device whose name contains this

    Keys:
      h                Toggle the hotkey/usage overlay
      s                Toggle dumping the stream to disk (MP4)
      Escape / Cmd+Q   Quit
      f                Toggle fullscreen
      t                Toggle always-on-top
    """)
    exit(0)
}

// Positional argument: device-name substring. Flags start with "-".
let pick = args.first(where: { !$0.hasPrefix("-") })

// Look for all video capture devices (internal built-in and external).
// Note: the deviceTypes array is mandatory and is what lets us only see the
// types we expect. On macOS the built-in video camera is wide angle; the
// dual/telephoto/triple camera types are iOS-only.
let devs = AVCaptureDevice.DiscoverySession(
    deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .deskViewCamera, .external],
    mediaType: .video, position: .unspecified).devices

// --query: print everything that can be selected, then exit. No access
// request, no window, no session.
if args.contains("--query") {
    printQuery(devs)
    exit(0)
}

// Resolve the positional argument into a concrete device + optional explicit
// format. A colon-bearing argument is a numbered N:M selection from --query;
// anything else is a device-name substring (unchanged behavior).
var explicitFormat: AVCaptureDevice.Format?
let dev: AVCaptureDevice
if let pick {
    if pick.contains(":") {
        // Numbered selection: N:M (1-based device : 1-based format).
        let parts = pick.split(separator: ":")
        guard parts.count == 2,
              let dIdx = Int(parts[0]), dIdx >= 1,
              let fIdx = Int(parts[1]), fIdx >= 1 else {
            logError("invalid selection '\(pick)' — expected format like '2:3' (device:format), or a device-name substring")
            exit(1)
        }
        let deviceIndex = dIdx - 1
        guard deviceIndex < devs.count else {
            logError("device index \(dIdx) out of range (found \(devs.count) device(s); run --query to see the list)")
            exit(1)
        }
        let selectedDev = devs[deviceIndex]
        let formats = sortedFormats(for: selectedDev)
        let formatIndex = fIdx - 1
        guard formatIndex < formats.count else {
            logError("format index \(fIdx) out of range for device \(dIdx) (has \(formats.count) format(s); run --query to see the list)")
            exit(1)
        }
        dev = selectedDev
        explicitFormat = formats[formatIndex]
    } else {
        guard let matched = devs.first(where: { $0.localizedName.contains(pick) }) else {
            logError("no device matching '\(pick)'. Available: " + devs.map(\.localizedName).joined(separator: ", "))
            exit(1)
        }
        dev = matched
    }
} else {
    guard let first = devs.first else {
        logError("no devices found")
        exit(1)
    }
    dev = first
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

        // Use the explicitly selected format (N:M) if given, otherwise the
        // recommended one (highest resolution, then highest fps).
        if let fmt = explicitFormat ?? recommendedFormat(for: dev) {
            // Only configure while we hold the lock; if the lock fails,
            // leave the device's active format untouched.
            if (try? dev.lockForConfiguration()) != nil {
                dev.activeFormat = fmt

                // Verify the format change actually took effect. Some devices
                // silently reject a requested format; if so, warn and keep
                // the device's existing format rather than proceeding blind.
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

        // Hardware-encoded MP4 dump: capture the same full-resolution stream
        // to disk. The per-recording delegate is retained by the key monitor's
        // capture list.
        let movieDelegate = MovieDelegate()
        let movieOutput = AVCaptureMovieFileOutput()
        let dumpAvailable = session.canAddOutput(movieOutput)
        if dumpAvailable {
            session.addOutput(movieOutput)
        } else {
            logWarning("dump unavailable: movie output not supported by this session")
        }
        var isDumping = false
        movieDelegate.onFinished = { url in
            print("Dump saved: \(url.path)")
        }
        movieDelegate.onError = { error in
            logWarning("dump failed: \(error.localizedDescription)")
        }

        let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        guard dims.width > 0 && dims.height > 0 else {
            logError("capture device reported invalid dimensions")
            exit(1)
        }

        let scale = fullRes ? 1.0 : 0.5
        let windowWidth = Int(CGFloat(dims.width) * scale)
        let windowHeight = Int(CGFloat(dims.height) * scale)

        // Center the window on the main screen. AppKit screen coordinates have
        // y=0 at the bottom-left, so add the screen's origin to the centering
        // offset.
        guard let screen = NSScreen.main else {
            logError("no main screen found")
            exit(1)
        }
        let screenOrigin = screen.frame.origin
        let screenHeight = screen.frame.height
        let centeredX = screenOrigin.x + (screen.frame.width - CGFloat(windowWidth)) / 2
        let centeredY = screenOrigin.y + (screenHeight - CGFloat(windowHeight)) / 2

        let win = Win(contentRect: NSRect(
            x: centeredX, y: centeredY,
            width: CGFloat(windowWidth),
            height: CGFloat(windowHeight)),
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

        // Hotkey / usage overlay (toggled with "h")
        let overlay = NSView()
        overlay.wantsLayer = true
        overlay.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        overlay.layer?.cornerRadius = 10
        overlay.layer?.masksToBounds = true
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.isHidden = true

        let overlayLabel = NSTextField(labelWithString: """
        Cap v07

        Hotkeys
          h          toggle this overlay
          s          toggle dumping the stream to disk (MP4)
          f          fullscreen
          t          always-on-top
          Escape     quit (normal mode)
          Cmd+Q      quit

        Usage
          cap_v07 [--full] [--query] [device:format | device substring]
          --full     full-res window (default: half)
          --query    list devices + formats, then exit
          [device:format]  e.g. 1:2  (from --query)
          [substring]  pick device by name
        """)
        overlayLabel.isBordered = false
        overlayLabel.isEditable = false
        overlayLabel.isSelectable = false
        overlayLabel.lineBreakMode = .byWordWrapping
        overlayLabel.usesSingleLineMode = false
        overlayLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        overlayLabel.textColor = .white
        overlayLabel.alignment = .left
        overlayLabel.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(overlayLabel)

        // Add the overlay to the view hierarchy BEFORE activating constraints,
        // otherwise the anchors have no common ancestor.
        contentView.addSubview(overlay)

        let labelLeading = overlayLabel.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 14)
        let labelTop = overlayLabel.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 12)
        let labelWidth = overlayLabel.widthAnchor.constraint(equalTo: overlay.widthAnchor, constant: -28)
        let overlayWidth = overlay.widthAnchor.constraint(equalToConstant: 360)
        let overlayHeight = overlay.heightAnchor.constraint(equalToConstant: 230)
        let overlayTrailing = overlay.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
        let overlayBottom = overlay.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: 16)
        NSLayoutConstraint.activate([labelLeading, labelTop, labelWidth,
                                     overlayWidth, overlayHeight,
                                     overlayTrailing, overlayBottom])

        // Stop the capture session explicitly before quitting so the device is
        // released promptly instead of relying on process teardown. If a dump
        // is in progress, stop it too so the file is finalized as the session
        // stops.
        func quit() {
            if isDumping {
                movieOutput.stopRecording()
                isDumping = false
            }
            if session.isRunning {
                session.stopRunning()
            }
            NSApp.terminate(nil)
        }

        var onTop = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let cmd = e.modifierFlags.contains(.command)
            // In fullscreen, Escape must reach the system so it can exit
            // fullscreen — don't consume it.
            if e.keyCode == 53 && !win.styleMask.contains(.fullScreen) {
                quit()
                return nil
            }
            if cmd && e.charactersIgnoringModifiers == "q" {
                quit()
                return nil
            }
            if e.charactersIgnoringModifiers == "h" {
                overlay.isHidden.toggle()
                return nil
            }
            if e.charactersIgnoringModifiers == "s" {
                guard dumpAvailable else {
                    logWarning("dump unavailable")
                    return nil
                }
                if !isDumping {
                    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                        .appendingPathComponent("capture-\(dumpTimestamp()).mp4")
                    movieOutput.startRecording(to: url, recordingDelegate: movieDelegate)
                    isDumping = true
                    print("Dumping to \(url.path)")
                } else {
                    movieOutput.stopRecording()
                    isDumping = false
                    print("Dump stopped")
                }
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
