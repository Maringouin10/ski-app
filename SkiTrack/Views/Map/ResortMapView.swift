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

/// Fond de carte : image satellite, ou fond clair avec courbes de niveau.
enum MapMode: String, CaseIterable {
    case satellite
    case relief

    var label: String {
        switch self {
        case .satellite: "Satellite"
        case .relief: "Relief"
        }
    }

    var symbol: String {
        switch self {
        case .satellite: "globe.americas.fill"
        case .relief: "mountain.2.fill"
        }
    }
}

/// Zone d'ombre prête à être dessinée.
private struct ShadingPolygon: Identifiable {
    let id: Int
    let polygon: MKPolygon
}

private struct PisteLine: Identifiable {
    let id: Int
    let groupID: String
    let level: Level
    let isClosed: Bool
    let coordinates: [CLLocationCoordinate2D]

    var lineColor: Color { isClosed ? .gray : level.color }

    /// Sur le satellite : liseré blanc. Sur le fond blanc du mode relief, un liseré blanc
    /// serait invisible : on met un liseré sombre pour que les pistes ressortent.
    func casingColor(relief: Bool) -> Color {
        if isClosed { return relief ? .gray.opacity(0.5) : .white.opacity(0.6) }
        guard relief else { return level.casing }
        switch level {
        case .doubleBlack: return level.casing
        case .black: return .white
        default: return .black.opacity(0.35)
        }
    }
}

private struct LiftLine: Identifiable {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
}

private struct ContourPath: Identifiable {
    let id: Int
    let isMajor: Bool
    let coordinates: [CLLocationCoordinate2D]
}

private struct ContourLabel: Identifiable {
    let id: Int
    let text: String
    let coordinate: CLLocationCoordinate2D
}

/// Tout ce que la carte dessine, converti **une seule fois** en types MapKit (hors du
/// thread principal). Sans ça, chaque geste sur la carte reconvertissait des milliers de points.
private struct MapScene: @unchecked Sendable {
    let pistes: [PisteLine]
    let lifts: [LiftLine]
    let contours: [ContourPath]
    let contourLabels: [ContourLabel]
    let shading: [ShadingPolygon]
    /// Aplat blanc du mode relief.
    let canvas: [CLLocationCoordinate2D]

    init(resort: ResortMap) {
        pistes = resort.pistes.map {
            PisteLine(id: $0.id, groupID: Self.groupID(of: $0), level: $0.level, isClosed: $0.isClosed, coordinates: $0.path.map(\.coordinate))
        }
        lifts = resort.lifts.map { LiftLine(id: $0.id, coordinates: $0.path.map(\.coordinate)) }
        contours = resort.contours.enumerated().map {
            ContourPath(id: $0.offset, isMajor: $0.element.isMajor, coordinates: $0.element.path.map(\.coordinate))
        }
        contourLabels = resort.contours.enumerated().filter { $0.element.isMajor }.map {
            ContourLabel(id: $0.offset, text: "\($0.element.elevation) m", coordinate: $0.element.midpoint.coordinate)
        }
        shading = resort.shading.enumerated().compactMap { index, zone in
            guard let outer = zone.rings.first else { return nil }
            let holes = zone.rings.dropFirst().map { ring -> MKPolygon in
                var coordinates = ring.map(\.coordinate)
                return MKPolygon(coordinates: &coordinates, count: coordinates.count)
            }
            var coordinates = outer.map(\.coordinate)
            let polygon = MKPolygon(coordinates: &coordinates, count: coordinates.count, interiorPolygons: holes.isEmpty ? nil : holes)
            return ShadingPolygon(id: index, polygon: polygon)
        }
        // Rectangle d'environ 13 × 18 km : assez pour couvrir l'écran, sans surcharger MapKit.
        let c = resort.center
        let dLat = 0.08, dLon = 0.12
        canvas = [
            CLLocationCoordinate2D(latitude: c.latitude - dLat, longitude: c.longitude - dLon),
            CLLocationCoordinate2D(latitude: c.latitude - dLat, longitude: c.longitude + dLon),
            CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon),
            CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude - dLon),
        ]
    }

    /// Même clé que `ResortMap.pisteGroups`.
    static func groupID(of piste: Piste) -> String {
        piste.name.map { "\($0)|\(piste.level.rawValue)" } ?? "id\(piste.id)"
    }
}

private enum MapItem: Hashable {
    case piste(String)
    case lift(Int)
}

/// Carte 3D d'une station avec ses pistes (vertes, bleues, noires) et ses remontées.
struct ResortMapView: View {
    /// Chargées en arrière-plan à l'ouverture de l'onglet (le relief pèse ~400 Ko).
    @State private var resorts: [ResortMap] = []
    @State private var isLoading = true
    @State private var scene: MapScene?

