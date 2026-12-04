import SkiCore
import SwiftData
import SwiftUI

struct SessionDetailView: View {
    let session: SkiSession

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var analysis: TrackAnalysis?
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
            analysis = await Task.detached(priority: .userInitiated) {
                TrackAnalyzer.analyze(TrackCoding.decode(data))
            }.value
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
                    RunDetailView(analysis: analysis, run: run)
                } label: {
                    RunRow(run: run, isFastest: run.number == fastest)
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
    var isFastest = false

    var body: some View {
        HStack(spacing: 14) {
            Text("\(run.number)")
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .frame(width: 38, height: 38)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(run.startDate.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.weight(.semibold))
                    Text("· \(Format.duration(run.duration))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if isFastest {
                        Image(systemName: "bolt.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.speed)
                    }
                }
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
