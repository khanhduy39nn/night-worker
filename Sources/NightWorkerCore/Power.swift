import AppKit
import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac awake (the display may still sleep).
public final class KeepAwake {
    private var id: IOPMAssertionID = 0
    public private(set) var isOn = false

    public init() {}

    public func start() {
        guard !isOn else { return }
        let r = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Night Worker is active" as CFString,
            &id)
        isOn = r == kIOReturnSuccess
    }

    public func stop() {
        guard isOn else { return }
        IOPMAssertionRelease(id)
        isOn = false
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

    /// Asks the given apps to quit. Returns how many were running.
    @discardableResult
    public static func quitApps(_ bundleIDs: [String]) -> Int {
        var n = 0
        for id in bundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                app.terminate()
                n += 1
            }
        }
        return n
    }
}
