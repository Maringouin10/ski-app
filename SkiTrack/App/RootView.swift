import SwiftUI

struct RootView: View {
    @Environment(SessionRecorder.self) private var recorder
    @State private var tab = Tab.record

    enum Tab: Hashable {
        case record
        case map
        case history
    }

    var body: some View {
        TabView(selection: $tab) {
            RecordView()
                .tabItem { Label("Suivi", systemImage: "figure.skiing.downhill") }
                .tag(Tab.record)

            ResortMapView()
                .tabItem { Label("Carte", systemImage: "map.fill") }
                .tag(Tab.map)

            HistoryView()
                .tabItem { Label("Historique", systemImage: "calendar") }
                .tag(Tab.history)
        }
        .toolbarBackground(Theme.background, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}
