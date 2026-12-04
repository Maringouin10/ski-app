import MapKit
import SkiCore
import SwiftUI

/// Écran pendant l'enregistrement.
struct LiveSessionView: View {
    @Environment(SessionRecorder.self) private var recorder
    let onFinished: (SkiSession?) -> Void

    @State private var confirmStop = false
    @State private var mapPosition: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                topBar
                SpeedGauge(
                    speed: recorder.state == .paused ? 0 : recorder.currentSpeed,
                    maxSpeed: recorder.analysis.maxSpeed
                )
                .frame(height: 250)
                .padding(.vertical, 4)

                LazyVGrid(columns: statColumns, spacing: 12) {
                    StatTile(title: "Descentes", value: "\(recorder.analysis.runCount)", symbol: "figure.skiing.downhill", color: Theme.ice)
                    StatTile(title: "Vitesse max", value: Format.speed(recorder.analysis.maxSpeed, decimals: 1), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
                    StatTile(title: "Dénivelé", value: Format.meters(recorder.analysis.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
                    StatTile(title: "Distance ski", value: Format.kilometers(recorder.analysis.skiDistance), unit: "km", symbol: "point.topleft.down.to.point.bottomright.curvepath", color: Theme.distance)
                    StatTile(title: "Altitude", value: recorder.currentAltitude.map { Format.meters($0) } ?? "–", unit: "m", symbol: "mountain.2", color: Theme.altitude)
                    StatTile(title: "Temps de ski", value: Format.duration(recorder.analysis.skiDuration), symbol: "stopwatch", color: Theme.ice)
                }

                liveMap
                controls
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

    private var topBar: some View {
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

    private var liveMap: some View {
        let coordinates = recorder.analysis.coordinates(maxCount: 800)
        return Map(position: $mapPosition) {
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

    private var controls: some View {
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

            Button {
                confirmStop = true
            } label: {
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