    @State private var resortID = ""
    @State private var position: MapCameraPosition = .automatic
    /// Palier de zoom (0 = loin … 4 = très près). On ne redessine la carte que quand il change.
    @State private var zoomStep = 0
    @State private var hiddenLevels: Set<Level> = [.freeride]
    @State private var showLifts = true
    @State private var selection: MapItem?
    @AppStorage("resortMapMode") private var mode = MapMode.satellite

    private var resort: ResortMap? { resorts.first { $0.id == resortID } }

    // Paliers : distance de la caméra (m) → palier.
    private static func step(for distance: Double) -> Int {
        switch distance {
        case ..<1500: 4
        case ..<2400: 3
        case ..<3600: 2
        case ..<5200: 1
        default: 0
        }
    }

    // Épaisseurs par palier : fines de loin (sinon « un tas de lignes »), épaisses de près.
    private var pisteWidth: Double { [1.4, 2.0, 2.7, 3.5, 4.4][zoomStep] }
    private var casingWidth: Double { [2.4, 3.4, 4.4, 5.6, 7.0][zoomStep] }
    private var liftWidth: Double { [1.2, 1.5, 1.9, 2.3, 2.6][zoomStep] }
    /// Repères des pistes à partir du palier 1, noms à partir du palier 2, altitudes des courbes au palier 3.
    private var showsMarkers: Bool { zoomStep >= 1 }
    private var showsNames: Bool { zoomStep >= 2 }
    private var showsContourLabels: Bool { zoomStep >= 3 }

