import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var director: ShowDirector
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var mic: MicListener
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLight = false
    @State private var showImport = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GlobeView()
                    .frame(height: 190)
                StickBar { showLight = true }
                Picker("Sumber", selection: $director.source) {
                    ForEach(Source.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if director.source == .songs {
                    SongsView(add: { showImport = true })
                } else {
                    MicView()
                }
            }
            .padding(.horizontal)
            .background(Color(red: 0.05, green: 0.03, blue: 0.09).ignoresSafeArea())
            .navigationTitle("BoraBeat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLight = true } label: {
                        Label("Lampu", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
        .sheet(isPresented: $showLight) { LightView() }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { player.add(urls) }
        }
        .alert("Alamak", isPresented: hasMessage) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.message ?? mic.message ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            // Fail yang diletak terus melalui app Files akan muncul.
            if phase == .active { player.reload() }
        }
    }

    private var hasMessage: Binding<Bool> {
        Binding(
            get: { player.message != nil || mic.message != nil },
            set: { shown in
                if !shown {
                    player.message = nil
                    mic.message = nil
                }
            }
        )
    }
}

struct GlobeView: View {
    @EnvironmentObject private var glow: Glow

    var body: some View {
        let c = glow.color.color
        ZStack {
            Circle()
                .fill(c)
                .blur(radius: 45)
                .opacity(0.8)
                .frame(width: 170, height: 170)
            Circle()
                .fill(RadialGradient(colors: [c.opacity(0.95), c.opacity(0.45)],
                                     center: .center, startRadius: 4, endRadius: 75))
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
                .frame(width: 140, height: 140)
        }
        .accessibilityHidden(true)
    }
}

struct StickBar: View {
    @EnvironmentObject private var stick: LightStick
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: stick.state == .ready ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(stick.state == .ready ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            button
        }
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var button: some View {
        switch stick.state {
        case .idle, .failed:
            Button("Connect") { stick.connect() }.buttonStyle(.borderedProminent)
        case .scanning, .connecting:
            Button("Batal") { stick.disconnect() }.buttonStyle(.bordered)
        case .ready:
            Button("Lampu", action: open).buttonStyle(.bordered)
        }
    }

    private var title: String {
        switch stick.state {
        case .idle: return "Lightstick belum connect"
        case .scanning: return "Tengah cari…"
        case .connecting: return "Tengah connect…"
        case .ready: return "ARMY Bomb \(stick.family?.label ?? "")"
        case .failed: return "Tak dapat connect"
        }
    }

    private var detail: String {
        switch stick.state {
        case .idle: return "Tukar lightstick ke mod Bluetooth (kelip biru)"
        case .scanning: return "Dekatkan lightstick, tutup app rasmi"
        case .connecting: return stick.name
        case .ready:
            if let b = stick.battery { return "Bateri \(b)%" }
            return "Dah sedia"
        case .failed(let reason): return reason
        }
    }
}
