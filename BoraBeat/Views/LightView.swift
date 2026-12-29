import SwiftUI

struct LightView: View {
    @EnvironmentObject private var settings: ShowSettings
    @EnvironmentObject private var stick: LightStick
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
                Section("Terang") {
                    Slider(value: $settings.brightness, in: 0.1...1) { Text("Terang") }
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
                    Text("Lampu lambat? Gerakkan ke kanan. Lampu awal? Ke kiri. Untuk mod Lagu sahaja.")
                }
                if stick.state == .ready {
                    Section {
                        if stick.canStopBlinking {
                            Button("Masih kelip biru?") { stick.stopBlinking() }
                        }
                        Button("Putuskan lightstick", role: .destructive) { stick.disconnect() }
                    } footer: {
                        if stick.canStopBlinking {
                            Text("Tekan sekali je. Lightstick akan putus 1-2 saat, lepas tu app connect balik sendiri.")
                        }
                    }
                }
            }
            .navigationTitle("Lampu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Siap") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private var customColor: Binding<Color> {
        Binding(get: { settings.custom.color }, set: { settings.custom = RGB($0) })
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
