import SwiftData
import SwiftUI

struct RecordView: View {
    @Environment(SessionRecorder.self) private var recorder
    @State private var savedSession: SkiSession?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                if recorder.isActive {
                    LiveSessionView(onFinished: { savedSession = $0 })
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    IdleView()
                        .transition(.opacity)
                }
                if recorder.isSaving {
                    savingOverlay
                }
            }
            .animation(.spring(duration: 0.4), value: recorder.isActive)
            .navigationDestination(item: $savedSession) { session in
                SessionDetailView(session: session)
            }
        }
    }

    private var savingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large)
            Text("Enregistrement de la séance…")
                .font(.subheadline.weight(.semibold))
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Avant la séance

private struct IdleView: View {
    @Environment(SessionRecorder.self) private var recorder
    @Environment(\.openURL) private var openURL
    @Query(SkiSession.summaries(limit: 1)) private var sessions: [SkiSession]
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR"))).capitalized)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Prêt à skier ?")
                        .font(.largeTitle.weight(.bold))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                startButton

                if recorder.locationDenied {
                    locationWarning
                }

                tips

                if let last = sessions.first {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title: "Dernière séance")
                        NavigationLink(value: last) {
                            SessionRow(session: last)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .navigationDestination(for: SkiSession.self) { SessionDetailView(session: $0) }
        .onAppear { pulse = true }
    }

    private var startButton: some View {
        Button {
            recorder.start()
        } label: {
            ZStack {
                Circle()
                    .stroke(Theme.ice.opacity(0.25), lineWidth: 2)
                    .frame(width: 250, height: 250)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                    .opacity(pulse ? 0 : 1)
                    .animation(.easeOut(duration: 2).repeatForever(autoreverses: false), value: pulse)

                Circle()
                    .fill(Theme.accentGradient)
                    .frame(width: 210, height: 210)
                    .shadow(color: Theme.ice.opacity(0.45), radius: 30)

                VStack(spacing: 8) {
                    Image(systemName: "figure.skiing.downhill")
                        .font(.system(size: 54, weight: .semibold))
                    Text("Démarrer")
                        .font(.title2.weight(.bold))
                }
                .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .heavy), trigger: recorder.isActive)
        .accessibilityLabel("Démarrer la séance")
    }

    private var locationWarning: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "location.slash.fill")
                .foregroundStyle(Theme.danger)
            VStack(alignment: .leading, spacing: 6) {
                Text("Localisation désactivée")
                    .font(.headline)
                Text("SkiTrack a besoin de ta position pour compter tes descentes et mesurer ta vitesse.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Ouvrir les réglages") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 12) {
            tip("lock.iphone", "Tu peux verrouiller ton iPhone : le suivi continue et s'affiche sur l'écran verrouillé.")
            tip("applewatch", "Tu skies avec l'Apple Watch ? Lance aussi SkiTrack sur la montre (ou une séance Ski de l'app Exercice) : elle sera fusionnée avec celle-ci.")
        }
        .card()
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ice)
                .frame(width: 24)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
