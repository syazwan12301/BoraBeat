import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Lirik besar yang bergerak ikut lagu. Tekan satu baris untuk lompat ke situ.
struct LyricsView: View {
    let source: Source

    @EnvironmentObject private var player: MusicPlayer
    @EnvironmentObject private var beats: BeatShow
    @Environment(\.dismiss) private var dismiss
    @StateObject private var lyrics = LyricsStore()
    @State private var current: Int?
    @State private var followAfter = Date.distantPast
    @State private var showImport = false
    @State private var clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom) { controls }
                .background { LyricsBackground() }
                .navigationTitle(query?.titles.first ?? "Lirik")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { menu }
                    ToolbarItem(placement: .confirmationAction) { Button("Siap") { dismiss() } }
                }
        }
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $showImport,
                      allowedContentTypes: [UTType(filenameExtension: "lrc") ?? .data, .plainText]) { result in
            if case .success(let url) = result { lyrics.importFile(url) }
        }
        .onAppear {
            lyrics.load(query)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = beats.isPlaying }
        .onChange(of: query?.key) { _, _ in
            current = nil
            followAfter = .distantPast
            lyrics.load(query)
        }
        .onReceive(clock) { _ in
            let line = lineNow()
            if line != current { current = line }
        }
    }

    // MARK: Lirik

    @ViewBuilder private var content: some View {
        switch lyrics.state {
        case .empty:
            ContentUnavailableView("Pilih lagu dulu", systemImage: "quote.bubble")
        case .loading:
            ProgressView("Tengah cari lirik…")
        case .failed(let reason):
            ContentUnavailableView {
                Label("Takde lirik", systemImage: "quote.bubble")
            } description: {
                Text(reason)
            } actions: {
                Button("Cuba lagi") { lyrics.search() }.buttonStyle(.borderedProminent)
                Button("Import fail .lrc") { showImport = true }
            }
        case .ready(let lines):
            list(lines)
        }
    }

    private func list(_ lines: [LyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(lines) { line in
                        Button { jump(to: line) } label: {
                            Text(line.text)
                                .font(.title.bold())
                                .multilineTextAlignment(.leading)
                                .foregroundStyle(Color.white.opacity(line.id == current ? 1 : 0.35))
                                .scaleEffect(line.id == current ? 1 : 0.95, anchor: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(line.id == current ? .isSelected : [])
                        .id(line.id)
                    }
                    Text("Lirik dari komuniti lrclib.net atau fail sendiri")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
                .animation(.easeOut(duration: 0.25), value: current)
            }
            .scrollIndicators(.hidden)
            // Pengguna skrol sendiri: jangan tarik balik selama 3 saat.
            .simultaneousGesture(DragGesture().onChanged { _ in followAfter = Date().addingTimeInterval(3) })
            .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
            .onChange(of: current) { _, line in
                guard let line = line, Date() >= followAfter else { return }
                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(line, anchor: .center) }
            }
        }
    }

    private func jump(to line: LyricLine) {
        followAfter = .distantPast
        if source == .setlist {
            beats.seek(to: line.time)
        } else {
            player.seek(to: line.time)
            if !player.isPlaying { player.toggle() }
        }
        current = line.id
    }

    private func lineNow() -> Int? {
        let time: Double?
        if source == .setlist {
            time = beats.elapsed
        } else {
            time = player.current == nil ? nil : player.audibleTime
        }
        guard let t = time else { return current }
        // Awal sikit supaya mata sempat baca.
        return lyrics.lines.last { $0.time <= t + 0.15 }?.id
    }

    // MARK: Butang

    private var menu: some View {
        Menu {
            if !lyrics.versions.isEmpty {
                Section("Versi lirik") {
                    ForEach(lyrics.versions.prefix(12)) { hit in
                        Button(hit.label) { lyrics.choose(hit) }
                    }
                }
            }
            Button(lyrics.versions.isEmpty ? "Cari versi lain" : "Cari semula") {
                lyrics.search(keepingCurrent: !lyrics.lines.isEmpty)
            }
            Button("Import fail .lrc") { showImport = true }
        } label: {
            Label("Pilihan lirik", systemImage: "ellipsis.circle")
        }
        .disabled(query == nil)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if source == .setlist {
                Text("Lari dari konsert? Tekan baris yang tengah dinyanyikan.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 44) {
                Button { skip(-1) } label: { Image(systemName: "backward.fill").font(.title2) }
                    .accessibilityLabel("Lagu sebelum")
                Button { source == .setlist ? beats.toggle() : player.toggle() } label: {
                    Image(systemName: playIcon).font(.system(size: 48))
                }
                .accessibilityLabel(isPlaying ? "Berhenti" : "Main")
                Button { skip(1) } label: { Image(systemName: "forward.fill").font(.title2) }
                    .accessibilityLabel("Lagu seterusnya")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var isPlaying: Bool { source == .setlist ? beats.isPlaying : player.isPlaying }

    private var playIcon: String {
        if !isPlaying { return "play.circle.fill" }
        return source == .setlist ? "stop.circle.fill" : "pause.circle.fill"
    }

    private func skip(_ step: Int) {
        if source == .setlist { beats.skip(step) } else { player.skip(step) }
    }

    private var query: LyricsQuery? {
        if source == .setlist {
            guard let song = beats.song else { return nil }
            return LyricsQuery(key: "setlist-" + song.title + (song.lyricsRevision.map { "-v\($0)" } ?? ""),
                               titles: [song.title] + (song.aliases ?? []),
                               artist: "BTS", duration: song.duration)
        }
        guard let song = player.current else { return nil }
        // "BTS - Dynamite (Official MV)" -> "Dynamite" sebagai cubaan kedua.
        var short = song.title.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
        if let dash = short.range(of: " - ") { short = String(short[dash.upperBound...]) }
        let titles = short.isEmpty || short == song.title ? [song.title] : [song.title, short]
        return LyricsQuery(key: "file-" + song.id, titles: titles,
                           artist: song.artist.isEmpty ? "BTS" : song.artist, duration: player.duration)
    }
}

/// Latar ikut warna lampu, diasingkan supaya 30 fps tak lukis semula lirik.
struct LyricsBackground: View {
    @EnvironmentObject private var glow: Glow

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.03, blue: 0.09)
            glow.color.color.opacity(0.25)
        }
        .ignoresSafeArea()
    }
}
