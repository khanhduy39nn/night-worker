import AppKit
import CoreAudio
import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac awake like KeepingYouAwake does (`caffeinate -di`): no idle sleep and no idle display sleep,
/// so the screen saver and the "require password" lock do not kick in while Active.
/// Night Worker dims the built-in display itself, so the panel stays dark without the Mac locking.
public final class KeepAwake {
    private var systemID: IOPMAssertionID = 0
    private var displayID: IOPMAssertionID = 0
    public private(set) var isOn = false

    public init() {}

    private static func create(_ type: String, _ id: inout IOPMAssertionID) -> Bool {
        IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Night Worker is active" as CFString,
            &id) == kIOReturnSuccess
    }

    public func start() {
        guard !isOn else { return }
        let system = Self.create(kIOPMAssertionTypePreventUserIdleSystemSleep as String, &systemID)
        // Best effort: if this one fails the Mac still stays awake, only the display may sleep.
        let display = Self.create(kIOPMAssertionTypePreventUserIdleDisplaySleep as String, &displayID)
        if !display { displayID = 0 }
        if !system { systemID = 0 }
        isOn = system || display
    }

    public func stop() {
        guard isOn else { return }
        if systemID != 0 { IOPMAssertionRelease(systemID); systemID = 0 }
        if displayID != 0 { IOPMAssertionRelease(displayID); displayID = 0 }
        isOn = false
    }
}

/// Bluetooth power, through the same system calls the Bluetooth menu uses.
public enum Bluetooth {
    private typealias GetFn = @convention(c) () -> Int32
    private typealias SetFn = @convention(c) (Int32) -> Void
    private static let lib = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW)

    /// macOS kills an app that touches Bluetooth without this text in its Info.plist,
    /// so a build without it (for example `swift run`) leaves Bluetooth alone.
    public static var allowed: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
    }

    /// nil when the Mac has no Bluetooth or the state cannot be read.
    public static func isOn() -> Bool? {
        guard allowed, let lib, let s = dlsym(lib, "IOBluetoothPreferenceGetControllerPowerState") else { return nil }
        return unsafeBitCast(s, to: GetFn.self)() != 0
    }

    @discardableResult
    public static func set(_ on: Bool) -> Bool {
        guard allowed, let lib, let s = dlsym(lib, "IOBluetoothPreferenceSetControllerPowerState") else { return false }
        unsafeBitCast(s, to: SetFn.self)(on ? 1 : 0)
        return true
    }
}

/// Mute switch of the Mac's sound output (the same one as the mute key).
public enum Sound {
    private static var device: AudioObjectID {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static var mute = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                         mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    /// nil when the output device has no mute switch.
    public static func isMuted() -> Bool? {
        let d = device
        guard d != 0, AudioObjectHasProperty(d, &mute) else { return nil }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(d, &mute, 0, nil, &size, &v) == noErr else { return nil }
        return v != 0
    }

    @discardableResult
    public static func setMuted(_ on: Bool) -> Bool {
        let d = device
        guard d != 0, AudioObjectHasProperty(d, &mute) else { return false }
        var v: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(d, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }
}

public enum Power {
    public static func sleepNow() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["sleepnow"]
        try? p.run()
    }

    private static func processName(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buf, UInt32(buf.count))
        return String(cString: buf)
    }

    private static func parentPID(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }

    /// True when one of the watched apps (or a `caffeinate` it started) keeps the Mac awake.
    public static func watchedAppKeepsAwake(_ names: [String]) -> Bool {
        var ref: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&ref) == kIOReturnSuccess,
              let dict = ref?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let watched = Set(names.map { $0.lowercased() })
        let me = getpid()
        for (pidNumber, assertions) in dict {
            let pid = pidNumber.int32Value
            guard pid != me else { continue }
            let holds = assertions.contains { a in
                let type = (a["AssertType"] as? String) ?? ""
                return type.contains("PreventUserIdle") || type.contains("NoIdleSleep") || type.contains("PreventSystemSleep")
            }
            guard holds else { continue }
            let name = processName(pid).lowercased()
            if watched.contains(name) { return true }
            if name == "caffeinate", watched.contains(processName(parentPID(pid)).lowercased()) { return true }
        }
        return false
    }

    /// Asks the given apps to quit. Returns where the ones that were running live, so they can be opened again.
    @discardableResult
    public static func quitApps(_ bundleIDs: [String]) -> [URL] {
        var urls: [URL] = []
        for id in bundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                if let url = app.bundleURL, !urls.contains(url) { urls.append(url) }
                app.terminate()
            }
        }
        return urls
    }
}
