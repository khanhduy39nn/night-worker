import AppKit
import Carbon.HIToolbox
import Combine
import NightWorkerCore
import SwiftUI

/// The Pro edition plugs in through this.
public protocol NightWorkerPlugin: AnyObject {
    var name: String { get }
    func start(controller: NightWorkerController)
    /// Extra block in the menu bar panel.
    func panelSection() -> AnyView?
    /// Extra tab in the settings window.
    func settingsTab() -> AnyView?
}

public enum NightWorkerMain {
    /// Starts the menu bar app. Never returns.
    public static func run(plugins: [NightWorkerPlugin] = []) {
        AppRuntime.shared.plugins = plugins
        NightWorkerSwiftUIApp.main()
    }
}

final class AppRuntime {
    static let shared = AppRuntime()
    let controller = NightWorkerController()
    lazy var iconAnimator = IconAnimator(controller: controller)
    var plugins: [NightWorkerPlugin] = []
    private var settingsWindow: NSWindow?
    private var bag = Set<AnyCancellable>()

    func start() {
        controller.start()
        plugins.forEach { $0.start(controller: controller) }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(IPC.commandNotification), object: nil, queue: .main
        ) { [weak self] note in
            if let cmd = note.object as? String { self?.controller.handle(command: cmd) }
        }
        HotkeyCenter.shared.action = { [weak self] in self?.controller.toggle(source: .hotkey) }
        controller.$settings
            .map { ($0.hotkeyEnabled, $0.hotkey) }
            .removeDuplicates { $0 == $1 }
            .sink { enabled, key in
                if enabled { HotkeyCenter.shared.register(key) } else { HotkeyCenter.shared.unregister() }
            }
            .store(in: &bag)
    }

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(c: controller)))
            w.title = "Night Worker Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        AppRuntime.shared.start()
        Snapshot.runIfAsked(controller: AppRuntime.shared.controller)
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppRuntime.shared.controller.shutdown()
    }
}

struct NightWorkerSwiftUIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var c = AppRuntime.shared.controller
    @ObservedObject private var icon = AppRuntime.shared.iconAnimator

    var body: some Scene {
        MenuBarExtra {
            PanelView(c: c)
        } label: {
            Image(nsImage: MenuIcon.image(active: c.active, frame: icon.frame))
        }
        .menuBarExtraStyle(.window)
    }
}

/// One global shortcut that toggles Active mode.
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var installed = false

    func register(_ key: Hotkey) {
        unregister()
        if !installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { HotkeyCenter.shared.action?() }
                return noErr
            }, 1, &spec, nil, nil)
            installed = true
        }
        let id = EventHotKeyID(signature: OSType(0x4E57_484B), id: 1)
        RegisterEventHotKey(key.keyCode, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let r = ref {
            UnregisterEventHotKey(r)
            ref = nil
        }
    }

    static func hotkey(from e: NSEvent) -> Hotkey? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0
        var label = ""
        if f.contains(.control) { mods += UInt32(controlKey); label += "⌃" }
        if f.contains(.option) { mods += UInt32(optionKey); label += "⌥" }
        if f.contains(.shift) { mods += UInt32(shiftKey); label += "⇧" }
        if f.contains(.command) { mods += UInt32(cmdKey); label += "⌘" }
        // A shortcut needs Control, Option or Command, or it would swallow normal typing.
        guard f.contains(.control) || f.contains(.option) || f.contains(.command),
              let ch = e.charactersIgnoringModifiers?.uppercased(), !ch.isEmpty else { return nil }
        return Hotkey(keyCode: UInt32(e.keyCode), modifiers: mods, label: label + ch)
    }
}
