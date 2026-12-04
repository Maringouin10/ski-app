import MapKit
import SkiCore
import SwiftUI

/// Carte satellite en relief : descentes en couleur, remontées en pointillés.
struct TrackMapView: View {
    let analysis: TrackAnalysis
    /// Descente mise en avant (les autres sont estompées).
    var focusedRun: RunSummary?
    var interactive = true

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, interactionModes: interactive ? .all : []) {
            ForEach(Array(analysis.lifts.enumerated()), id: \.offset) { _, lift in
                MapPolyline(coordinates: analysis.coordinates(from: lift.startIndex, to: lift.endIndex, maxCount: 60))
                    .stroke(Theme.lift, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5]))
            }

            ForEach(analysis.runs) { run in
                let isFocused = focusedRun?.number == run.number
                let dimmed = focusedRun != nil && !isFocused
                MapPolyline(coordinates: analysis.coordinates(from: run.startIndex, to: run.endIndex, maxCount: 250))
                    .stroke(
                        dimmed ? Theme.ice.opacity(0.3) : (isFocused ? Theme.speed : Theme.ice),
                        style: StrokeStyle(lineWidth: isFocused ? 5 : 3.5, lineCap: .round, lineJoin: .round)
                    )
            }

            if let run = focusedRun {
                Annotation("Départ", coordinate: analysis.points[run.startIndex].coordinate) {
                    marker(color: Theme.distance, symbol: "flag.fill")
                }
                Annotation("Arrivée", coordinate: analysis.points[run.endIndex].coordinate) {
                    marker(color: Theme.danger, symbol: "flag.checkered")
                }
            }
        }
        .mapStyle(.hybrid(elevation: .realistic))
        .onAppear(perform: frame)
        .onChange(of: focusedRun?.number) { frame() }
    }

    private func marker(color: Color, symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(6)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
    }

    /// Cadre la carte sur la descente choisie, ou sur toute la journée.
    private func frame() {
        let coordinates: [CLLocationCoordinate2D]
        if let run = focusedRun {
            coordinates = analysis.coordinates(from: run.startIndex, to: run.endIndex, maxCount: 200)
        } else {
            coordinates = analysis.coordinates(maxCount: 500)
        }
        guard let rect = Self.boundingRect(coordinates) else { return }
        position = .rect(rect)
    }

    static func boundingRect(_ coordinates: [CLLocationCoordinate2D]) -> MKMapRect? {
        guard !coordinates.isEmpty else { return nil }
        var rect = MKMapRect.null
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        let padding = max(rect.width, rect.height, 800) * 0.25
        return rect.insetBy(dx: -padding, dy: -padding)
    }
}
