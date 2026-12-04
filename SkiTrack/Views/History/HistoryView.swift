import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkiSession.startDate, order: .reverse) private var sessions: [SkiSession]
    @AppStorage("healthImportEnabled") private var healthImportEnabled = false

    @State private var isImporting = false
    @State private var importMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if !sessions.isEmpty {
                    SeasonSummaryCard(sessions: sessions)
                        .listRowStyle()
                }

                ForEach(groupedByMonth, id: \.month) { group in
                    Section {
                        ForEach(group.sessions) { session in
                            NavigationLink(value: session) {
                                SessionRow(session: session)
                            }
                            .listRowStyle()
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                SessionStore.delete(group.sessions[index], in: context)
                            }
                        }
                    } header: {
                        SectionHeader(title: group.title, trailing: "\(group.sessions.count) jour\(group.sessions.count > 1 ? "s" : "")")
                            .textCase(nil)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Historique")
            .navigationDestination(for: SkiSession.self) { session in
                SessionDetailView(session: session)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await importFromHealth(silent: false) }
                    } label: {
                        if isImporting {
                            ProgressView()
                        } else {
                            Label("Importer depuis Santé", systemImage: "applewatch.and.arrow.forward")
                        }
                    }
                    .disabled(isImporting)
                }
            }
            .overlay {
                if sessions.isEmpty {
                    emptyState
                }
            }
            .refreshable {
                await importFromHealth(silent: false)
            }
            .task {
                if healthImportEnabled {
                    await importFromHealth(silent: true)
                }
            }
            .alert(
                "Apple Watch",
                isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Aucune séance", systemImage: "snowflake")
        } description: {
            Text("Lance un enregistrement depuis l'onglet Suivi, ou importe tes séances de ski de l'Apple Watch.")
        } actions: {
            Button("Importer depuis Santé") {
                Task { await importFromHealth(silent: false) }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func importFromHealth(silent: Bool) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let result = try await SessionStore.importFromHealth(in: context)
            healthImportEnabled = true
            if !silent || result.imported + result.merged > 0 {
                importMessage = result.message
            }
        } catch {
            if !silent {
                importMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Regroupement par mois

    private struct MonthGroup {
        let month: Date
        let sessions: [SkiSession]

        var title: String {
            month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR"))).capitalized
        }
    }

    private var groupedByMonth: [MonthGroup] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: sessions) { session in
            calendar.date(from: calendar.dateComponents([.year, .month], from: session.startDate)) ?? session.startDate
        }
        return groups
            .map { MonthGroup(month: $0.key, sessions: $0.value.sorted { $0.startDate > $1.startDate }) }
            .sorted { $0.month > $1.month }
    }
}

private extension View {
    func listRowStyle() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}

struct SessionRow: View {
    let session: SkiSession

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(session.startDate.formatted(.dateTime.day()))
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                Text(session.startDate.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "fr_FR"))).uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.ice)
            }
            .frame(width: 52, height: 58)
            .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(session.title)
                        .font(.headline)
                        .lineLimit(1)
                    Image(systemName: session.source.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    InlineStat(value: "\(session.runCount)", unit: "desc.", symbol: "figure.skiing.downhill", color: Theme.ice)
                    InlineStat(value: Format.speed(session.maxSpeed), unit: "km/h", symbol: "gauge.with.dots.needle.67percent", color: Theme.speed)
                    InlineStat(value: Format.meters(session.verticalDrop), unit: "m", symbol: "arrow.down.right", color: Theme.vertical)
                }
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12)
    }
}

/// Totaux de la saison en cours (de septembre à août).
struct SeasonSummaryCard: View {
    let sessions: [SkiSession]

    private var seasonStart: Date {
        let calendar = Calendar.current
        let now = Date.now
        let year = calendar.component(.year, from: now)
        let startYear = calendar.component(.month, from: now) >= 9 ? year : year - 1
        return calendar.date(from: DateComponents(year: startYear, month: 9, day: 1)) ?? now
    }

    private var seasonSessions: [SkiSession] { sessions.filter { $0.startDate >= seasonStart } }

    private var seasonTitle: String {
        let year = Calendar.current.component(.year, from: seasonStart)
        return "Saison \(year)-\(String(year + 1).suffix(2))"
    }

    var body: some View {
        let season = seasonSessions
        let days = Set(season.map { Calendar.current.startOfDay(for: $0.startDate) }).count
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(seasonTitle)
                    .font(.title3.weight(.bold))
                Spacer()
                Text("\(days) jour\(days > 1 ? "s" : "")")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.15), in: Capsule())
            }
            HStack(alignment: .top) {
                summaryValue("\(season.reduce(0) { $0 + $1.runCount })", "descentes")
                summaryValue(Format.kilometers(season.reduce(0) { $0 + $1.verticalDrop }), "km de dénivelé")
                summaryValue(Format.speed(season.map(\.maxSpeed).max() ?? 0), "km/h max")
            }
        }
        .padding(18)
        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .foregroundStyle(.white)
    }

    private func summaryValue(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption.weight(.medium))
                .opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
