import SwiftUI

/// Liquid Glass pada iOS 26 dan 27; kad lut sinar biasa pada iOS 17 dan 18.
extension View {
    @ViewBuilder func glassCard(cornerRadius: CGFloat = 26, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: cornerRadius))
        }
    }

    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// Status lightstick melekat atas tab bar (iOS 26 ke atas).
    @ViewBuilder func tabAccessory<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26, *) {
            let content = bar()
            tabBarMinimizeBehavior(.onScrollDown)
                .tabViewBottomAccessory { content }
        } else {
            self
        }
    }

    /// Ganti untuk iOS lama: bar yang sama di bawah setiap tab.
    @ViewBuilder func legacyAccessory<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            let content = bar()
            safeAreaInset(edge: .bottom) {
                content
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                    .padding(.bottom, 6)
            }
        }
    }
}

/// Latar gelap dengan cahaya ikut warna lampu. Diasingkan supaya 30 fps tak lukis semula skrin.
struct StageBackground: View {
    @EnvironmentObject private var glow: Glow

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.03, blue: 0.09)
            LinearGradient(colors: [glow.color.color.opacity(0.45), glow.color.color.opacity(0.08)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Bola ARMY Bomb yang menyala dengan warna semasa.
struct GlowOrb: View {
    @EnvironmentObject private var glow: Glow
    let size: CGFloat

    var body: some View {
        let c = glow.color.color
        ZStack {
            Circle().fill(c).blur(radius: size * 0.25).opacity(0.8)
            Circle()
                .fill(RadialGradient(colors: [c.opacity(0.95), c.opacity(0.45)],
                                     center: .center, startRadius: 1, endRadius: size * 0.45))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                .padding(size * 0.1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
