import AppKit
import Combine
import NightWorkerCore

/// The menu bar picture. Active: a person at a computer under a moon, with lines
/// moving on the screen. Inactive: an empty desk with the screen off.
enum MenuIcon {
    static let frameCount = 4

    static func size(active: Bool) -> NSSize {
        active ? NSSize(width: 32, height: 18) : NSSize(width: 22, height: 18)
    }

    /// Lengths of the three lines on the screen, per animation frame.
    private static let lines: [[CGFloat]] = [[7.6, 4.4, 6.2], [4.4, 7.6, 3.4], [6.2, 3.4, 7.6], [3.4, 6.2, 5]]

    static func image(active: Bool, frame: Int) -> NSImage {
        let img = NSImage(size: size(active: active), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            if active { drawActive(frame: frame) } else { drawInactive() }
            return true
        }
        img.isTemplate = true
        return img
    }

    private static func monitor(_ rect: NSRect, radius: CGFloat, baseHalf: CGFloat, weight: CGFloat) {
        let screen = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        screen.lineWidth = weight
        screen.stroke()
        let stand = NSBezierPath()
        stand.move(to: NSPoint(x: rect.midX, y: rect.minY))
        stand.line(to: NSPoint(x: rect.midX, y: 1.6))
        stand.move(to: NSPoint(x: rect.midX - baseHalf, y: 1.3))
        stand.line(to: NSPoint(x: rect.midX + baseHalf, y: 1.3))
        stand.lineWidth = weight
        stand.lineCapStyle = .round
        stand.stroke()
    }

    /// Screen off, nobody there. Same weight as other menu bar icons.
    private static func drawInactive() {
        monitor(NSRect(x: 2, y: 5, width: 18, height: 11.6), radius: 2.4, baseHalf: 4, weight: 1.7)
    }

    private static func drawActive(frame: Int) {
        monitor(NSRect(x: 14.2, y: 4.2, width: 12.6, height: 7.9), radius: 1.9, baseHalf: 3.2, weight: 1.6)

        // Lines "running" on the screen
        let set = lines[((frame % frameCount) + frameCount) % frameCount]
        let text = NSBezierPath()
        for (i, len) in set.enumerated() {
            let y = 9.9 - CGFloat(i) * 1.85
            text.move(to: NSPoint(x: 16.7, y: y))
            text.line(to: NSPoint(x: 16.7 + len, y: y))
        }
        text.lineWidth = 1.1
        text.lineCapStyle = .round
        text.stroke()

        // Person: head, body, arm reaching to the desk
        NSBezierPath(ovalIn: NSRect(x: 2.7, y: 11, width: 5.6, height: 5.6)).fill()
        NSBezierPath(roundedRect: NSRect(x: 1.4, y: 0.6, width: 8.2, height: 9.2), xRadius: 3.4, yRadius: 3.4).fill()
        let arm = NSBezierPath()
        arm.move(to: NSPoint(x: 8.4, y: 6.8))
        arm.line(to: NSPoint(x: 12.8, y: 5.4))
        arm.lineWidth = 1.9
        arm.lineCapStyle = .round
        arm.stroke()

        // Crescent moon, top right, with a clear gap around it
        let ctx = NSGraphicsContext.current
        ctx?.compositingOperation = .destinationOut
        NSBezierPath(ovalIn: NSRect(x: 23.9, y: 9.9, width: 9.2, height: 9.2)).fill()
        ctx?.compositingOperation = .sourceOver
        NSBezierPath(ovalIn: NSRect(x: 25.2, y: 11.2, width: 6.6, height: 6.6)).fill()
        ctx?.compositingOperation = .destinationOut
        NSBezierPath(ovalIn: NSRect(x: 27.7, y: 12.8, width: 6, height: 6)).fill()
        ctx?.compositingOperation = .sourceOver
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
