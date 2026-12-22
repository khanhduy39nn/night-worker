import AppKit
import CoreGraphics
import Foundation

public struct DisplayInfo: Identifiable, Equatable {
    public var id: CGDirectDisplayID
    public var key: String
    public var name: String
    public var isBuiltin: Bool
    /// 0...1, nil when the display cannot report or change brightness.
    public var brightness: Double?
    public var isOff: Bool
}

struct OffDisplay: Codable {
    var id: UInt32
    var key: String
    var name: String
    var method: OffMethod
    var restoreBrightness: Double?
}

/// Reads and changes brightness of every display and switches external displays off / on.
public final class DisplayManager {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "nightworker.ddc")
    private var ddcCache: [CGDirectDisplayID: (current: Int, max: Int)] = [:]
    private var pending: [CGDirectDisplayID: Double] = [:]
    private var off: [OffDisplay] = []
    /// Slider value of every external display that is dimmed by software right now.
    private var software: [CGDirectDisplayID: (slider: Double, picture: Double)] = [:]
    /// Monitors whose cached backlight value must be read again (after displays changed).
    private var stale = Set<CGDirectDisplayID>()
    private var guardTimer: DispatchSourceTimer?

    /// Many monitors are still bright at their own minimum, so the slider is split:
    /// above this point it drives the monitor's backlight, below it the backlight stays at
    /// minimum and the picture itself is darkened. A monitor without DDC is darkened over the whole slider.
    static let softwareSplit = 0.3
    /// Picture level at slider 0: almost black, still readable enough to find the way back.
    static let softwareFloor = 0.05

    public init() {
        if let data = try? Data(contentsOf: Paths.offDisplays),
           let list = try? JSONDecoder().decode([OffDisplay].self, from: data) {
            off = list
        }
    }

    // MARK: List

    private func onlineIDs() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return Array(ids.prefix(Int(n)))
    }

    public static func key(for id: CGDirectDisplayID) -> String {
        if CGDisplayIsBuiltin(id) != 0 { return "builtin" }
        return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    private func name(for id: CGDirectDisplayID) -> String {
        for s in NSScreen.screens {
            if let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber, n.uint32Value == id {
                return s.localizedName
            }
        }
        return CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display \(id)"
    }

    public func list() -> [DisplayInfo] {
        let online = onlineIDs()
        lock.lock()
        // A disconnected display that is online again was re-plugged: forget it.
        let before = off.count
        off.removeAll { $0.method == .disconnect && online.contains($0.id) }
        let offNow = off
        lock.unlock()
        if offNow.count != before { saveOff() }

        var out: [DisplayInfo] = []
        for id in online {
            let builtin = CGDisplayIsBuiltin(id) != 0
            let isOff = offNow.contains { $0.id == id }
            let b: Double? = builtin ? Self.builtinBrightness(id) : (isOff ? nil : externalBrightness(id, online: online))
            out.append(DisplayInfo(id: id, key: Self.key(for: id), name: name(for: id), isBuiltin: builtin, brightness: b, isOff: isOff))
        }
        for o in offNow where !online.contains(o.id) {
            out.append(DisplayInfo(id: o.id, key: o.key, name: o.name, isBuiltin: false, brightness: nil, isOff: true))
        }
        return out.sorted { ($0.isBuiltin ? 0 : 1, $0.id) < ($1.isBuiltin ? 0 : 1, $1.id) }
    }

    // MARK: Brightness

    public func setBrightness(_ d: DisplayInfo, _ value: Double) {
        let v = min(1, max(0, value))
        if d.isBuiltin {
            Self.setBuiltinBrightness(d.id, v)
            return
        }
        lock.lock()
        let hasDDC = ddcCache[d.id] != nil
        lock.unlock()
        // Slider position -> backlight (0...1) and picture level (1 = untouched).
        let split = Self.softwareSplit
        let hardware = hasDDC ? max(0, (v - split) / (1 - split)) : 1
        let part = hasDDC ? min(1, v / split) : v
        let picture = Self.softwareFloor + part * (1 - Self.softwareFloor)
        lock.lock()
        software[d.id] = picture < 0.999 ? (v, picture) : nil
        let wasIdle = pending.isEmpty
        if hasDDC {
            pending[d.id] = hardware
            if let c = ddcCache[d.id] { ddcCache[d.id] = (Int((hardware * Double(c.max)).rounded()), c.max) }
        }
        lock.unlock()
        applyPicture(d.id, picture)
        // Sliders fire many times a second and DDC is slow: only the latest value is sent.
        if hasDDC, wasIdle { queue.async { self.drain() } }
    }

    /// Darkens (or restores) the picture of one display through its gamma table.
    /// macOS puts the tables back by itself when the app quits.
    private func applyPicture(_ id: CGDirectDisplayID, _ level: Double) {
        lock.lock()
        let anyDimmed = !software.isEmpty
        lock.unlock()
        if anyDimmed {
            Self.setGamma(id, level)
        } else {
            CGDisplayRestoreColorSyncSettings()
        }
        watchDimming(anyDimmed)
    }

    private static func setGamma(_ id: CGDirectDisplayID, _ level: Double) {
        let m = Float(min(1, max(0, level)))
        CGSetDisplayTransferByFormula(id, 0, m, 1, 0, m, 1, 0, m, 1)
    }

    /// Brightest value the display shows right now (1 = untouched picture).
    private static func gammaTop(_ id: CGDirectDisplayID) -> Double? {
        var r = [CGGammaValue](repeating: 0, count: 256), g = r, b = r
        var n: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, 256, &r, &g, &b, &n) == .success, n > 0 else { return nil }
        return Double(r[Int(n) - 1])
    }

    /// Other programs wipe our dimming: a game that opens or quits, Night Shift, a display change.
    /// Put it back, but only on a display where it is really gone, so nothing flickers.
    public func reapplyDimming() {
        lock.lock()
        let dimmed = software
        lock.unlock()
        for (id, entry) in dimmed {
            if let top = Self.gammaTop(id), abs(top - entry.picture) < 0.01 { continue }
            Self.setGamma(id, entry.picture)
        }
    }

    /// While a display is dimmed by software, look once a second whether the dimming is still there.
    private func watchDimming(_ on: Bool) {
        if !on {
            guardTimer?.cancel()
            guardTimer = nil
            return
        }
        guard guardTimer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.reapplyDimming() }
        t.resume()
        guardTimer = t
    }

    /// Slider position of an external display: software part + backlight part.
    private func externalBrightness(_ id: CGDirectDisplayID, online: [CGDirectDisplayID]) -> Double? {
        let hardware = ddcBrightness(id, online: online)
        lock.lock()
        let soft = software[id]
        lock.unlock()
        if let soft { return soft.slider }
        // No DDC: the picture is untouched, so the slider is at the top.
        guard let h = hardware else { return 1 }
        return Self.softwareSplit + h * (1 - Self.softwareSplit)
    }

    private func drain() {
        while true {
            lock.lock()
            guard let (id, v) = pending.first else { lock.unlock(); return }
            pending[id] = nil
            let max = ddcCache[id]?.max ?? 100
            lock.unlock()
            if let svc = service(for: id, online: onlineIDs()) {
                DDC.write(svc, vcp: DDC.brightness, value: UInt16((v * Double(max)).rounded()))
            }
        }
    }

    /// Waits until queued brightness changes are sent.
    public func flush() { queue.sync {} }

    private func service(for id: CGDirectDisplayID, online: [CGDirectDisplayID]) -> AnyObject? {
        // Matched by order. With several monitors of different models this can pick the wrong one.
        let externals = online.filter { CGDisplayIsBuiltin($0) == 0 }.sorted()
        let services = DDC.externalServices()
        guard let i = externals.firstIndex(of: id), i < services.count else { return nil }
        return services[i]
    }

    private func ddcBrightness(_ id: CGDirectDisplayID, online: [CGDirectDisplayID]) -> Double? {
        lock.lock()
        let cached = ddcCache[id]
        lock.unlock()
        lock.lock()
        let old = stale.contains(id)
        lock.unlock()
        if let c = cached, c.max > 0, !old { return Double(c.current) / Double(c.max) }
        let fresh = service(for: id, online: online).flatMap { DDC.read($0, vcp: DDC.brightness) }
        lock.lock()
        stale.remove(id)
        // A failed read keeps the last known value: a monitor does not lose DDC from one moment to the next.
        if let r = fresh, r.max > 0 { ddcCache[id] = r }
        let now = ddcCache[id]
        lock.unlock()
        guard let c = now, c.max > 0 else { return nil }
        return Double(c.current) / Double(c.max)
    }

    /// Read monitor values again next time (after displays change).
    /// The old values stay usable meanwhile, so a brightness change in between is still worked out right.
    public func invalidate() {
        lock.lock()
        stale = Set(ddcCache.keys)
        lock.unlock()
        reapplyDimming()
    }

    // MARK: Built-in display (DisplayServices)

    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32
    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: GetFn.self)
    }()
    private static let setFn: SetFn? = {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(s, to: SetFn.self)
    }()

    static func builtinBrightness(_ id: CGDirectDisplayID) -> Double? {
        guard let get = getFn else { return nil }
        var v: Float = 0
        return get(id, &v) == 0 ? Double(v) : nil
    }

    static func setBuiltinBrightness(_ id: CGDirectDisplayID, _ v: Double) {
        _ = setFn?(id, Float(v))
    }

    // MARK: External display off / on

    private typealias EnableFn = @convention(c) (CGDisplayConfigRef?, UInt32, Bool) -> Int32

    private static func setEnabled(_ id: CGDirectDisplayID, _ on: Bool) -> Bool {
        let rtld = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtld, "CGSConfigureDisplayEnabled") ?? dlsym(rtld, "SLSConfigureDisplayEnabled") else { return false }
        let fn = unsafeBitCast(sym, to: EnableFn.self)
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return false }
        if fn(cfg, id, on) != 0 {
            CGCancelDisplayConfiguration(cfg)
            return false
        }
        return CGCompleteDisplayConfiguration(cfg, .forSession) == .success
    }

    /// Switches an external display off. Falls back to a weaker method when the chosen one fails.
    /// Returns the method that was used.
    @discardableResult
    public func turnOff(_ d: DisplayInfo, method: OffMethod) -> OffMethod? {
        guard !d.isBuiltin, !d.isOff else { return nil }
        let online = onlineIDs()
        var used: OffMethod?
        var restore: Double?
        // Never disconnect the last display.
        if method == .disconnect, online.count > 1, Self.setEnabled(d.id, false) {
            used = .disconnect
        }
        if used == nil, method != .dim, let svc = service(for: d.id, online: online),
           DDC.write(svc, vcp: DDC.powerMode, value: 4) {
            used = .ddcStandby
        }
        if used == nil, let b = d.brightness {
            restore = b
            setBrightness(d, 0)
            used = .dim
        }
        guard let m = used else { return nil }
        lock.lock()
        off.append(OffDisplay(id: d.id, key: d.key, name: d.name, method: m, restoreBrightness: restore))
        lock.unlock()
        saveOff()
        return m
    }

    @discardableResult
    public func turnOn(_ d: DisplayInfo) -> Bool {
        lock.lock()
        let entry = off.first { $0.id == d.id }
        off.removeAll { $0.id == d.id }
        lock.unlock()
        saveOff()
        guard let e = entry else { return false }
        switch e.method {
        case .disconnect:
            return Self.setEnabled(e.id, true)
        case .ddcStandby:
            guard let svc = service(for: e.id, online: onlineIDs()) else { return false }
            return DDC.write(svc, vcp: DDC.powerMode, value: 1)
        case .dim:
            var shown = d
            shown.isOff = false
            setBrightness(shown, e.restoreBrightness ?? 0.5)
            return true
        }
    }

    /// Switches every display we turned off back on (used on launch and quit).
    public func turnOnAll() {
        for d in list() where d.isOff { turnOn(d) }
    }

    public var hasOffDisplays: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !off.isEmpty
    }

    private func saveOff() {
        Paths.ensureHome()
        lock.lock()
        let data = try? JSONEncoder().encode(off)
        lock.unlock()
        if let data { try? data.write(to: Paths.offDisplays, options: .atomic) }
    }
}
