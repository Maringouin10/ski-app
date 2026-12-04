import ActivityKit
import Foundation

/// Démarre, met à jour et termine la Live Activity de la séance.
@MainActor
final class LiveActivityController {
    private var activity: Activity<SkiActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastState: SkiActivityAttributes.ContentState?

    func start(startDate: Date, state: SkiActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(
                attributes: SkiActivityAttributes(startDate: startDate),
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
            lastState = state
            lastUpdate = .now
        } catch {
            activity = nil
        }
    }

    /// Les mises à jour sont limitées (le système les rationne) : immédiate pour
    /// un changement visible (nouvelle descente, pause, phase), sinon toutes les 5 s.
    func update(_ state: SkiActivityAttributes.ContentState, force: Bool = false) {
        guard let activity else { return }
        let sinceLast = Date.now.timeIntervalSince(lastUpdate)
        let significant = lastState?.runCount != state.runCount
            || lastState?.isPaused != state.isPaused
            || lastState?.phase != state.phase
        guard force || (significant && sinceLast >= 1) || sinceLast >= 5 else { return }
        lastUpdate = .now
        lastState = state
        Task {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func end(_ state: SkiActivityAttributes.ContentState) {
        guard let activity else { return }
        self.activity = nil
        Task {
            await activity.end(
                ActivityContent(state: state, staleDate: nil),
                dismissalPolicy: .after(.now.addingTimeInterval(15 * 60))
            )
        }
    }

    /// Termine les activités restées ouvertes si l'app a été tuée pendant une séance.
    static func endOrphanedActivities() async {
        for activity in Activity<SkiActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
