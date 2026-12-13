import AppKit
import NightWorkerCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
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
        .frame(width: 520, height: 420)
    }
}

private struct GeneralTab: View {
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

private struct DisplaysTab: View {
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
                    HStack {
                        Text(d.name).frame(width: 170, alignment: .leading).lineLimit(1)
                        Slider(value: activeBinding(d), in: 0...1)
                        Text("\(Int((activeBinding(d).wrappedValue * 100).rounded()))%")
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                Text("Brightness for normal use is whatever you set while Inactive; it is put back when Active ends.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { c.refreshDisplays() }
    }
}

private struct AppsTab: View {
    @ObservedObject var c: NightWorkerController

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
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

    var body: some View {
        Form {
            Section("Quit these apps when Active starts") {
                Toggle("Quit apps", isOn: $c.settings.quitAppsEnabled)
                if c.settings.quitApps.isEmpty {
                    Text("No app yet").foregroundStyle(.secondary)
                }
                ForEach(c.settings.quitApps, id: \.self) { id in
                    HStack {
                        Text(appName(id))
                        Text(id).font(.caption).foregroundStyle(.secondary)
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
                Menu("Add an open app") {
                    ForEach(running, id: \.id) { app in
                        Button(app.name) { c.settings.quitApps.append(app.id) }
                    }
                }
                Text("Apps are asked to quit normally, so one with unsaved work may ask before closing.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct LicenseTab: View {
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
                    Button("Remove license") { c.settings.licenseKey = nil }
                }
            } else {
                Section("Night Worker Pro") {
                    Text("Schedules, job-finished detection with auto sleep, and more.")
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
    }
}
