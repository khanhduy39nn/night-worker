import Foundation

public enum Paths {
    /// Data folder. `NIGHTWORKER_HOME` overrides it (used for tests).
    public static var home: URL {
        if let p = ProcessInfo.processInfo.environment["NIGHTWORKER_HOME"], !p.isEmpty {
            return URL(fileURLWithPath: p)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NightWorker")
    }
    public static var settings: URL { home.appendingPathComponent("settings.json") }
    public static var state: URL { home.appendingPathComponent("state.json") }
    public static var offDisplays: URL { home.appendingPathComponent("displays-off.json") }

    public static func ensureHome() {
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }
}

public enum Links {
    public static let upgrade = URL(string: "https://github.com/khanhduy39nn/night-worker#pro-edition")!
    public static let repo = URL(string: "https://github.com/khanhduy39nn/night-worker")!
}

public enum IPC {
    public static let commandNotification = "com.nightworker.command"
    public static let bundleID = "com.nightworker.app"
}

/// How an external display is switched off in Active mode.
public enum OffMethod: String, Codable, CaseIterable {
    /// Disconnect it from macOS (windows move to the other display, the monitor sleeps by itself).
    case disconnect
    /// Ask the monitor to go to standby over DDC.
    case ddcStandby
    /// Only set its brightness to 0.
    case dim
}

public struct DisplayPrefs: Codable, Equatable {
    public var activeBrightness: Double?
    public var inactiveBrightness: Double?
    public init(activeBrightness: Double? = nil, inactiveBrightness: Double? = nil) {
        self.activeBrightness = activeBrightness
        self.inactiveBrightness = inactiveBrightness
    }
}

public struct Hotkey: Codable, Equatable {
    public var keyCode: UInt32
    /// Carbon modifier mask (cmd 256, shift 512, option 2048, control 4096).
    public var modifiers: UInt32
    public var label: String
    public init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }
    /// Control + Option + Command + N
    public static let standard = Hotkey(keyCode: 45, modifiers: 256 + 2048 + 4096, label: "⌃⌥⌘N")
}

public struct Settings: Codable, Equatable {
    public var displays: [String: DisplayPrefs] = [:]
    /// Brightness used in Active mode for a display that has no value yet.
    public var defaultActiveBrightness: Double = 0.1
    public var turnOffExternal: Bool = true
    public var externalOffMethod: OffMethod = .disconnect
    /// Switch Bluetooth off while Active (it is switched back on when Active ends).
    public var turnOffBluetooth: Bool = false
    /// Mute the Mac's sound while Active (unmuted again when Active ends).
    public var muteSound: Bool = false
    public var quitAppsEnabled: Bool = true
    /// Bundle ids to quit when Active starts.
    public var quitApps: [String] = []
    /// Turn Active on when one of `watchApps` keeps the Mac awake.
    public var autoDetect: Bool = true
    public var watchApps: [String] = ["KeepingYouAwake", "Amphetamine"]
    public var hotkeyEnabled: Bool = true
    public var hotkey: Hotkey = .standard
    public var licenseKey: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        displays = try c.decodeIfPresent([String: DisplayPrefs].self, forKey: .displays) ?? d.displays
        defaultActiveBrightness = try c.decodeIfPresent(Double.self, forKey: .defaultActiveBrightness) ?? d.defaultActiveBrightness
        turnOffExternal = try c.decodeIfPresent(Bool.self, forKey: .turnOffExternal) ?? d.turnOffExternal
        externalOffMethod = try c.decodeIfPresent(OffMethod.self, forKey: .externalOffMethod) ?? d.externalOffMethod
        turnOffBluetooth = try c.decodeIfPresent(Bool.self, forKey: .turnOffBluetooth) ?? d.turnOffBluetooth
        muteSound = try c.decodeIfPresent(Bool.self, forKey: .muteSound) ?? d.muteSound
        quitAppsEnabled = try c.decodeIfPresent(Bool.self, forKey: .quitAppsEnabled) ?? d.quitAppsEnabled
        quitApps = try c.decodeIfPresent([String].self, forKey: .quitApps) ?? d.quitApps
        autoDetect = try c.decodeIfPresent(Bool.self, forKey: .autoDetect) ?? d.autoDetect
        watchApps = try c.decodeIfPresent([String].self, forKey: .watchApps) ?? d.watchApps
        hotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotkeyEnabled) ?? d.hotkeyEnabled
        hotkey = try c.decodeIfPresent(Hotkey.self, forKey: .hotkey) ?? d.hotkey
        licenseKey = try c.decodeIfPresent(String.self, forKey: .licenseKey)
    }

    public static func load() -> Settings {
        guard let data = try? Data(contentsOf: Paths.settings),
              let s = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
        return s
    }

    public func save() {
        Paths.ensureHome()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) { try? data.write(to: Paths.settings, options: .atomic) }
    }
}

public enum ActivationSource: String, Codable {
    case manual, hotkey, cli, auto, schedule
}

public struct DisplayState: Codable {
    public var name: String
    public var key: String
    public var builtin: Bool
    public var brightness: Int?
    public var off: Bool
}

/// Written by the app after every change; read by the CLI.
public struct AppState: Codable {
    public var pid: Int32
    public var seq: Int
    public var active: Bool
    public var since: Date?
    public var source: ActivationSource?
    public var pro: Bool
    public var displays: [DisplayState]
    /// nil when Bluetooth state is unknown.
    public var bluetooth: Bool?
    public var message: String?

    public static func load() -> AppState? {
        guard let data = try? Data(contentsOf: Paths.state) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(AppState.self, from: data)
    }

    public func save() {
        Paths.ensureHome()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) { try? data.write(to: Paths.state, options: .atomic) }
    }

    public var appIsRunning: Bool { pid > 0 && kill(pid, 0) == 0 }
}
