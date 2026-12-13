import AppKit
import NightWorkerCore
import SwiftUI

/// Development aid: with NIGHTWORKER_SNAPSHOT=<folder> the app saves pictures of the
/// panel and the settings window there, so the UI can be checked without clicking.
enum Snapshot {
    static func runIfAsked(controller: NightWorkerController) {
        guard let dir = ProcessInfo.processInfo.environment["NIGHTWORKER_SNAPSHOT"], !dir.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            saveIcons(to: dir + "/icons.png")
            save(AnyView(PanelView(c: controller).background(.regularMaterial)), to: dir + "/panel.png")
            let size = NSSize(width: 540, height: SettingsView.height - 60)
            save(AnyView(GeneralTab(c: controller).frame(width: size.width, height: size.height)), to: dir + "/settings-general.png")
            save(AnyView(DisplaysTab(c: controller).frame(width: size.width, height: size.height)), to: dir + "/settings-displays.png")
            save(AnyView(AppsTab(c: controller).frame(width: size.width, height: size.height)), to: dir + "/settings-apps.png")
            save(AnyView(LicenseTab(c: controller).frame(width: size.width, height: size.height)), to: dir + "/settings-pro.png")
        }
    }

    /// All icon states side by side, enlarged, on a light and a dark strip.
    private static func saveIcons(to path: String) {
        let scale: CGFloat = 6
        let states: [(Bool, Int)] = [(false, 0)] + (0..<MenuIcon.frameCount).map { (true, $0) }
        let cell = NSSize(width: MenuIcon.size.width * scale + 20, height: MenuIcon.size.height * scale + 20)
        let img = NSImage(size: NSSize(width: cell.width * CGFloat(states.count), height: cell.height * 2), flipped: false) { rect in
            for (row, dark) in [false, true].enumerated() {
                (dark ? NSColor(white: 0.15, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: CGFloat(row) * cell.height, width: rect.width, height: cell.height).fill()
                for (i, s) in states.enumerated() {
                    let icon = MenuIcon.image(active: s.0, frame: s.1)
                    let tinted = NSImage(size: icon.size, flipped: false) { r in
                        icon.draw(in: r)
                        (dark ? NSColor.white : NSColor.black).set()
                        r.fill(using: .sourceIn)
                        return true
                    }
                    tinted.draw(in: NSRect(x: CGFloat(i) * cell.width + 10, y: CGFloat(row) * cell.height + 10,
                                           width: MenuIcon.size.width * scale, height: MenuIcon.size.height * scale))
                }
            }
            return true
        }
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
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
