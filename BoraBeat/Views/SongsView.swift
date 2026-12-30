import SwiftUI

struct SongsView: View {
    @EnvironmentObject private var player: MusicPlayer
    let add: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if player.current != nil { TransportView().padding(.horizontal) }
            if player.songs.isEmpty {
                ContentUnavailableView {
                    Label("Belum ada lagu", systemImage: "music.note.list")
                } description: {
                    Text("Masukkan fail lagu sendiri (mp3, m4a, wav, flac). Guna Spotify atau Apple Music? Guna tab Mic.")
                } actions: {
                    Button("Tambah lagu", action: add).glassButton(prominent: true)
                }
            } else {
                List {
                    ForEach(player.songs) { song in
                        Button { player.play(song) } label: { SongRow(song: song, isCurrent: song.id == player.current?.id) }
                            .listRowBackground(Color.white.opacity(0.05))
                    }
                    .onDelete { rows in
                        let doomed = rows.map { player.songs[$0] }
                        doomed.forEach { player.remove($0) }
                    }
                    Button(action: add) { Label("Tambah lagu", systemImage: "plus") }
                        .listRowBackground(Color.white.opacity(0.05))
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
    }
}

struct SongRow: View {
    let song: Song
    let isCurrent: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)).lineLimit(1)
                if !song.artist.isEmpty {
                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if isCurrent { Image(systemName: "waveform").foregroundStyle(.tint) }
        }
        .contentShape(Rectangle())
    }
}

struct TransportView: View {
    @EnvironmentObject private var player: MusicPlayer
    @State private var dragging: Double?

    var body: some View {
        VStack(spacing: 6) {
            Text(player.current?.title ?? "").font(.headline).lineLimit(1)
            Text(status).font(.caption).foregroundStyle(.secondary)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let total = max(player.duration, 1)
                let now = min(dragging ?? player.time, total)
                VStack(spacing: 0) {
                    Slider(value: Binding(get: { now }, set: { dragging = $0 }), in: 0...total) { editing in
                        if !editing, let target = dragging {
                            player.seek(to: target)
                            dragging = nil
                        }
                    }
                    .accessibilityLabel("Kedudukan lagu")
                    HStack {
                        Text(clock(now))
                        Spacer()
                        Text(clock(total))
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 40) {
                Button { player.skip(-1) } label: { Image(systemName: "backward.fill").font(.title2) }
                    .accessibilityLabel("Lagu sebelum")
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 52))
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Main")
                Button { player.skip(1) } label: { Image(systemName: "forward.fill").font(.title2) }
                    .accessibilityLabel("Lagu seterusnya")
            }
        }
        .padding(14)
        .glassCard()
    }

    private var status: String {
        if player.isAnalysing { return "Tengah cari beat…" }
        if let bpm = player.timeline?.bpm { return "Sync \(bpm) BPM" }
        return "Beat tak dikesan"
    }

    private func clock(_ s: Double) -> String {
        let t = Int(s)
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct MicView: View {
    @EnvironmentObject private var mic: MicListener

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            GlowOrb(size: 190)
            Text(mic.isOn ? "Tengah dengar" : "Main lagu dari mana-mana app")
                .font(.headline)
            Text(mic.isOn
                 ? "Pergi Spotify, Apple Music atau YouTube dan main lagu BTS. Lampu terus ikut walaupun app ni di belakang."
                 : "Mic akan dengar lagu dari speaker dan lampu ikut beat. Bunyi tak disimpan. Tak jalan dengan earphone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { mic.isOn ? mic.stop() : mic.start() } label: {
                Label(mic.isOn ? "Berhenti" : "Mula dengar", systemImage: mic.isOn ? "stop.fill" : "mic.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .glassButton(prominent: true)
            Spacer()
        }
        .padding(.horizontal)
    }
}
