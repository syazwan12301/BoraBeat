import SwiftUI

struct LightView: View {
    @EnvironmentObject private var settings: ShowSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Set lampu ikut lagu", isOn: $settings.usesSongLight)
                } footer: {
                    Text("Lagu dalam setlist guna warna dan rentak sendiri. Tutup kalau nak guna Gaya dan Warna di bawah untuk semua lagu.")
                }
                Section("Gaya") {
                    Picker("Gaya", selection: $settings.mode) {
                        ForEach(ShowMode.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(settings.mode.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Section("Warna") {
                    ForEach(Palette.allCases) { palette in
                        Button { settings.palette = palette } label: { PaletteRow(palette: palette) }
                    }
                    if settings.palette == .custom {
                        ColorPicker("Pilih warna", selection: customColor, supportsOpacity: false)
                    }
                }
                Section {
                    GlowPreview()
                    HStack {
                        Slider(value: $settings.brightness, in: ShowSettings.brightnessRange) {
                            Text("Terang")
                        } onEditingChanged: { settings.isAdjustingBrightness = $0 }
                        Text("\(Int((settings.brightness * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 52, alignment: .trailing)
                    }
                } header: {
                    Text("Terang")
                } footer: {
                    Text("Masa slider dipegang, preview dan lampu tunjuk tahap paling terang. Lepas slider, show sambung semula.")
                }
                Section {
                    Slider(value: $settings.offset, in: -400...400, step: 10) { Text("Sync") }
                    HStack {
                        Text("\(Int(settings.offset)) ms").monospacedDigit()
                        Spacer()
                        Button("Reset") { settings.offset = 0 }
                    }
                } header: {
                    Text("Laras sync")
                } footer: {
                    Text("Lampu lambat? Gerakkan ke kanan. Lampu awal? Ke kiri. Untuk mod Lagu dan Setlist.")
                }
            }
            .navigationTitle("Lampu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Siap") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onDisappear { settings.isAdjustingBrightness = false }
        .preferredColorScheme(.dark)
    }

    private var customColor: Binding<Color> {
        Binding(get: { settings.custom.color }, set: { settings.custom = RGB($0) })
    }
}

/// Warna yang tengah dihantar ke lampu. View sendiri supaya 30 fps tak lukis semula borang.
struct GlowPreview: View {
    @EnvironmentObject private var glow: Glow

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(glow.color.color)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.25), lineWidth: 1))
            .frame(height: 48)
            .accessibilityHidden(true)
    }
}

struct PaletteRow: View {
    @EnvironmentObject private var settings: ShowSettings
    let palette: Palette

    var body: some View {
        HStack {
            Text(palette.label).foregroundStyle(Color.primary)
            Spacer()
            HStack(spacing: -4) {
                ForEach(Array(palette.colors(custom: settings.custom).enumerated()), id: \.offset) { item in
                    Circle().fill(item.element.color).frame(width: 20, height: 20)
                }
            }
            Image(systemName: "checkmark").opacity(settings.palette == palette ? 1 : 0)
        }
        .contentShape(Rectangle())
    }
}
