import SwiftUI

/// Senarai lightstick: yang dah connect dan yang dijumpai masa scan.
struct SticksView: View {
    @EnvironmentObject private var hub: StickHub
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let problem = hub.problem {
                    Section { Text(problem).foregroundStyle(.orange) }
                }
                if !hub.sticks.isEmpty {
                    Section {
                        ForEach(hub.sticks) { StickRow(stick: $0) }
                        Button("Putuskan semua", role: .destructive) { hub.disconnectAll() }
                    } header: {
                        Text("Lightstick saya")
                    } footer: {
                        Text("Semua lampu ikut warna dan beat yang sama.")
                    }
                }
                Section {
                    ForEach(hub.found) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                Text(signal(item.rssi)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Connect") { hub.connect(item) }.buttonStyle(.bordered)
                        }
                    }
                    if hub.found.count > 1 {
                        Button("Connect semua (\(hub.found.count))") { hub.connectAll() }
                    }
                    if hub.isScanning {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Tengah cari…").foregroundStyle(.secondary)
                        }
                    } else {
                        Button("Cari lagi") { hub.scan() }
                    }
                } header: {
                    Text("Dijumpai")
                } footer: {
                    Text("Tukar setiap lightstick ke mod Bluetooth (kelip biru) dan tutup app rasmi. Connect lampu sendiri sahaja kalau ada ARMY lain berdekatan.")
                }
            }
            .navigationTitle("Lightstick")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Siap") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { hub.scan() }
        .onDisappear { hub.stopScan() }
    }

    private func signal(_ rssi: Int?) -> String {
        guard let rssi = rssi else { return "Berdekatan" }
        if rssi > -60 { return "Dekat" }
        return rssi > -80 ? "Sederhana jauh" : "Jauh"
    }
}

struct StickRow: View {
    @EnvironmentObject private var hub: StickHub
    @ObservedObject var stick: LightStick

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Lampu \(stick.number)").font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch stick.state {
            case .connecting:
                ProgressView()
            case .ready:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed:
                Button("Cuba lagi") { hub.retry(stick) }.buttonStyle(.bordered)
            }
            Menu {
                if stick.state == .ready {
                    Button("Kelipkan lampu ni") { stick.identify() }
                    if stick.canStopBlinking {
                        Button("Masih kelip biru?") { stick.stopBlinking() }
                    }
                }
                Button("Putuskan", role: .destructive) { hub.disconnect(stick) }
            } label: {
                Image(systemName: "ellipsis.circle").imageScale(.large)
                    .accessibilityLabel("Pilihan Lampu \(stick.number)")
            }
        }
    }

    private var detail: String {
        switch stick.state {
        case .connecting: return "\(stick.name) · tengah connect…"
        case .ready:
            let version = stick.family?.label ?? stick.name
            if let b = stick.battery { return "\(version) · bateri \(b)%" }
            return version
        case .failed(let reason): return reason
        }
    }
}
