import AppKit
import NightWorkerCore
import SwiftUI

/// Development aid: with NIGHTWORKER_SNAPSHOT=<folder> the app saves pictures of the
/// panel and the settings window there, so the UI can be checked without clicking.
enum Snapshot {
    static func runIfAsked(controller: NightWorkerController) {
        guard let dir = ProcessInfo.processInfo.environment["NIGHTWORKER_SNAPSHOT"], !dir.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            save(AnyView(PanelView(c: controller).background(.regularMaterial)), to: dir + "/panel.png")
            save(AnyView(SettingsView(c: controller)), to: dir + "/settings.png")
        }
    }

    private static func save(_ view: AnyView, to path: String) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        window.orderOut(nil)
    }
}
