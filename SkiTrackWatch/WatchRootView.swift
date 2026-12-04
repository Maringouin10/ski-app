import SwiftUI

struct WatchRootView: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        Group {
            switch recorder.state {
            case .idle:
                WatchIdleView()
            case .starting:
                ProgressView("Démarrage…")
            case .recording, .paused:
                WatchLiveView()
            case .saving:
                ProgressView("Enregistrement…")
            case .finished:
                WatchSummaryView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: recorder.state)
    }
}

// MARK: - Avant la séance

private struct WatchIdleView: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "figure.skiing.downhill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Theme.accentGradient)

            Button {
                Task { await recorder.start() }
            } label: {
                Text("Démarrer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.deep)

            if recorder.locationDenied {
                Text("Active la localisation dans Réglages > Confidentialité.")
                    .font(.caption2)
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
            } else if let message = recorder.errorMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Pendant la séance

/// Trois pages : vitesse et descentes, autres statistiques, commandes.
private struct WatchLiveView: View {
    var body: some View {
        TabView {
            MainPage()
            StatsPage()
            ControlsPage()
        }
        .tabViewStyle(.page)
    }
}

/// La vitesse change à chaque point GPS : elle est isolée dans sa propre vue.
private struct SpeedReadout: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        VStack(spacing: -2) {
            Text(Format.speed(recorder.state == .paused ? 0 : recorder.currentSpeed))
                .font(.system(size: 54, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text("km/h")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MainPage: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Label(recorder.phase.label, systemImage: recorder.phase.symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(recorder.state == .paused ? Theme.altitude : Theme.ice)
                    .lineLimit(1)
                Spacer(minLength: 4)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(Format.clock(recorder.elapsed()))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
            }

            SpeedReadout()

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(recorder.analysis.runCount)")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ice)
                    .contentTransition(.numericText())
                Text(recorder.analysis.runCount > 1 ? "descentes" : "descente")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct StatsPage: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        let analysis = recorder.analysis
        ScrollView {
            VStack(spacing: 8) {
                row("Vitesse max", Format.speed(analysis.maxSpeed, decimals: 1), "km/h", Theme.speed, "gauge.with.dots.needle.67percent")
                row("Dénivelé", Format.meters(analysis.verticalDrop), "m", Theme.vertical, "arrow.down.right")
                row("Distance ski", Format.kilometers(analysis.skiDistance), "km", Theme.distance, "point.topleft.down.to.point.bottomright.curvepath")
                row("Altitude", recorder.currentAltitude.map { Format.meters($0) } ?? "–", "m", Theme.altitude, "mountain.2")
                row("Cardio", recorder.heartRate.map { Format.number($0) } ?? "–", "bpm", Theme.heart, "heart.fill")
            }
            .padding(.horizontal, 4)
        }
    }

    private func row(_ title: String, _ value: String, _ unit: String, _ color: Color, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 22)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(.body, design: .rounded, weight: .bold))
                .monospacedDigit()
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ControlsPage: View {
    @Environment(WatchRecorder.self) private var recorder
    @State private var confirmStop = false

    var body: some View {
        VStack(spacing: 10) {
            Button {
                if recorder.state == .paused { recorder.resume() } else { recorder.pause() }
            } label: {
                Label(
                    recorder.state == .paused ? "Reprendre" : "Pause",
                    systemImage: recorder.state == .paused ? "play.fill" : "pause.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .tint(Theme.altitude)

            Button(role: .destructive) {
                confirmStop = true
            } label: {
                Label("Terminer", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(Theme.danger)
        }
        .padding(.horizontal, 4)
        .confirmationDialog("Terminer la séance ?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Enregistrer", role: .none) {
                Task { await recorder.finish() }
            }
            Button("Continuer", role: .cancel) {}
        }
    }
}

// MARK: - Résumé

private struct WatchSummaryView: View {
    @Environment(WatchRecorder.self) private var recorder

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text("Séance terminée")
                    .font(.headline)

                if let summary = recorder.summary {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(summary.runCount)")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ice)
                        Text(summary.runCount > 1 ? "descentes" : "descente")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    line("Vitesse max", "\(Format.speed(summary.maxSpeed, decimals: 1)) km/h", Theme.speed)
                    line("Dénivelé", "\(Format.meters(summary.verticalDrop)) m", Theme.vertical)
                    line("Distance ski", "\(Format.kilometers(summary.skiDistance)) km", Theme.distance)
                    line("Durée", Format.duration(summary.duration), Theme.ice)
                    if summary.calories > 0 {
                        line("Calories", "\(Format.number(summary.calories)) kcal", Theme.heart)
                    }
                }

                if let message = recorder.errorMessage {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(Theme.danger)
                        .multilineTextAlignment(.center)
                } else {
                    Text("Retrouve-la dans SkiTrack sur ton iPhone (onglet Historique).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button("OK") { recorder.reset() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.deep)
            }
            .padding(.horizontal, 4)
        }
    }

    private func line(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}
