import MapKit
import SkiCore
import SwiftUI

/// Écran pendant l'enregistrement.
///
/// Chaque bloc est une vue à part qui ne lit que ce dont elle a besoin : la vitesse change
/// à chaque point GPS (~1 fois par seconde), mais le reste de l'écran (statistiques, carte)
/// ne change que toutes les ~3 s. Sans ça, tout l'écran était redessiné chaque seconde.
struct LiveSessionView: View {
    @Environment(SessionRecorder.self) private var recorder
    let onFinished: (SkiSession?) -> Void

    @State private var confirmStop = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                LiveHeader()
                LiveGauge()
                    .frame(height: 250)
                    .padding(.vertical, 4)
                LiveStats()
                LiveMap()
                LiveControls { confirmStop = true }
            }
            .padding()
        }
        .confirmationDialog("Terminer la séance ?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Enregistrer la séance") {
                Task { onFinished(await recorder.finish()) }
            }
            Button("Supprimer sans enregistrer", role: .destructive) {
                recorder.discard()
            }
            Button("Continuer à skier", role: .cancel) {}
        }
    }
}

/// Phase en cours + chrono.
private struct LiveHeader: View {
    @Environment(SessionRecorder.self) private var recorder

    var body: some View {
        HStack {
            Label(recorder.phase.label, systemImage: recorder.phase.symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(phaseColor.opacity(0.18), in: Capsule())
                .foregroundStyle(phaseColor)
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: recorder.phase)

            Spacer()

            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(Format.clock(recorder.elapsed(at: context.date)))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(recorder.state == .paused ? .secondary : .primary)
            }
        }
    }

    private var phaseColor: Color {
        switch recorder.phase {
        case .descending: Theme.ice
        case .lift: Theme.vertical
        case .paused: Theme.altitude
        case .stopped, .moving: .secondary
        }
    }
}

/// Compteur de vitesse : la seule vue qui bouge à chaque point GPS.
private struct LiveGauge: View {
    @Environment(SessionRecorder.self) private var recorder

    var body: some View {
        SpeedGauge(
            speed: recorder.state == .paused ? 0 : recorder.currentSpeed,
            maxSpeed: recorder.analysis.maxSpeed
        )
    }
}

private struct LiveStats: View {
    @Environment(SessionRecorder.self) private var recorder

    var body: some View {
        let analysis = recorder.analysis
        LazyVGrid(columns: statColumns, spacing: 12) {
            StatTile(title: "Descentes", value: "\(analysis.runCount)", symbol: "figure.skiing.downhill", color: Theme.ice)
            StatTile(title: "Vitesse max", value: Format.speed(analysis.maxSpeed, decimals: 1), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
            StatTile(title: "Dénivelé", value: Format.meters(analysis.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
            StatTile(title: "Distance ski", value: Format.kilometers(analysis.skiDistance), unit: "km", symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Theme.distance)
            StatTile(title: "Altitude", value: recorder.currentAltitude.map { Format.meters($0) } ?? "–", unit: "m", symbol: "mountain.2", color: Theme.altitude)
            StatTile(title: "Temps de ski", value: Format.duration(analysis.skiDuration), symbol: "stopwatch", color: Theme.ice)
        }
    }
}

/// Carte du parcours en direct.
private struct LiveMap: View {
    @Environment(SessionRecorder.self) private var recorder
    @State private var mapPosition: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        // Le tracé n'est recalculé que quand l'analyse change (toutes les ~3 s).
        let coordinates = recorder.analysis.coordinates(maxCount: 300)
        Map(position: $mapPosition) {
            UserAnnotation()
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates)
                    .stroke(Theme.ice, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }
        .mapStyle(.hybrid(elevation: .realistic))
        .mapControls { MapUserLocationButton() }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct LiveControls: View {
    @Environment(SessionRecorder.self) private var recorder
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                recorder.state == .paused ? recorder.resume() : recorder.pause()
            } label: {
                Label(
                    recorder.state == .paused ? "Reprendre" : "Pause",
                    systemImage: recorder.state == .paused ? "play.fill" : "pause.fill"
                )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Theme.cardRaised, in: Capsule())
            }

            Button(action: onStop) {
                Label("Terminer", systemImage: "stop.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.danger, in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: recorder.state)
        .padding(.top, 4)
    }
}

/// Grand compteur de vitesse en arc de cercle.
struct SpeedGauge: View {
    /// m/s
    let speed: Double
    let maxSpeed: Double

    /// L'échelle s'adapte : au moins 60 km/h, sinon la vitesse max + 10 %.
    private var scale: Double { max(60, Format.kmh(maxSpeed) * 1.1) }
    private var fraction: Double { min(1, Format.kmh(speed) / scale) }
    private var maxFraction: Double { min(1, Format.kmh(maxSpeed) / scale) }

    private let arc = 0.75 // 270°

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: arc)
                .stroke(Theme.card, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(135))

            Circle()
                .trim(from: 0, to: arc * fraction)
                .stroke(
                    AngularGradient(colors: [Theme.ice, Theme.deep, Theme.speed], center: .center, startAngle: .degrees(0), endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: 18, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
                .animation(.easeOut(duration: 0.6), value: fraction)

            // Repère de la vitesse max.
            if maxFraction > 0 {
                Capsule()
                    .fill(.white)
                    .frame(width: 4, height: 26)
                    .offset(y: -106)
                    .rotationEffect(.degrees(-135 + 270 * maxFraction))
                    .animation(.easeOut, value: maxFraction)
            }

            VStack(spacing: 0) {
                Text(Format.speed(speed))
                    .font(.system(size: 84, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Format.kmh(speed)))
                    .animation(.snappy, value: Int(Format.kmh(speed)))
                Text("km/h")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("max \(Format.speed(maxSpeed, decimals: 1))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.speed)
                    .padding(.top, 6)
            }
        }
        .frame(width: 230, height: 230)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vitesse \(Format.speed(speed)) kilomètres heure, maximum \(Format.speed(maxSpeed, decimals: 1))")
    }
}