    var body: some View {
        ZStack {
            if let resort, let scene {
                map(of: resort, scene: scene)
                    .ignoresSafeArea(edges: .top)
                overlays(of: resort)
            } else if isLoading {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large)
                    Text("Chargement de la carte…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Carte indisponible", systemImage: "map", description: Text("Les données de la station sont introuvables."))
            }
        }
        .background(Theme.background)
        // Lecture du fichier et conversion en types MapKit : hors du thread principal.
        .task {
            guard resorts.isEmpty else { return }
            resorts = await Task.detached(priority: .userInitiated) { ResortCatalog.all }.value
            resortID = resorts.first?.id ?? ""
            isLoading = false
        }
        .task(id: resortID) {
            guard let resort else { return }
            selection = nil
            scene = await Task.detached(priority: .userInitiated) { MapScene(resort: resort) }.value
            zoomStep = Self.step(for: resort.cameraDistance)
            position = initialCamera(for: resort)
        }
    }

    // MARK: - Carte

    private func map(of resort: ResortMap, scene: MapScene) -> some View {
        let visiblePistes = scene.pistes.filter { !hiddenLevels.contains($0.level) }
        let selectedKey: String? = if case .piste(let key) = selection { key } else { nil }
        let selectedLift: Int? = if case .lift(let id) = selection { id } else { nil }
        let dimOthers = selection != nil
        let relief = mode == .relief
        let style: MapStyle = relief
            ? .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll)
            : .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
        // Repères : seulement de près (sinon un tas de pastilles) ; de loin, juste la piste choisie.
        let markerGroups = resort.pisteGroups.filter { group in
            !hiddenLevels.contains(group.level) && (showsMarkers || group.id == selectedKey)
        }

        return Map(position: $position) {
            // 0. Relief : aplat blanc, ombrage, puis courbes de niveau.
            if relief {
                // L'aplat blanc cache le vert des parcs et forêts du fond de carte
                // (qui masquait les pistes vertes).
                MapPolygon(coordinates: scene.canvas)
                    .foregroundStyle(Color.white)
                    .stroke(.clear, lineWidth: 0)
                ForEach(scene.shading) { zone in
                    MapPolygon(zone.polygon)
                        .foregroundStyle(Color.black.opacity(0.09))
                        .stroke(.clear, lineWidth: 0)
                        .mapOverlayLevel(level: .aboveLabels)
                }
                ForEach(scene.contours) { line in
                    MapPolyline(coordinates: line.coordinates)
                        .stroke(
                            Color(red: 0.50, green: 0.37, blue: 0.26).opacity(line.isMajor ? 0.9 : 0.55),
                            style: StrokeStyle(lineWidth: line.isMajor ? 1.3 : 0.7, lineCap: .round, lineJoin: .round)
                        )
                        .mapOverlayLevel(level: .aboveLabels)
                }
                if showsContourLabels {
                    ForEach(scene.contourLabels) { label in
                        Annotation("", coordinate: label.coordinate, anchor: .center) {
                            Text(label.text)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color(red: 0.45, green: 0.33, blue: 0.22))
                                .padding(.horizontal, 3)
                                .background(.white.opacity(0.8), in: Capsule())
                                .allowsHitTesting(false)
                        }
                    }
                }
            }

            // 1. Liserés (dessous), pour que les pistes ressortent du fond.
            //    Inutiles (et coûteux) quand tout est dézoomé, sauf pour la piste choisie.
            ForEach(visiblePistes.filter { zoomStep >= 1 || $0.groupID == selectedKey }) { line in
                let highlighted = line.groupID == selectedKey
                MapPolyline(coordinates: line.coordinates)
                    .stroke(
                        highlighted ? Color.yellow : line.casingColor(relief: relief).opacity(dimOthers ? 0.35 : 0.9),
                        style: StrokeStyle(lineWidth: casingWidth + (highlighted ? 3 : 0), lineCap: .round, lineJoin: .round)
                    )
                    .mapOverlayLevel(level: .aboveLabels)
            }

            // 2. Couleur de la piste.
            ForEach(visiblePistes) { line in
                let highlighted = line.groupID == selectedKey
                MapPolyline(coordinates: line.coordinates)
                    .stroke(
                        line.lineColor.opacity(dimOthers && !highlighted ? 0.45 : 1),
                        style: StrokeStyle(
                            lineWidth: pisteWidth + (highlighted ? 2 : 0),
                            lineCap: .round,
                            lineJoin: .round,
                            dash: line.isClosed ? [2, 5] : (line.level == .freeride ? [6, 4] : [])
                        )
                    )
                    .mapOverlayLevel(level: .aboveLabels)
            }

            // 3. Remontées : câble blanc sur liseré sombre.
            if showLifts {
                ForEach(scene.lifts) { lift in
                    let highlighted = lift.id == selectedLift
                    MapPolyline(coordinates: lift.coordinates)
                        .stroke(highlighted ? Color.yellow : .black.opacity(0.85), style: StrokeStyle(lineWidth: liftWidth + 1.6 + (highlighted ? 2 : 0), lineCap: .round))
                        .mapOverlayLevel(level: .aboveLabels)
                    MapPolyline(coordinates: lift.coordinates)
                        .stroke(.white, style: StrokeStyle(lineWidth: liftWidth, lineCap: .butt, dash: [6, 4]))
                        .mapOverlayLevel(level: .aboveLabels)
                }
            }

            // 4. Repères touchables.
            ForEach(markerGroups) { group in
                Annotation("", coordinate: group.labelPiste.midpoint.coordinate, anchor: .center) {
                    Button {
                        selection = .piste(group.id)
                    } label: {
                        PisteMarker(
                            group: group,
                            showsName: showsNames || group.id == selectedKey,
                            isSelected: group.id == selectedKey,
                            compact: !showsNames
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
                                showsName: showsNames || lift.id == selectedLift,
                                isSelected: lift.id == selectedLift,
                                compact: !showsNames
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .mapStyle(style)
        // Le fond « blanc » doit rester clair même si l'app est en thème sombre.
        .environment(\.colorScheme, relief ? .light : .dark)
        .mapControls {
            MapCompass()
            MapPitchToggle()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            let step = Self.step(for: context.camera.distance)
            if step != zoomStep { zoomStep = step }
        }
    }

    private func initialCamera(for resort: ResortMap) -> MapCameraPosition {
        .camera(MapCamera(
            centerCoordinate: resort.center.coordinate,
            distance: resort.cameraDistance,
            heading: 0,
            pitch: 65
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
            Text(mode == .relief ? "\(resort.attribution) · Relief : © Ressources naturelles Canada (LiDAR)" : resort.attribution)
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
            VStack(alignment: .leading, spacing: 8) {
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
                    Text("\(resort.openPisteCount) pistes · \(resort.lifts.count) remontées · \(Format.kilometers(resort.totalPisteLength)) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            modePicker
            }
            Spacer()
        }
    }

    /// Satellite ou fond clair avec courbes de niveau (la carte reste en 3D dans les deux cas).
    private var modePicker: some View {
        HStack(spacing: 2) {
            ForEach(MapMode.allCases, id: \.self) { item in
                Button {
                    withAnimation(.snappy) { mode = item }
                } label: {
                    Label(item.label, systemImage: item.symbol)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(mode == item ? Theme.ice.opacity(0.9) : .clear, in: Capsule())
                        .foregroundStyle(mode == item ? Color.black : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == item ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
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
    /// Pastille réduite quand on est assez loin.
    var compact = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: group.level.symbol)
                .font(.system(size: isSelected ? 13 : (compact ? 7 : 9), weight: .bold))
                .foregroundStyle(group.level == .black || group.level == .doubleBlack ? .white : group.lineColor)
                .padding(isSelected ? 6 : (compact ? 3 : 4))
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
    var compact = false

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "cablecar.fill")
                .font(.system(size: compact ? 8 : 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(compact ? 3.5 : 5)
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
