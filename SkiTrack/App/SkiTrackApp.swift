import SwiftData
import SwiftUI

@main
struct SkiTrackApp: App {
    private let container: ModelContainer
    @State private var recorder: SessionRecorder

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(for: SkiSession.self)
        } catch {
            fatalError("Impossible d'ouvrir la base de données : \(error)")
        }
        self.container = container
        _recorder = State(initialValue: SessionRecorder(context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(recorder)
                .preferredColorScheme(.dark)
                .tint(Theme.ice)
        }
        .modelContainer(container)
    }
}
