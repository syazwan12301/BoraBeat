import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var director: ShowDirector
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var mic: MicListener
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLight = false
    @State private var showSticks = false
    @State private var showLyrics = false
    @State private var showImport = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                GlobeView()
                    .scaleEffect(director.source == .setlist ? 0.6 : 1)
                    .frame(height: director.source == .setlist ? 110 : 190)
                StickBar { showSticks = true }
                Picker("Sumber", selection: $director.source) {
                    ForEach(Source.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if director.source == .songs {
                    SongsView(add: { showImport = true })
                } else if director.source == .setlist {
                    SetlistView()
                } else {
                    MicView()
                }
            }
            .padding(.horizontal)
            .background(Color(red: 0.05, green: 0.03, blue: 0.09).ignoresSafeArea())
            .navigationTitle("BoraBeat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if director.source != .mic {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { showLyrics = true } label: {
                            Label("Lirik", systemImage: "quote.bubble")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLight = true } label: {
                        Label("Lampu", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
        .sheet(isPresented: $showLight) { LightView() }
        .sheet(isPresented: $showSticks) { SticksView() }
        .sheet(isPresented: $showLyrics) { LyricsView(source: director.source) }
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
    @EnvironmentObject private var hub: StickHub
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: hub.readyCount > 0 ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                .foregroundStyle(hub.readyCount > 0 ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if hub.sticks.isEmpty {
                Button("Connect", action: open).buttonStyle(.borderedProminent)
            } else {
                Button("Urus", action: open).buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    private var title: String {
        if hub.sticks.isEmpty { return "Lightstick belum connect" }
        if hub.readyCount == hub.sticks.count { return "\(hub.readyCount) ARMY Bomb connect" }
        return "\(hub.readyCount) daripada \(hub.sticks.count) ARMY Bomb connect"
    }

    private var detail: String {
        if hub.sticks.isEmpty { return "Tukar lightstick ke mod Bluetooth (kelip biru)" }
        if let low = hub.sticks.compactMap(\.battery).min() { return "Bateri paling rendah \(low)%" }
        return hub.readyCount > 0 ? "Dah sedia" : "Tekan Urus untuk tengok status"
    }
}
