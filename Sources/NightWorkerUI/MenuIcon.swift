import AppKit
import Combine
import NightWorkerCore

/// The menu bar picture: a crescent moon inside a ring.
/// Active: the ring is solid with a gap that travels round. Inactive: a still, dashed ring.
enum MenuIcon {
    static let frameCount = 8
    static let size = NSSize(width: 20, height: 18)

    static func image(active: Bool, frame: Int) -> NSImage {
        let f = ((frame % frameCount) + frameCount) % frameCount
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let center = NSPoint(x: 10, y: 9)
            let ring = NSBezierPath()
            if active {
                let start = 90 - CGFloat(f) * (360 / CGFloat(frameCount))
                ring.appendArc(withCenter: center, radius: 7.9, startAngle: start, endAngle: start - 280, clockwise: true)
                ring.lineWidth = 1.7
            } else {
                ring.appendArc(withCenter: center, radius: 7.9, startAngle: 0, endAngle: 360)
                ring.lineWidth = 1.3
                // 12 dashes round the ring
                ring.setLineDash([1.6, 2.536], count: 2, phase: 0)
            }
            ring.lineCapStyle = .round
            ring.stroke()
            crescent(NSPoint(x: 9.5, y: 9), 5.2, NSPoint(x: 12.2, y: 10.4), 4.4)
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Fills the part of circle 1 that is outside circle 2.
    private static func crescent(_ c1: NSPoint, _ r1: CGFloat, _ c2: NSPoint, _ r2: CGFloat) {
        func circle(_ c: NSPoint, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(rect: NSRect(x: -10, y: -10, width: 60, height: 40))
        clip.append(circle(c2, r2).reversed)
        clip.addClip()
        circle(c1, r1).fill()
        NSGraphicsContext.restoreGraphicsState()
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
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.frame = (self.frame + 1) % MenuIcon.frameCount
            }
            // .common keeps it moving while a menu is open.
            RunLoop.main.add(t, forMode: .common)
            self?.timer = t
        }.store(in: &bag)
    }
}
