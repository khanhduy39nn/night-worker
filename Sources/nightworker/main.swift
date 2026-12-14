import Foundation
import NightWorkerCore

let usage = """
Night Worker — control the menu bar app from the terminal.

  nightworker on | off | toggle        Switch Active mode (Pro)
  nightworker status [--json]          Show mode and displays
  nightworker sleep                    Leave Active mode, then put the Mac to sleep
  nightworker brightness <target> <0-100>
  nightworker display <target> on|off  Switch an external display
  nightworker displays                 List displays (works without the app)
  nightworker quit                     Quit the app

  <target>: all | builtin | external | a number from `status` | part of a name
  (Pro) needs a license key. The Pro edition also adds: nightworker pro ...
"""

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func runningState() -> AppState? {
    guard let s = AppState.load(), s.appIsRunning else { return nil }
    return s
}

func launchApp() -> AppState? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-g", "-b", IPC.bundleID]
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { return nil }
    for _ in 0..<40 {
        if let s = runningState() { return s }
        usleep(250_000)
    }
    return nil
}

func printStatus(_ s: AppState, json: Bool) {
    if json {
        if let data = try? Data(contentsOf: Paths.state), let text = String(data: data, encoding: .utf8) { print(text) }
        return
    }
    var line = s.active ? "Active" : "Inactive"
    if s.active, let since = s.since {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        line += " since \(f.string(from: since))"
        if let src = s.source { line += " (\(src.rawValue))" }
    }
    print(line + (s.pro ? "  [Pro]" : ""))
    for (i, d) in s.displays.enumerated() {
        let value = d.off ? "off" : (d.brightness.map { "\($0)%" } ?? "n/a")
        print("  \(i + 1). \(d.name)\(d.builtin ? " (built-in)" : "")  \(value)")
    }
    if let bt = s.bluetooth { print("  Bluetooth \(bt ? "on" : "off")") }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let verb = args.first, verb != "help", verb != "--help", verb != "-h" else {
    print(usage)
    exit(0)
}

switch verb {
case "displays":
    for (i, d) in DisplayManager().list().enumerated() {
        let value = d.isOff ? "off" : (d.brightness.map { "\(Int(($0 * 100).rounded()))%" } ?? "n/a")
        print("\(i + 1). \(d.name)\(d.isBuiltin ? " (built-in)" : "")  \(value)  key=\(d.key)")
    }
case "status":
    guard let s = runningState() else {
        if args.contains("--json") { print("{\"running\": false}") } else { print("Night Worker is not running") }
        exit(3)
    }
    printStatus(s, json: args.contains("--json"))
case "on", "off", "toggle", "sleep", "brightness", "display", "quit", "refresh", "pro":
    var state = runningState()
    if state == nil {
        if verb == "sleep" {
            // Nothing to switch off first.
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["sleepnow"]
            try? p.run()
            p.waitUntilExit()
            exit(0)
        }
        if verb == "off" || verb == "quit" {
            print("Night Worker is not running")
            exit(0)
        }
        state = launchApp()
    }
    guard let before = state else { fail("Night Worker is not running and could not be started. Open the app first.") }
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name(IPC.commandNotification), object: args.joined(separator: " "), userInfo: nil, deliverImmediately: true)
    if verb == "quit" { exit(0) }
    var after: AppState?
    for _ in 0..<30 {
        usleep(100_000)
        if let s = AppState.load(), s.seq != before.seq { after = s; break }
    }
    guard var result = after else { fail("No answer from Night Worker") }
    if let msg = result.message, !msg.isEmpty {
        let isError = msg.hasPrefix("usage") || msg.hasPrefix("unknown") || msg.hasPrefix("no ") || msg.hasPrefix("error")
        if isError { fail(msg) }
        print(msg)
        exit(0)
    }
    // Display changes land a moment later.
    usleep(600_000)
    if let s = AppState.load() { result = s }
    printStatus(result, json: args.contains("--json"))
default:
    fail("Unknown command '\(verb)'.\n\n" + usage)
}
