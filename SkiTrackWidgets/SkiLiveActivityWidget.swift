import ActivityKit
import SwiftUI
import WidgetKit

struct SkiLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .activityBackgroundTint(Theme.background.opacity(0.9))
                .activitySystemActionForegroundColor(Theme.ice)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(state.phase.label, systemImage: state.phase.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.ice)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(Format.number(state.speedKmh))
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                            Text("km/h")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        TimerText(state: state)
                            .font(.headline.monospacedDigit())
                        Text("\(state.runCount) descente\(state.runCount > 1 ? "s" : "")")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        MiniStat(value: Format.number(state.maxSpeedKmh, decimals: 1), unit: "km/h max", color: Theme.speed)
                        MiniStat(value: Format.meters(state.verticalDrop), unit: "m D-", color: Theme.vertical)
                        MiniStat(value: Format.kilometers(state.skiDistance), unit: "km", color: Theme.distance)
                    }
                    .padding(.top, 6)
                }
            } compactLeading: {
                Image(systemName: state.phase.symbol)
                    .foregroundStyle(Theme.ice)
            } compactTrailing: {
                Text("\(state.runCount)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.ice)
            } minimal: {
                Text("\(state.runCount)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.ice)
            }
            .keylineTint(Theme.ice)
        }
    }
}

private struct LockScreenView: View {
    let state: SkiActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label(state.phase.label, systemImage: state.phase.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.isPaused ? Theme.altitude : Theme.ice)
                Spacer()
                TimerText(state: state)
                    .font(.system(.title3, design: .rounded, weight: .bold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(Format.number(state.speedKmh))
                            .font(.system(size: 44, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                        Text("km/h")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(state.runCount)")
                        .font(.system(size: 44, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ice)
                    Text(state.runCount > 1 ? "descentes" : "descente")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                MiniStat(value: Format.number(state.maxSpeedKmh, decimals: 1), unit: "km/h max", color: Theme.speed)
                MiniStat(value: Format.meters(state.verticalDrop), unit: "m D-", color: Theme.vertical)
                MiniStat(value: Format.kilometers(state.skiDistance), unit: "km", color: Theme.distance)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

/// Chrono animé par le système (aucune mise à jour nécessaire), figé en pause.
private struct TimerText: View {
    let state: SkiActivityAttributes.ContentState

    var body: some View {
        if state.isPaused {
            Text(Format.clock(state.elapsed))
        } else {
            Text(timerInterval: state.timerStart...Date.distantFuture, countsDown: false)
        }
    }
}

private struct MiniStat: View {
    let value: String
    let unit: String
    let color: Color

    var body: some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
