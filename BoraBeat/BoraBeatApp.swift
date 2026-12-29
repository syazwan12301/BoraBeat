import SwiftUI

@main
struct BoraBeatApp: App {
    @StateObject private var director = ShowDirector()

    var body: some Scene {
        WindowGroup {
            MainView(director: director)
                .environmentObject(director.hub)
                .environmentObject(director.player)
                .environmentObject(director.mic)
                .environmentObject(director.beats)
                .environmentObject(director.settings)
                .environmentObject(director.glow)
                .preferredColorScheme(.dark)
                .tint(Color(red: 0.75, green: 0.5, blue: 1))
                .onOpenURL { director.player.add([$0]) }
        }
    }
}
