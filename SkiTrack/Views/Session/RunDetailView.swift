import SkiCore
import SwiftUI

struct RunDetailView: View {
    let analysis: TrackAnalysis
    let run: RunSummary
    var match: PisteMatch?

    var body: some View {
        let samples = analysis.chartSamples(from: run.startIndex, to: run.endIndex, maxCount: 200)
        ScrollView {
            VStack(spacing: 16) {
                TrackMapView(analysis: analysis, focusedRun: run)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(match?.title ?? "Descente \(run.number)")
                        .font(.largeTitle.weight(.bold))
                    Text("Descente \(run.number) · \(run.startDate.formatted(date: .omitted, time: .shortened)) – \(run.endDate.formatted(date: .omitted, time: .shortened))")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let match, match.segments.count > 1 {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionHeader(title: "Pistes empruntées")
                            .padding(.bottom, 8)
                        ForEach(Array(match.segments.enumerated()), id: \.element.id) { index, segment in
                            if index > 0 { Divider().overlay(Theme.cardBorder) }
                            HStack(spacing: 10) {
                                Text("\(index + 1)")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 22, height: 22)
                                    .background(Theme.cardRaised, in: Circle())
                                LevelBadge(level: segment.level, size: 9)
                                Text(segment.name)
                                    .font(.headline)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(Format.meters(segment.distance)) m · \(Format.meters(segment.verticalDrop)) m D-")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .padding(.vertical, 9)
                        }
                    }
                    .card()
                }

                LazyVGrid(columns: statColumns, spacing: 12) {
                    StatTile(title: "Vitesse max", value: Format.speed(run.maxSpeed, decimals: 1), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
                    StatTile(title: "Vitesse moy.", value: Format.speed(run.averageSpeed), unit: "km/h", symbol: "speedometer", color: Theme.speed)
                    StatTile(title: "Dénivelé", value: Format.meters(run.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
                    StatTile(title: "Distance", value: Format.kilometers(run.distance), unit: "km", symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Theme.distance)
                    StatTile(title: "Durée", value: Format.duration(run.duration), symbol: "stopwatch", color: Theme.ice)
                    StatTile(title: "Départ → arrivée", value: "\(Format.meters(run.topAltitude)) → \(Format.meters(run.bottomAltitude))", unit: "m", symbol: "mountain.2", color: Theme.altitude)
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Vitesse", trailing: "km/h")
                    SpeedChart(samples: samples).frame(height: 170)
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Profil", trailing: "m")
                    AltitudeChart(samples: samples).frame(height: 140)
                }
                .card()
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
