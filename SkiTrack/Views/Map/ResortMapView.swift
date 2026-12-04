import MapKit
import SkiCore
import SwiftUI

// MARK: - Couleurs des pistes

extension Level {
    /// Couleur de la piste, comme sur un plan des pistes.
    var color: Color {
        switch self {
        case .green: Color(red: 0.13, green: 0.80, blue: 0.38)
        case .blue: Color(red: 0.16, green: 0.46, blue: 1.00)
        case .black: Color(red: 0.07, green: 0.07, blue: 0.09)
        case .doubleBlack: Color(red: 0.07, green: 0.07, blue: 0.09)
        case .freeride: Color(red: 1.00, green: 0.62, blue: 0.12)
        }
    }

    /// Liseré autour de la piste, pour qu'elle reste lisible sur l'image satellite.
    /// Les doubles noires ont un liseré rouge pour les distinguer des noires.
    var casing: Color {
        self == .doubleBlack ? Color(red: 1.0, green: 0.25, blue: 0.30) : .white
    }
}

private enum MapItem: Hashable {
    case piste(String)
    case lift(Int)
}

/// Carte 3D d'une station avec ses pistes (vertes, bleues, noires) et ses remontées.
struct ResortMapView: View {
    private let resorts = ResortCatalog.all

    @State private var resortID = ResortCatalog.all.first?.id ?? ""
    @State private var position: MapCameraPosition = .automatic
    @State private var cameraDistance: Double = 6000
    @State private var hiddenLevels: Set<Level> = [.freeride]
    @State private var showLifts = true
    @State private var selection: MapItem?

    private var resort: ResortMap? { resorts.first { $0.id == resortID } }

    /// En dessous de cette distance de caméra (m), les noms s'affichent.
    private let labelDistance = 3200.0

    var body: some View {
        ZStack {
            if let resort {
                map(of: resort)
                    .ignoresSafeArea(edges: .top)
                overlays(of: resort)
            } else {
                ContentUnavailableView("Carte indisponible", systemImage: "map", description: Text("Les données de la station sont introuvables."))
            }
        }
        .background(Theme.background)
        .onAppear { if let resort { position = initialCamera(for: resort) } }
        .onChange(of: resortID) {
            selection = nil
            if let resort { withAnimation(.easeInOut(duration: 1.2)) { position = initialCamera(for: resort) } }
        }
    }

    // MARK: - Carte

    private func map(of resort: ResortMap) -> some View {
        let groups = resort.pisteGroups.filter { !hiddenLevels.contains($0.level) }
        let selectedKey: String? = if case .piste(let key) = selection { key } else { nil }
        let selectedLift: Int? = if case .lift(let id) = selection { id } else { nil }
        let dimOthers = selection != nil

        return Map(position: $position) {
            // 1. Liserés (dessous), pour que les pistes ressortent sur le satellite.
            ForEach(groups) { group in
                let highlighted = group.id == selectedKey
                ForEach(group.pistes) { piste in
                    MapPolyline(coordinates: piste.path.map(\.coordinate))
                        .stroke(
                            highlighted ? Color.yellow : group.casingColor.opacity(dimOthers ? 0.35 : 0.95),
                            style: StrokeStyle(lineWidth: highlighted ? 10 : 7, lineCap: .round, lineJoin: .round)
                        )
                }
            }

            // 2. Couleur de la piste.
            ForEach(groups) { group in
                let highlighted = group.id == selectedKey
                ForEach(group.pistes) { piste in
                    MapPolyline(coordinates: piste.path.map(\.coordinate))
                        .stroke(
                            group.lineColor.opacity(dimOthers && !highlighted ? 0.45 : 1),
                            style: StrokeStyle(
                                lineWidth: highlighted ? 6 : 4,
                                lineCap: .round,
                                lineJoin: .round,
                                dash: group.isClosed ? [2, 5] : (group.level == .freeride ? [6, 4] : [])
                            )
                        )
                }
            }

            // 3. Remontées : câble blanc sur liseré sombre.
            if showLifts {
                ForEach(resort.lifts) { lift in
                    let highlighted = lift.id == selectedLift
                    MapPolyline(coordinates: lift.path.map(\.coordinate))
                        .stroke(highlighted ? Color.yellow : .black.opacity(0.85), style: StrokeStyle(lineWidth: highlighted ? 7 : 5, lineCap: .round))
                    MapPolyline(coordinates: lift.path.map(\.coordinate))
                        .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt, dash: [7, 5]))
                }
            }

