import SwiftData
import SwiftUI

@main
struct SkiTrackApp: App {
    private let container: ModelContainer
    @State private var recorder: SessionRecorder

    init() {
        // Si la base est illisible, on démarre quand même (en mémoire) plutôt que de planter
        // à chaque lancement.
        let container: ModelContainer
        do {
            container = try ModelContainer(for: SkiSession.self)
        } catch {
            let memory = ModelConfiguration(isStoredInMemoryOnly: true)
            guard let fallback = try? ModelContainer(for: SkiSession.self, configurations: memory) else {
                fatalError("Impossible d'ouvrir la base de données : \(error)")
            }
            container = fallback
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
