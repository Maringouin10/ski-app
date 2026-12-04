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
    @AppStorage("resortMapMode") private var mode = MapMode.satellite
    /// Zones d'ombre du relief, converties une fois pour toutes en polygones MapKit.
    @State private var shadingPolygons: [ShadingPolygon] = []

    private var resort: ResortMap? { resorts.first { $0.id == resortID } }

    /// En dessous de cette distance de caméra (m), les noms s'affichent.
    private let labelDistance = 3200.0
    /// Au-delà, on masque les repères des pistes (la carte serait un tas de pastilles).
    private let markerDistance = 4800.0
    /// En dessous, on affiche l'altitude des courbes maîtresses.
    private let contourLabelDistance = 2200.0

    /// 0 = tout dézoomé, 1 = très près : sert à épaissir les traits progressivement.
    private var zoom: Double {
        let far = 6500.0, near = 700.0
        return min(1, max(0, (far - cameraDistance) / (far - near)))
    }

    private var pisteWidth: Double { 1.3 + 3.2 * zoom }
    private var casingWidth: Double { pisteWidth + 1.2 + 1.2 * zoom }
    private var liftWidth: Double { 1.2 + 1.3 * zoom }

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
        .task(id: resortID) {
            shadingPolygons = resort.map(Self.makePolygons) ?? []
        }
        .onAppear {
            if let resort {
                position = initialCamera(for: resort)
                cameraDistance = resort.cameraDistance
            }
        }
        .onChange(of: resortID) {
            selection = nil
            if let resort {
                cameraDistance = resort.cameraDistance
                withAnimation(.easeInOut(duration: 1.2)) { position = initialCamera(for: resort) }
            }
        }
    }

    // MARK: - Carte

    private func map(of resort: ResortMap) -> some View {
        let groups = resort.pisteGroups.filter { !hiddenLevels.contains($0.level) }
        let selectedKey: String? = if case .piste(let key) = selection { key } else { nil }
        let selectedLift: Int? = if case .lift(let id) = selection { id } else { nil }
        let dimOthers = selection != nil
        let relief = mode == .relief
        let showContourLabels = cameraDistance < contourLabelDistance
        let style: MapStyle = relief
            ? .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll)
            : .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)

        return Map(position: $position) {
            // 0. Relief : ombrage, puis courbes de niveau (fines, les « maîtresses » plus marquées).
            if relief {
                // Aplat blanc opaque : cache le vert des parcs et forêts du fond de carte
                // (qui masquait les pistes vertes). Le relief reste visible grâce à l'ombrage.
                MapPolygon(coordinates: whiteCanvas(around: resort.center))
                    .foregroundStyle(Color.white)
                    .stroke(.clear, lineWidth: 0)
                ForEach(shadingPolygons) { zone in
                    MapPolygon(zone.polygon)
                        .foregroundStyle(Color.black.opacity(0.07))
                        .stroke(.clear, lineWidth: 0)
                }
                ForEach(Array(resort.contours.enumerated()), id: \.offset) { _, line in
                    MapPolyline(coordinates: line.path.map(\.coordinate))
                        .stroke(
                            Color(red: 0.50, green: 0.37, blue: 0.26).opacity(line.isMajor ? 0.9 : 0.55),
                            style: StrokeStyle(lineWidth: line.isMajor ? 1.3 : 0.7, lineCap: .round, lineJoin: .round)
                        )
                }
                if showContourLabels {
                    ForEach(Array(resort.contours.filter(\.isMajor).enumerated()), id: \.offset) { _, line in
                        Annotation("", coordinate: line.midpoint.coordinate, anchor: .center) {
                            Text("\(line.elevation) m")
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
            ForEach(groups) { group in
                let highlighted = group.id == selectedKey
                ForEach(group.pistes) { piste in
                    MapPolyline(coordinates: piste.path.map(\.coordinate))
                        .stroke(
                            highlighted ? Color.yellow : group.casingColor.opacity(dimOthers ? 0.35 : 0.9),
                            style: StrokeStyle(lineWidth: casingWidth + (highlighted ? 3 : 0), lineCap: .round, lineJoin: .round)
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
                                lineWidth: pisteWidth + (highlighted ? 2 : 0),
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
                        .stroke(highlighted ? Color.yellow : .black.opacity(0.85), style: StrokeStyle(lineWidth: liftWidth + 1.6 + (highlighted ? 2 : 0), lineCap: .round))
                    MapPolyline(coordinates: lift.path.map(\.coordinate))
                        .stroke(.white, style: StrokeStyle(lineWidth: liftWidth, lineCap: .butt, dash: [6, 4]))
                }
            }

            // 4. Repères touchables (pistes : seulement quand on est assez près).
            ForEach(groups) { group in
                if cameraDistance < markerDistance || group.id == selectedKey {
                    let piste = group.labelPiste
                    Annotation("", coordinate: piste.midpoint.coordinate, anchor: .center) {
                        Button {
                            selection = .piste(group.id)
                        } label: {
                            PisteMarker(
                                group: group,
                                showsName: cameraDistance < labelDistance || group.id == selectedKey,
                                isSelected: group.id == selectedKey,
                                compact: cameraDistance >= labelDistance
                            )
                        }
                        .buttonStyle(.plain)
                    }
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
                                isSelected: lift.id == selectedLift,
                                compact: cameraDistance >= labelDistance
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
            cameraDistance = context.camera.distance
        }
    }

    /// Grand rectangle (~40 × 55 km) qui recouvre tout ce qu'on peut voir autour de la station.
    private func whiteCanvas(around center: Coordinate) -> [CLLocationCoordinate2D] {
        let dLat = 0.25, dLon = 0.35
        return [
            CLLocationCoordinate2D(latitude: center.latitude - dLat, longitude: center.longitude - dLon),
            CLLocationCoordinate2D(latitude: center.latitude - dLat, longitude: center.longitude + dLon),
            CLLocationCoordinate2D(latitude: center.latitude + dLat, longitude: center.longitude + dLon),
            CLLocationCoordinate2D(latitude: center.latitude + dLat, longitude: center.longitude - dLon),
        ]
    }

    private static func makePolygons(for resort: ResortMap) -> [ShadingPolygon] {
        resort.shading.enumerated().compactMap { index, zone in
            guard let outer = zone.rings.first else { return nil }
            let holes = zone.rings.dropFirst().map { ring -> MKPolygon in
                var coordinates = ring.map(\.coordinate)
                return MKPolygon(coordinates: &coordinates, count: coordinates.count)
            }
            var coordinates = outer.map(\.coordinate)
            let polygon = MKPolygon(coordinates: &coordinates, count: coordinates.count, interiorPolygons: holes.isEmpty ? nil : holes)
            return ShadingPolygon(id: index, polygon: polygon)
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
