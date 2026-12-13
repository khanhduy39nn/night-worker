import AppKit
import Combine
import NightWorkerCore

/// The menu bar picture. Active: a person at a computer under a moon, with lines
/// moving on the screen. Inactive: an empty desk with the screen off, drawn faint.
enum MenuIcon {
    static let size = NSSize(width: 30, height: 18)
    static let frameCount = 4

    /// Lengths of the three lines on the screen, per animation frame.
    private static let lines: [[CGFloat]] = [[7, 4, 6], [4, 7, 3], [6, 3, 7], [3, 6, 5]]

    static func image(active: Bool, frame: Int) -> NSImage {
        let img = NSImage(size: size, flipped: false) { _ in
            draw(active: active, frame: frame)
            return true
        }
        img.isTemplate = true
        return img
    }

    private static func draw(active: Bool, frame: Int) {
        let ink = NSColor.black.withAlphaComponent(active ? 1 : 0.45)
        ink.setStroke()
        ink.setFill()

        // Monitor with its stand
        let screen = NSBezierPath(roundedRect: NSRect(x: 13.6, y: 3.6, width: 11, height: 7.6), xRadius: 1.4, yRadius: 1.4)
        screen.lineWidth = 1.2
        screen.stroke()
        let stand = NSBezierPath()
        stand.move(to: NSPoint(x: 19.1, y: 3.6))
        stand.line(to: NSPoint(x: 19.1, y: 1.6))
        stand.move(to: NSPoint(x: 16.4, y: 1.3))
        stand.line(to: NSPoint(x: 21.8, y: 1.3))
        stand.lineWidth = 1.2
        stand.lineCapStyle = .round
        stand.stroke()

        guard active else { return }

        // Lines "running" on the screen
        let set = lines[((frame % frameCount) + frameCount) % frameCount]
        let text = NSBezierPath()
        for (i, len) in set.enumerated() {
            let y = 9.3 - CGFloat(i) * 1.9
            text.move(to: NSPoint(x: 15.6, y: y))
            text.line(to: NSPoint(x: 15.6 + len, y: y))
        }
        text.lineWidth = 1
        text.lineCapStyle = .round
        text.stroke()

        // Person: head, body, arm reaching to the desk
        NSBezierPath(ovalIn: NSRect(x: 3.6, y: 10.2, width: 4.8, height: 4.8)).fill()
        NSBezierPath(roundedRect: NSRect(x: 2.6, y: 0.8, width: 6.8, height: 8.4), xRadius: 2.8, yRadius: 2.8).fill()
        let arm = NSBezierPath()
        arm.move(to: NSPoint(x: 8.2, y: 6.4))
        arm.line(to: NSPoint(x: 12.4, y: 5.2))
        arm.lineWidth = 1.6
        arm.lineCapStyle = .round
        arm.stroke()

        // Crescent moon, top right
        NSBezierPath(ovalIn: NSRect(x: 23.4, y: 11.6, width: 6, height: 6)).fill()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSBezierPath(ovalIn: NSRect(x: 25.6, y: 13.0, width: 5.4, height: 5.4)).fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
    }
}

/// Steps the animation while Active mode is on.
final class IconAnimator: ObservableObject {
    @Published private(set) var frame = 0
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()

    init(controller: NightWorkerController) {
        controller.$active.removeDuplicates().sink { [weak self] on in
            self?.timer?.invalidate()
            self?.timer = nil
            self?.frame = 0
            guard on else { return }
            let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.frame = (self.frame + 1) % MenuIcon.frameCount
            }
            // .common keeps it moving while a menu is open.
            RunLoop.main.add(t, forMode: .common)
            self?.timer = t
        }.store(in: &bag)
    }
}
