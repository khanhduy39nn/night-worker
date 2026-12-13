import AppKit
import NightWorkerCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var c: NightWorkerController

    private var subtitle: String {
        guard c.active else { return "Inactive" }
        var s = "Active"
        if let since = c.since {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            s += " since \(f.string(from: since))"
        }
        if c.source == .auto { s += " · auto" }
        if c.source == .schedule { s += " · schedule" }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: MenuIcon.image(active: c.active, frame: 0))
                    .renderingMode(.template)
                    .foregroundStyle(c.active ? Color.accentColor : Color.secondary)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Night Worker").font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Active mode", isOn: Binding(
                    get: { c.active },
                    set: { $0 ? c.activate(source: .manual) : c.deactivate() }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Divider()

            if c.displays.isEmpty {
                Text("No display found").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(c.displays) { d in
                DisplayRow(c: c, d: d)
            }

            ForEach(Array(AppRuntime.shared.plugins.enumerated()), id: \.offset) { _, p in
                if let section = p.panelSection() {
                    Divider()
                    section
                }
            }

            Divider()

            HStack {
                Button {
                    c.sleepNow()
                } label: {
                    Label("Sleep now", systemImage: "powersleep")
                }
                .help("Leave Active mode, then put the Mac to sleep")
                Spacer()
                if !c.isPro {
                    Link("Get Pro", destination: Links.upgrade).font(.caption)
                }
                Button {
                    AppRuntime.shared.showSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Quit Night Worker")
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { c.refreshDisplays() }
    }
}

struct DisplayRow: View {
    @ObservedObject var c: NightWorkerController
    let d: DisplayInfo

    private var valueText: String {
        if d.isOff { return "Off" }
        guard let b = d.brightness else { return "Not adjustable" }
        return "\(Int((b * 100).rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: d.isBuiltin ? "laptopcomputer" : "display")
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                Text(d.name).lineLimit(1)
                Spacer()
                Text(valueText).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                if !d.isBuiltin {
                    Button {
                        c.setDisplay(d, on: d.isOff)
                    } label: {
                        Image(systemName: d.isOff ? "power.circle" : "power.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(d.isOff ? "Turn this display on" : "Turn this display off")
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "sun.min").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(
                    get: { d.brightness ?? 0 },
                    set: { c.setBrightness(d, $0) }
                ), in: 0...1)
                .disabled(d.isOff || d.brightness == nil)
                Image(systemName: "sun.max").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
