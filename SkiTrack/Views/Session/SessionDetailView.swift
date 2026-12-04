import SkiCore
import SwiftData
import SwiftUI

struct SessionDetailView: View {
    let session: SkiSession

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var analysis: TrackAnalysis?
    /// Piste(s) reconnue(s) pour chaque descente, par numéro de descente.
    @State private var matches: [Int: PisteMatch] = [:]
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if let analysis, !analysis.points.isEmpty {
                    TrackMapView(analysis: analysis)
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                stats
                if session.averageHeartRate != nil || session.activeEnergy != nil {
                    heartCard
                }
                if let analysis, !analysis.points.isEmpty {
                    charts(analysis)
                    if !matches.isEmpty {
                        PisteHighlights(statistics: PisteStatistics(matches: Array(matches.values)))
                    }
                    runsList(analysis)
                } else if analysis == nil {
                    ProgressView().padding()
                } else {
                    noTrack
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Supprimer la séance", systemImage: "trash", role: .destructive) {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Supprimer cette séance ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                // On quitte l'écran avant de supprimer pour ne pas afficher un objet effacé.
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    SessionStore.delete(session, in: context)
                }
            }
        } message: {
            Text("Elle sera supprimée de SkiTrack, pas d'Apple Santé.")
        }
        .task(id: session.trackData.count) {
            let data = session.trackData
            let result = await Task.detached(priority: .userInitiated) { () -> (TrackAnalysis, [Int: PisteMatch]) in
                let analysis = TrackAnalyzer.analyze(TrackCoding.decode(data))
                // Quelle piste ? On compare la trace avec celles de la station où l'on a skié.
                guard !analysis.points.isEmpty else { return (analysis, [:]) }
                let middle = analysis.points[analysis.points.count / 2]
                guard let resort = ResortCatalog.resort(near: Coordinate(latitude: middle.latitude, longitude: middle.longitude))
                else { return (analysis, [:]) }
                return (analysis, PisteMatcher(resort: resort).matches(for: analysis))
            }.value
            analysis = result.0
            matches = result.1
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(session.title)
                .font(.largeTitle.weight(.bold))
            Text(session.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR"))).capitalized)
                .font(.headline)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                SourceBadge(source: session.source)
                Text("\(session.startDate.formatted(date: .omitted, time: .shortened)) – \(session.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var stats: some View {
        LazyVGrid(columns: statColumns, spacing: 12) {
            StatTile(title: "Descentes", value: "\(session.runCount)", symbol: "figure.skiing.downhill", color: Theme.ice)
            StatTile(title: "Vitesse max", value: Format.speed(session.maxSpeed, decimals: 1), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
            StatTile(title: "Dénivelé", value: Format.meters(session.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
            StatTile(title: "Distance ski", value: Format.kilometers(session.skiDistance), unit: "km", symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Theme.distance)
            StatTile(title: "Temps de ski", value: Format.duration(session.skiDuration), symbol: "stopwatch", color: Theme.ice)
            StatTile(title: "Durée totale", value: Format.duration(session.duration), symbol: "clock", color: Theme.ice)
            StatTile(title: "Vitesse moy.", value: Format.speed(session.averageRunSpeed), unit: "km/h", symbol: "speedometer", color: Theme.speed)
            StatTile(title: "Altitude max", value: Format.meters(session.maxAltitude), unit: "m", symbol: "mountain.2", color: Theme.altitude)
        }
    }

    private var heartCard: some View {
        HStack(spacing: 0) {
            if let average = session.averageHeartRate {
                heartValue(title: "Cardio moyen", value: Format.number(average), unit: "bpm", symbol: "heart.fill")
            }
            if let max = session.maxHeartRate {
                heartValue(title: "Cardio max", value: Format.number(max), unit: "bpm", symbol: "bolt.heart.fill")
            }
            if let energy = session.activeEnergy {
                heartValue(title: "Calories", value: Format.number(energy), unit: "kcal", symbol: "flame.fill")
            }
        }
        .card()
    }

    private func heartValue(title: String, value: String, unit: String, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(Theme.heart)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title3.weight(.bold)).monospacedDigit()
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func charts(_ analysis: TrackAnalysis) -> some View {
        let samples = analysis.chartSamples()
        return VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Altitude", trailing: "\(Format.meters(analysis.minAltitude)) – \(Format.meters(analysis.maxAltitude)) m")
                AltitudeChart(samples: samples).frame(height: 160)
            }
            .card()

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Vitesse", trailing: "km/h")
                SpeedChart(samples: samples).frame(height: 160)
            }
            .card()
        }
    }

    private func runsList(_ analysis: TrackAnalysis) -> some View {
        let fastest = analysis.runs.max { $0.maxSpeed < $1.maxSpeed }?.number
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Descentes", trailing: "\(analysis.runCount)")
            ForEach(analysis.runs) { run in
                NavigationLink {
                    RunDetailView(analysis: analysis, run: run, match: matches[run.number])
                } label: {
                    RunRow(run: run, match: matches[run.number], isFastest: run.number == fastest)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var noTrack: some View {
        VStack(spacing: 8) {
            Image(systemName: "location.slash").font(.title2).foregroundStyle(.secondary)
            Text("Pas de parcours GPS pour cette séance.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Active la localisation pour l'app Exercice sur la Watch pour voir tes descentes.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

struct RunRow: View {
    let run: RunSummary
    var match: PisteMatch?
    var isFastest = false

    var body: some View {
        HStack(spacing: 14) {
            Text("\(run.number)")
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .frame(width: 38, height: 38)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if let match {
                        // Une pastille par piste empruntée, dans l'ordre.
                        HStack(spacing: -4) {
                            ForEach(match.segments) { LevelBadge(level: $0.level, size: 8) }
                        }
                        Text(match.title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(2)
                    } else {
                        Text("Descente \(run.number)")
                            .font(.subheadline.weight(.bold))
                    }
                    if isFastest {
                        Image(systemName: "bolt.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.speed)
                    }
                }
                Text("\(run.startDate.formatted(date: .omitted, time: .shortened)) · \(Format.duration(run.duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    InlineStat(value: Format.speed(run.maxSpeed, decimals: 1), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
                    InlineStat(value: Format.meters(run.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
                    InlineStat(value: Format.kilometers(run.distance), unit: "km", symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Theme.distance)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .card(padding: 12)
    }
}

/// Faits marquants par piste : la plus descendue, la plus rapide, le plus gros dénivelé.
struct PisteHighlights: View {
    let statistics: PisteStatistics

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Tes pistes", trailing: "\(statistics.pistes.count) différente\(statistics.pistes.count > 1 ? "s" : "")")

            VStack(spacing: 0) {
                if let top = statistics.mostDescended {
                    row(
                        title: "Piste la plus descendue", stat: top, symbol: "arrow.triangle.2.circlepath", color: Theme.ice,
                        value: "\(top.runs) fois", detail: "\(Format.meters(top.verticalDrop)) m de dénivelé"
                    )
                }
                if let fastest = statistics.fastest {
                    divider
                    row(
                        title: "Piste la plus rapide", stat: fastest, symbol: "gauge.with.dots.needle.67percent", color: Theme.speed,
                        value: "\(Format.speed(fastest.maxSpeed, decimals: 1)) km/h", detail: "vitesse max"
                    )
                }
                if let drop = statistics.biggestDrop {
                    divider
                    row(
                        title: "Plus gros dénivelé", stat: drop, symbol: "arrow.down.right", color: Theme.vertical,
                        value: "\(Format.meters(drop.verticalDrop)) m", detail: "\(Format.kilometers(drop.distance)) km skiés"
                    )
                }
            }
            .card(padding: 4)

            if statistics.pistes.count > 1 {
                VStack(spacing: 0) {
                    ForEach(Array(statistics.pistes.enumerated()), id: \.element.id) { index, stat in
                        if index > 0 { divider }
                        HStack(spacing: 10) {
                            LevelBadge(level: stat.level, size: 9)
                            Text(stat.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text("\(stat.runs)×")
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                            Text("\(Format.meters(stat.verticalDrop)) m")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 64, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                    }
                }
                .card(padding: 4)
            }
        }
    }

    private var divider: some View {
        Divider().overlay(Theme.cardBorder).padding(.horizontal, 12)
    }

    private func row(title: String, stat: PisteStat, symbol: String, color: Color, value: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    LevelBadge(level: stat.level, size: 9)
                    Text(stat.name)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .font(.headline.monospacedDigit())
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }
}
