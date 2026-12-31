import SwiftUI

@main
struct LuminaMIDIApp: App {
    @StateObject private var engine = IOSAudioEngine()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .preferredColorScheme(engine.themeMode == .dark ? .dark : .light)
        }
    }
}
