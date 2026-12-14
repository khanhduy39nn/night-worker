import AppKit
import NightWorkerCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    /// Tall enough for the longest tab, so nothing has to scroll.
    static let height: CGFloat = 680

    @ObservedObject var c: NightWorkerController

    var body: some View {
        TabView {
            GeneralTab(c: c).tabItem { Label("General", systemImage: "gearshape") }
            DisplaysTab(c: c).tabItem { Label("Displays", systemImage: "display.2") }
            AppsTab(c: c).tabItem { Label("Apps", systemImage: "xmark.app") }
            ForEach(Array(AppRuntime.shared.plugins.enumerated()), id: \.offset) { _, p in
                if let tab = p.settingsTab() {
                    tab.tabItem { Label(p.name, systemImage: "star") }
                }
            }
            LicenseTab(c: c).tabItem { Label("Pro", systemImage: "key") }
        }
        .padding(16)
        .frame(width: 540, height: SettingsView.height)
    }
}

struct GeneralTab: View {
    @ObservedObject var c: NightWorkerController
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var recording = false
    @State private var monitor: Any?
    @State private var watchText = ""

    var body: some View {
        Form {
            Section("Start") {
                Toggle("Open Night Worker at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
            Section("In Active mode") {
                Toggle("Mute sound", isOn: $c.settings.muteSound)
                Toggle("Turn off Bluetooth", isOn: $c.settings.turnOffBluetooth)
                Text("Both are put back when Active ends. With Bluetooth off, a Bluetooth keyboard, mouse or headphones disconnect meanwhile.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Shortcut") {
                Toggle("Toggle Active mode with a shortcut", isOn: $c.settings.hotkeyEnabled)
                HStack {
                    Text("Shortcut")
                    Spacer()
                    Text(recording ? "Press the keys…" : c.settings.hotkey.label)
                        .monospaced()
                        .foregroundStyle(recording ? Color.accentColor : Color.primary)
                    Button(recording ? "Cancel" : "Change") { recording ? stopRecording() : startRecording() }
                }
            }
            Section("Detect automatically") {
                Toggle("Turn Active on when one of these apps keeps the Mac awake", isOn: $c.settings.autoDetect)
                TextField("Apps", text: $watchText, prompt: Text("KeepingYouAwake, Amphetamine"))
                    .onSubmit { saveWatch() }
                    .disabled(!c.settings.autoDetect)
                Text("App names, separated by commas. Press Return to save.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear { watchText = c.settings.watchApps.joined(separator: ", ") }
        .onDisappear { stopRecording() }
    }

    private func saveWatch() {
        c.settings.watchApps = watchText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func startRecording() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { // Escape
                stopRecording()
                return nil
            }
            if let key = HotkeyCenter.hotkey(from: e) {
                c.settings.hotkey = key
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
    }
}

struct DisplaysTab: View {
    @ObservedObject var c: NightWorkerController

    private func activeBinding(_ d: DisplayInfo) -> Binding<Double> {
        Binding(
            get: { c.settings.displays[d.key]?.activeBrightness ?? c.settings.defaultActiveBrightness },
            set: { v in
                var p = c.settings.displays[d.key] ?? DisplayPrefs()
                p.activeBrightness = v
                c.settings.displays[d.key] = p
                if c.active, !d.isOff { c.displayManager.setBrightness(d, v) }
            })
    }

    var body: some View {
        Form {
            Section("External displays in Active mode") {
                Toggle("Turn off external displays", isOn: $c.settings.turnOffExternal)
                Picker("How", selection: $c.settings.externalOffMethod) {
                    Text("Disconnect from the Mac").tag(OffMethod.disconnect)
                    Text("Monitor standby (DDC)").tag(OffMethod.ddcStandby)
                    Text("Brightness to 0 only").tag(OffMethod.dim)
                }
                .disabled(!c.settings.turnOffExternal)
                Text("If the chosen way does not work on a monitor, the next one is tried.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Brightness in Active mode") {
                ForEach(c.displays) { d in
                    // An external display that gets turned off has no brightness to set.
                    let off = !d.isBuiltin && c.settings.turnOffExternal
                    HStack {
                        Text(d.name).frame(width: 170, alignment: .leading).lineLimit(1)
                            .foregroundStyle(off ? Color.secondary : Color.primary)
                        Slider(value: activeBinding(d), in: 0...1)
                            .disabled(off)
                        Text(off ? "Off" : "\(Int((activeBinding(d).wrappedValue * 100).rounded()))%")
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                            .foregroundStyle(off ? Color.secondary : Color.primary)
                    }
                }
                Text("Brightness for normal use is whatever you set while Inactive; it is put back when Active ends. Changes made in the menu bar panel while Active are kept for next time (Pro).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear { c.refreshDisplays() }
    }
}

struct AppsTab: View {
    @ObservedObject var c: NightWorkerController
    @State private var dropping = false

    private func appURL(_ id: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    private func appName(_ id: String) -> String {
        guard let url = appURL(id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private var running: [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, !c.settings.quitApps.contains(id) else { return nil }
                return (id, app.localizedName ?? id)
            }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private func add(_ id: String) {
        if !c.settings.quitApps.contains(id), id != IPC.bundleID { c.settings.quitApps.append(id) }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier else { return }
                DispatchQueue.main.async { add(id) }
            }
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Quit these apps when Active starts", isOn: $c.settings.quitAppsEnabled)
                .toggleStyle(.switch)

            // The only part of Settings that scrolls: the list can grow.
            List {
                ForEach(c.settings.quitApps, id: \.self) { id in
                    HStack(spacing: 8) {
                        if let url = appURL(id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 22, height: 22)
                        } else {
                            Image(systemName: "app.dashed").frame(width: 22, height: 22)
                        }
                        Text(appName(id)).lineLimit(1)
                        Text(id).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button {
                            c.settings.quitApps.removeAll { $0 == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .overlay {
                if c.settings.quitApps.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down").font(.title)
                        Text("Drag apps here")
                        Text("from Finder or the Applications folder").font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(dropping ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: dropping ? 2 : 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onDrop(of: [.fileURL], isTargeted: $dropping, perform: drop)

            HStack {
                Menu("Add an open app") {
                    ForEach(running, id: \.id) { app in
                        Button(app.name) { add(app.id) }
                    }
                }
                .fixedSize()
                Spacer()
                Text("Drag apps into the list to add them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Apps are asked to quit normally, so one with unsaved work may ask before closing.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
}

struct LicenseTab: View {
    @ObservedObject var c: NightWorkerController
    @State private var key = ""
    @State private var error = false

    var body: some View {
        Form {
            if let l = c.license {
                Section("Night Worker Pro") {
                    LabeledContent("Licensed to", value: l.email)
                    LabeledContent("Edition", value: l.edition)
                    if AppRuntime.shared.plugins.isEmpty {
                        Text("Your key is valid. Pro features come with the Pro build of the app.")
                            .font(.caption).foregroundStyle(.secondary)
                        Link("Download Night Worker Pro", destination: Links.upgrade)
                    }
                    if !AppRuntime.shared.plugins.isEmpty {
                        Text("Pro is on. Its features are marked (Pro): the Automation (Pro) tab here, and at the bottom of the menu bar panel. Also Pro: nightworker on / off / toggle in the terminal, and brightness you change while Active is kept for the next Active.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Remove license") { c.settings.licenseKey = nil }
                }
            } else {
                Section("Night Worker Pro") {
                    Text("Schedules, job-finished detection with auto sleep, reopening closed apps, a screen saver, switching Active from the terminal, and brightness changes in Active kept for next time.")
                    Link("Get Night Worker Pro", destination: Links.upgrade)
                }
                Section("Already bought it?") {
                    TextField("License key", text: $key, prompt: Text("NW1.…"))
                    if error {
                        Text("This key is not valid").foregroundStyle(.red).font(.caption)
                    }
                    Button("Activate") {
                        if License.verify(key) != nil {
                            c.settings.licenseKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                            error = false
                            key = ""
                        } else {
                            error = true
                        }
                    }
                    .disabled(key.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }
}
