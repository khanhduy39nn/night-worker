import AppKit
import Combine
import Foundation

/// The one owner of Night Worker state. Lives in the menu bar app; the CLI talks to it.
/// Use it on the main thread.
public final class NightWorkerController: ObservableObject {
    @Published public private(set) var active = false
    @Published public private(set) var since: Date?
    @Published public private(set) var source: ActivationSource?
    @Published public private(set) var displays: [DisplayInfo] = []
    @Published public private(set) var license: LicenseInfo?
    /// Apps the last Active session closed. Kept after Active ends, so they can be opened again.
    public private(set) var appsClosedByActive: [URL] = []
    @Published public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if settings.licenseKey != oldValue.licenseKey { refreshLicense() }
        }
    }

    /// Extra command handlers (the Pro edition adds its own). Return a message when handled.
    public var commandHandlers: [([String]) -> String?] = []

    public let displayManager = DisplayManager()
    private let awake = KeepAwake()
    private let background = DispatchQueue(label: "nightworker.refresh")
    private var seq = 0
    private var lastMessage: String?
    private var lastWatched = false
    /// True when this Active session switched Bluetooth off, so only then is it switched back on.
    private var bluetoothTurnedOff = false
    /// True when this Active session muted the sound, so only then is it unmuted.
    private var soundMuted = false
    private var timer: Timer?

    public init() {
        settings = Settings.load()
        refreshLicense()
    }

    public var isPro: Bool { license != nil }

    // MARK: Lifecycle

    public func start() {
        // Displays left off by a crash or a kill come back on launch.
        if displayManager.hasOffDisplays { displayManager.turnOnAll() }
        displays = displayManager.list()
        writeState()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        tick()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.displayManager.invalidate()
            self?.refreshDisplays()
        }
    }

    public func shutdown() {
        timer?.invalidate()
        if active { deactivate() }
        displayManager.turnOnAll()
        displayManager.flush()
        CGDisplayRestoreColorSyncSettings()
        try? FileManager.default.removeItem(at: Paths.state)
    }

    private func tick() {
        let watched = settings.autoDetect && Power.watchedAppKeepsAwake(settings.watchApps)
        if watched, !lastWatched, !active { activate(source: .auto) }
        if !watched, lastWatched, active, source == .auto { deactivate() }
        lastWatched = watched
        displayManager.reapplyDimming()
    }

    // MARK: Active mode

    public func activate(source: ActivationSource) {
        guard !active else { return }
        let current = displayManager.list()
        // Remember today's brightness so Inactive can put it back.
        for d in current where !d.isOff {
            if let b = d.brightness { settings.displays[d.key, default: DisplayPrefs()].inactiveBrightness = b }
        }
        awake.start()
        for d in current where !d.isOff {
            if !d.isBuiltin, settings.turnOffExternal {
                displayManager.turnOff(d, method: settings.externalOffMethod)
            } else if d.brightness != nil {
                displayManager.setBrightness(d, settings.displays[d.key]?.activeBrightness ?? settings.defaultActiveBrightness)
            }
        }
        if settings.turnOffBluetooth, Bluetooth.isOn() == true {
            bluetoothTurnedOff = Bluetooth.set(false)
        }
        if settings.muteSound, Sound.isMuted() == false {
            soundMuted = Sound.setMuted(true)
        }
        appsClosedByActive = settings.quitAppsEnabled ? Power.quitApps(settings.quitApps) : []
        active = true
        since = Date()
        self.source = source
        refreshDisplays()
    }

    public func deactivate() {
        guard active else { return }
        awake.stop()
        if soundMuted {
            Sound.setMuted(false)
            soundMuted = false
        }
        if bluetoothTurnedOff {
            Bluetooth.set(true)
            bluetoothTurnedOff = false
        }
        for d in displayManager.list() {
            if d.isOff {
                // A display that was off kept its own brightness.
                displayManager.turnOn(d)
            } else if d.brightness != nil, let b = settings.displays[d.key]?.inactiveBrightness {
                displayManager.setBrightness(d, b)
            }
        }
        active = false
        since = nil
        source = nil
        refreshDisplays()
        // A reconnected display needs a moment before it shows up again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.displayManager.invalidate()
            self?.refreshDisplays()
        }
    }

    public func toggle(source: ActivationSource) {
        if active { deactivate() } else { activate(source: source) }
    }

    /// Leaves Active mode, then puts the Mac to sleep.
    public func sleepNow() {
        deactivate()
        displayManager.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Power.sleepNow() }
    }

    // MARK: Displays

    public func refreshDisplays() {
        background.async { [weak self] in
            guard let self else { return }
            let list = self.displayManager.list()
            DispatchQueue.main.async {
                self.displays = list
                self.writeState()
            }
        }
    }

    /// Sets brightness now and remembers it for the current mode.
    /// A change made while Active is kept for the next Active only with Pro.
    public func setBrightness(_ d: DisplayInfo, _ value: Double) {
        let v = min(1, max(0, value))
        displayManager.setBrightness(d, v)
        var prefs = settings.displays[d.key] ?? DisplayPrefs()
        if !active { prefs.inactiveBrightness = v } else if isPro { prefs.activeBrightness = v }
        settings.displays[d.key] = prefs
        if let i = displays.firstIndex(where: { $0.id == d.id }) { displays[i].brightness = v }
        writeState()
    }

    public func setDisplay(_ d: DisplayInfo, on: Bool) {
        if on { displayManager.turnOn(d) } else { displayManager.turnOff(d, method: settings.externalOffMethod) }
        refreshDisplays()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.displayManager.invalidate()
            self?.refreshDisplays()
        }
    }

    // MARK: License

    private func refreshLicense() {
        license = settings.licenseKey.flatMap { License.verify($0) }
    }

    // MARK: Commands (from the CLI)

    private func targets(_ t: String) -> [DisplayInfo] {
        switch t.lowercased() {
        case "all": return displays
        case "builtin": return displays.filter { $0.isBuiltin }
        case "external": return displays.filter { !$0.isBuiltin }
        default:
            if let n = Int(t), n >= 1, n <= displays.count { return [displays[n - 1]] }
            return displays.filter { $0.name.lowercased().contains(t.lowercased()) }
        }
    }

    public func handle(command: String) {
        let args = command.split(separator: " ").map(String.init)
        lastMessage = run(args)
        writeState()
    }

    private func run(_ args: [String]) -> String? {
        guard let verb = args.first else { return "empty command" }
        // Switching Active from the command line is a Pro feature.
        if ["on", "off", "toggle"].contains(verb), !isPro {
            return "error: '\(verb)' from the command line needs Night Worker Pro (enter a license key in Settings > Pro)"
        }
        switch verb {
        case "on": activate(source: .cli)
        case "off": deactivate()
        case "toggle": toggle(source: .cli)
        case "sleep": sleepNow()
        case "refresh":
            displayManager.invalidate()
            refreshDisplays()
        case "brightness":
            guard args.count == 3, let pct = Double(args[2]), pct >= 0, pct <= 100 else { return "usage: brightness <target> <0-100>" }
            let list = targets(args[1]).filter { !$0.isOff && $0.brightness != nil }
            if list.isEmpty { return "no display matches '\(args[1])'" }
            for d in list { setBrightness(d, pct / 100) }
        case "display":
            guard args.count == 3, args[2] == "on" || args[2] == "off" else { return "usage: display <target> on|off" }
            let list = targets(args[1]).filter { !$0.isBuiltin }
            if list.isEmpty { return "no external display matches '\(args[1])'" }
            for d in list { setDisplay(d, on: args[2] == "on") }
        case "quit":
            DispatchQueue.main.async { NSApp.terminate(nil) }
        default:
            for h in commandHandlers {
                if let msg = h(args) { return msg.isEmpty ? nil : msg }
            }
            return "unknown command '\(verb)'"
        }
        return nil
    }

    // MARK: State file

    public func writeState() {
        seq += 1
        AppState(
            pid: getpid(), seq: seq, active: active, since: since, source: source, pro: isPro,
            displays: displays.map {
                DisplayState(name: $0.name, key: $0.key, builtin: $0.isBuiltin,
                             brightness: $0.brightness.map { Int(($0 * 100).rounded()) }, off: $0.isOff)
            },
            bluetooth: settings.turnOffBluetooth ? Bluetooth.isOn() : nil,
            message: lastMessage
        ).save()
    }
}
