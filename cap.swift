// swiftc -O cap.swift -o cap
import Cocoa
import AVFoundation

final class Win: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let devs = AVCaptureDevice.DiscoverySession(
    deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
// optional name filter: CommandLine.arguments.dropFirst().first
let pick = CommandLine.arguments.dropFirst().first
guard let dev = devs.first(where: { pick == nil || $0.localizedName.contains(pick!) }),
      let input = try? AVCaptureDeviceInput(device: dev) else {
    print("devices:", devs.map(\.localizedName)); exit(1)
}

// pick highest res, then highest fps
if let fmt = dev.formats.max(by: {
    let a = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
    let b = CMVideoFormatDescriptionGetDimensions($1.formatDescription)
    return (Int(a.width) * Int(a.height), $0.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
         < (Int(b.width) * Int(b.height), $1.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
}) {
    try? dev.lockForConfiguration()
    dev.activeFormat = fmt
    dev.unlockForConfiguration()
}

let session = AVCaptureSession()
session.addInput(input)

let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
let win = Win(contentRect: NSRect(x: 100, y: 100, width: Int(dims.width)/2, height: Int(dims.height)/2),
              styleMask: [.borderless, .resizable],
              backing: .buffered, defer: false)
win.isMovableByWindowBackground = true
win.backgroundColor = .black
win.contentAspectRatio = NSSize(width: Int(dims.width), height: Int(dims.height))
win.level = .floating   // remove for normal stacking

let view = NSView(frame: win.contentView!.bounds)
view.wantsLayer = true
let layer = AVCaptureVideoPreviewLayer(session: session)
layer.videoGravity = .resizeAspect
layer.frame = view.bounds
layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
view.layer!.addSublayer(layer)
view.autoresizingMask = [.width, .height]
win.contentView!.addSubview(view)
win.makeKeyAndOrderFront(nil)

NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
    let cmd = e.modifierFlags.contains(.command)
    if e.keyCode == 53 || (cmd && e.charactersIgnoringModifiers == "q") { NSApp.terminate(nil); return nil }
    if e.charactersIgnoringModifiers == "f" { win.toggleFullScreen(nil); return nil }
    return e
}

AVCaptureDevice.requestAccess(for: .video) { ok in
    if ok { session.startRunning() } else { print("camera denied"); exit(1) }
}
app.activate(ignoringOtherApps: true)
app.run()