            // 4. Repères touchables.
            ForEach(groups) { group in
                let piste = group.labelPiste
                Annotation("", coordinate: piste.midpoint.coordinate, anchor: .center) {
                    Button {
                        selection = .piste(group.id)
                    } label: {
                        PisteMarker(
                            group: group,
                            showsName: cameraDistance < labelDistance || group.id == selectedKey,
                            isSelected: group.id == selectedKey
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if showLifts {
                ForEach(resort.lifts) { lift in
                    Annotation("", coordinate: lift.midpoint.coordinate, anchor: .center) {
                        Button {
                            selection = .lift(lift.id)
                        } label: {
                            LiftMarker(
                                lift: lift,
                                showsName: cameraDistance < labelDistance || lift.id == selectedLift,
                                isSelected: lift.id == selectedLift
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .mapStyle(.hybrid(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapPitchToggle()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            cameraDistance = context.camera.distance
        }
    }

    private func initialCamera(for resort: ResortMap) -> MapCameraPosition {
        .camera(MapCamera(
            centerCoordinate: resort.center.coordinate,
            distance: resort.cameraDistance,
            heading: 0,
            pitch: 60
        ))
    }

    // MARK: - Interface par-dessus la carte

    private func overlays(of resort: ResortMap) -> some View {
        VStack(spacing: 10) {
            header(of: resort)
            Spacer()
            if let selection {
                infoCard(for: selection, in: resort)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            filters(of: resort)
            Text(resort.attribution)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.85))
                .shadow(radius: 2)
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .animation(.snappy, value: selection)
    }

    /// Choix de la montagne + chiffres clés.
    private func header(of resort: ResortMap) -> some View {
        HStack(alignment: .top) {
            Menu {
                ForEach(resorts) { item in
                    Button {
                        resortID = item.id
                    } label: {
                        if item.id == resortID {
                            Label(item.name, systemImage: "checkmark")
                        } else {
                            Text(item.name)
                        }
                    }
                }
                Divider()
                Button("D'autres stations bientôt…") {}
                    .disabled(true)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "mountain.2.fill")
                            .foregroundStyle(Theme.ice)
                        Text(resort.name)
                            .font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    Text("\(resort.pisteGroups.count) pistes · \(resort.lifts.count) remontées · \(Format.kilometers(resort.totalPisteLength)) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            Spacer()
        }
    }

    /// Légende qui sert aussi de filtre : un toucher affiche ou masque une couleur.
    private func filters(of resort: ResortMap) -> some View {
        let groups = resort.pisteGroups
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Level.allCases, id: \.self) { level in
                    let count = groups.filter { $0.level == level }.count
                    if count > 0 {
                        FilterChip(
                            title: level.label,
                            count: count,
                            symbol: level.symbol,
                            color: level == .black || level == .doubleBlack ? .white : level.color,
                            isOn: !hiddenLevels.contains(level)
                        ) {
                            if hiddenLevels.contains(level) { hiddenLevels.remove(level) } else { hiddenLevels.insert(level) }
                            selection = nil
                        }
                    }
                }
                FilterChip(
                    title: "Remontées",
                    count: resort.lifts.count,
                    symbol: "cablecar.fill",
                    color: .white,
                    isOn: showLifts
                ) {
                    showLifts.toggle()
                    selection = nil
                }
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func infoCard(for selection: MapItem, in resort: ResortMap) -> some View {
        switch selection {
        case .piste(let key):
            if let group = resort.pisteGroups.first(where: { $0.id == key }) {
                InfoCard(
                    symbol: group.level.symbol,
                    symbolColor: group.level == .black || group.level == .doubleBlack ? .white : group.level.color,
                    title: group.name,
                    subtitle: "Piste \(group.level.label.lowercased())\(group.isClosed ? " · fermée" : "")",
                    value: "\(Format.meters(group.length)) m"
                ) { self.selection = nil }
            }
        case .lift(let id):
            if let lift = resort.lifts.first(where: { $0.id == id }) {
                InfoCard(
                    symbol: "cablecar.fill",
                    symbolColor: .white,
                    title: lift.displayName,
                    subtitle: lift.number.map { "\(lift.kindLabel) · n° \($0)" } ?? lift.kindLabel,
                    value: "\(Format.meters(lift.length)) m"
                ) { self.selection = nil }
            }
        }
    }
}

// MARK: - Éléments de la carte

extension PisteGroup {
    var lineColor: Color { isClosed ? .gray : level.color }
    var casingColor: Color { isClosed ? .white.opacity(0.6) : level.casing }
}

extension Coordinate {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Pastille sur une piste ; le nom apparaît quand on zoome.
private struct PisteMarker: View {
    let group: PisteGroup
    let showsName: Bool
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: group.level.symbol)
                .font(.system(size: isSelected ? 13 : 9, weight: .bold))
                .foregroundStyle(group.level == .black || group.level == .doubleBlack ? .white : group.lineColor)
                .padding(isSelected ? 6 : 4)
                .background(group.level == .black || group.level == .doubleBlack ? Color.black : .white, in: Circle())
                .overlay(Circle().strokeBorder(isSelected ? Color.yellow : group.casingColor, lineWidth: isSelected ? 2 : 1.5))
            if showsName {
                Text(group.name)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: Capsule())
                    .fixedSize()
            }
        }
        // Zone de toucher confortable même quand la pastille est petite.
        .padding(6)
        .contentShape(Rectangle())
    }
}

private struct LiftMarker: View {
    let lift: Lift
    let showsName: Bool
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "cablecar.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(isSelected ? Color.orange : Color(white: 0.15), in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
            if showsName {
                Text(lift.displayName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(white: 0.15).opacity(0.85), in: Capsule())
                    .fixedSize()
            }
        }
        .padding(6)
        .contentShape(Rectangle())
    }
}

private struct FilterChip: View {
    let title: String
    let count: Int
    let symbol: String
    let color: Color
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isOn ? color : .secondary)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text("\(count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(isOn ? .primary : .secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(isOn ? color.opacity(0.9) : .clear, lineWidth: 1.5))
            .opacity(isOn ? 1 : 0.7)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityValue(isOn ? "affiché" : "masqué")
    }
}

private struct InfoCard: View {
    let symbol: String
    let symbolColor: Color
    let title: String
    let subtitle: String
    let value: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(symbolColor)
                .frame(width: 44, height: 44)
                .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(value)
                    .font(.headline.monospacedDigit())
                Text("longueur")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fermer")
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
