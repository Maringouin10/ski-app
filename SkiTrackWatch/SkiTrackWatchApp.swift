import SwiftUI

@main
struct SkiTrackWatchApp: App {
    @State private var recorder = WatchRecorder()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(recorder)
        }
    }
}
