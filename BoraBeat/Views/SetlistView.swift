import SwiftUI

struct SetlistView: View {
    @EnvironmentObject private var beats: BeatShow
    @EnvironmentObject private var player: MusicPlayer

    var body: some View {
        VStack(spacing: 10) {
            BeatTransport().padding(.horizontal)
            ScrollViewReader { proxy in
                List {
                    section("Main set", encore: false)
                    section("Encore", encore: true)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .onChange(of: beats.position) { _, _ in
                    withAnimation { proxy.scrollTo(beats.slot?.id, anchor: .center) }
                }
            }
        }
        .onAppear { beats.refreshMatch() }
        .onChange(of: player.songs) { _, _ in beats.refreshMatch() }
    }

    private func section(_ title: String, encore: Bool) -> some View {
        Section(title) {
            ForEach(beats.setlist.slots.filter { $0.encore == encore }) { slot in
                SlotRow(slot: slot).id(slot.id)
                    .listRowBackground(Color.white.opacity(0.05))
            }
        }
    }
}

struct SlotRow: View {
    @EnvironmentObject private var beats: BeatShow
    let slot: SetlistSlot

    var body: some View {
        let isCurrent = beats.slot?.number == slot.number
        HStack {
            Button {
                if let i = beats.setlist.slots.firstIndex(where: { $0.number == slot.number }) { beats.select(i) }
            } label: {
                HStack {
                    Text("\(slot.number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(beats.song(in: slot).title)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        if slot.isSurprise {
                            Text("Lagu kejutan").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    LightDots(light: beats.song(in: slot).light)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if slot.isSurprise {
                Menu("Tukar") {
                    ForEach(Array(slot.songs.enumerated()), id: \.offset) { item in
                        Button(item.element.title) { beats.choose(item.offset, in: slot) }
                    }
                }
                .font(.caption)
            }
            Text("\(Int(beats.song(in: slot).bpm)) BPM")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct LightDots: View {
    let light: SongLight?

    var body: some View {
        HStack(spacing: -4) {
            ForEach(Array((light?.rgb ?? []).enumerated()), id: \.offset) { item in
                Circle().fill(item.element.color).frame(width: 14, height: 14)
            }
        }
        .accessibilityHidden(true)
    }
}

struct BeatTransport: View {
    @EnvironmentObject private var beats: BeatShow
    @EnvironmentObject private var settings: ShowSettings

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                GlowOrb(size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(beats.song?.title ?? "Setlist tak dapat dibaca").font(.title3.bold()).lineLimit(1)
                    Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if settings.usesSongLight, let light = beats.song?.light {
                        HStack(spacing: 6) {
                            LightDots(light: light)
                            Text("\(light.style.label) · \(light.sourceLabel)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { beats.skip(-1) } label: {
                    Image(systemName: "backward.fill").padding(.vertical, 6)
                }
                .glassButton()
                .disabled(beats.position == 0)
                .accessibilityLabel("Lagu sebelum")
                Button { beats.toggle() } label: {
                    Label(beats.isPlaying ? "Stop beat" : "Play beat",
                          systemImage: beats.isPlaying ? "stop.fill" : "play.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .glassButton(prominent: true)
                .disabled(beats.song == nil)
                Button { beats.skip(1) } label: {
                    Label("Next", systemImage: "forward.fill").padding(.vertical, 6)
                }
                .glassButton()
                .disabled(beats.position >= beats.setlist.slots.count - 1)
            }
            TapPad { beats.tap() }
            if beats.timeline != nil {
                Toggle("Guna waveform dari fail lagu", isOn: $beats.useWaveform).font(.caption)
            }
            if beats.isCustomBPM && !beats.usesWaveform {
                Button("Reset ke BPM asal") { beats.resetBPM() }.font(.caption)
            }
        }
    }

    private var status: String {
        if beats.usesWaveform { return "Waveform sebenar dari fail lagu" }
        let value = beats.bpm.formatted(.number.precision(.fractionLength(0...1)))
        return beats.isCustomBPM ? "\(value) BPM (dari ketukan)" : "\(value) BPM"
    }
}

/// Kira masa jari sentuh skrin, bukan masa jari diangkat macam Button biasa.
struct TapPad: View {
    let action: () -> Void
    @GestureState private var pressed = false

    var body: some View {
        Label("Ketuk ikut beat", systemImage: "hand.tap.fill")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Color.white.opacity(pressed ? 0.25 : 0), in: RoundedRectangle(cornerRadius: 20))
            .glassCard(cornerRadius: 20, interactive: true)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pressed) { _, state, _ in state = true }
            )
            .onChange(of: pressed) { _, down in if down { action() } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}
