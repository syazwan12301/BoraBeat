import SwiftUI
import UniformTypeIdentifiers

enum AppTab: String {
    case setlist, songs, mic, light
}

struct MainView: View {
    @ObservedObject var director: ShowDirector
    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var mic: MicListener
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("tab") private var tab = AppTab.setlist
    @State private var showSticks = false
    @State private var showImport = false
    @State private var lyricsSource: Source?

    var body: some View {
        TabView(selection: $tab) {
            page("Setlist", lyrics: .setlist) { SetlistView() }
                .tabItem { Label("Setlist", systemImage: "list.star") }
                .tag(AppTab.setlist)
            page("Lagu", lyrics: .songs) { SongsView(add: { showImport = true }) }
                .tabItem { Label("Lagu", systemImage: "music.note") }
                .tag(AppTab.songs)
            page("Mic", lyrics: nil) { MicView() }
                .tabItem { Label("Mic", systemImage: "mic.fill") }
                .tag(AppTab.mic)
            page("Lampu", lyrics: nil) { LightView() }
                .tabItem { Label("Lampu", systemImage: "lightbulb.max.fill") }
                .tag(AppTab.light)
        }
        .tabAccessory { StickBar { showSticks = true } }
        .sheet(isPresented: $showSticks) { SticksView() }
        .sheet(item: $lyricsSource) { LyricsView(source: $0) }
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
        .onChange(of: tab) { _, tab in director.browse(tab) }
        .onAppear {
            director.browse(tab)
            #if DEBUG
            // Untuk screenshot CI: `simctl launch … -autoplay YES -openSticks YES`.
            if UserDefaults.standard.bool(forKey: "autoplay") { director.beats.toggle() }
            if UserDefaults.standard.bool(forKey: "openSticks") { showSticks = true }
            #endif
        }
    }

    private func page<Content: View>(_ title: String, lyrics: Source?,
                                     @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .legacyAccessory { StickBar { showSticks = true } }
                .background { StageBackground() }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let lyrics = lyrics {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { lyricsSource = lyrics } label: {
                                Label("Lirik", systemImage: "quote.bubble")
                            }
                        }
                    }
                }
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

/// Status lightstick: sentiasa nampak, dari mana-mana tab.
struct StickBar: View {
    @EnvironmentObject private var hub: StickHub
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            GlowOrb(size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(hub.sticks.isEmpty ? "Connect" : "Urus", action: open)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .padding(.leading, 14)
        .padding(.trailing, 22)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    private var title: String {
        if hub.sticks.isEmpty { return "Lightstick belum connect" }
        if hub.readyCount == hub.sticks.count { return "\(hub.readyCount) ARMY Bomb connect" }
        return "\(hub.readyCount) daripada \(hub.sticks.count) ARMY Bomb connect"
    }

    private var detail: String {
        if hub.sticks.isEmpty { return "Tukar ke mod Bluetooth (kelip biru)" }
        if let low = hub.sticks.compactMap(\.battery).min() { return "Bateri paling rendah \(low)%" }
        return hub.readyCount > 0 ? "Dah sedia" : "Tekan Urus untuk tengok status"
    }
}
