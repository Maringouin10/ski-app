import Charts
import SkiCore
import SwiftUI

/// Point de graphique (sous-échantillonné).
struct ChartSample: Identifiable {
    let id: Int
    let date: Date
    let altitude: Double
    let speedKmh: Double
}

extension TrackAnalysis {
    func chartSamples(from start: Int = 0, to end: Int? = nil, maxCount: Int = 300) -> [ChartSample] {
        guard !points.isEmpty else { return [] }
        let last = min(end ?? points.count - 1, points.count - 1)
        guard start <= last else { return [] }
        let step = max(1, (last - start + 1) / maxCount)
        return stride(from: start, through: last, by: step).map { i in
            // Vitesse max sur la fenêtre, pour ne pas lisser les pointes.
            let window = speeds[i..<min(i + step, last + 1)]
            return ChartSample(
                id: i,
                date: points[i].timestamp,
                altitude: smoothedAltitudes[i],
                speedKmh: Format.kmh(window.max() ?? speeds[i])
            )
        }
    }
}

struct AltitudeChart: View {
    let samples: [ChartSample]

    private var domain: ClosedRange<Double> {
        let values = samples.map(\.altitude)
        let low = (values.min() ?? 0) - 30
        let high = (values.max() ?? 100) + 30
        return low...max(high, low + 1)
    }

    var body: some View {
        Chart(samples) { sample in
            AreaMark(
                x: .value("Heure", sample.date),
                yStart: .value("Base", domain.lowerBound),
                yEnd: .value("Altitude", sample.altitude)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [Theme.vertical.opacity(0.55), Theme.vertical.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .interpolationMethod(.catmullRom)

            LineMark(x: .value("Heure", sample.date), y: .value("Altitude", sample.altitude))
                .foregroundStyle(Theme.vertical)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .interpolationMethod(.catmullRom)
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel {
                    if let altitude = value.as(Double.self) {
                        Text("\(Format.meters(altitude)) m")
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
    }
}

struct SpeedChart: View {
    let samples: [ChartSample]

    private var maxSample: ChartSample? { samples.max { $0.speedKmh < $1.speedKmh } }

    var body: some View {
        Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("Heure", sample.date), y: .value("Vitesse", sample.speedKmh))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Theme.speed.opacity(0.45), Theme.speed.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                LineMark(x: .value("Heure", sample.date), y: .value("Vitesse", sample.speedKmh))
                    .foregroundStyle(Theme.speed)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            if let top = maxSample {
                PointMark(x: .value("Heure", top.date), y: .value("Vitesse", top.speedKmh))
                    .foregroundStyle(.white)
                    .symbolSize(40)
                    .annotation(position: .top, alignment: .center) {
                        Text("\(Format.number(top.speedKmh, decimals: 1)) km/h")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.speed, in: Capsule())
                    }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(.white.opacity(0.08))
                AxisValueLabel {
                    if let speed = value.as(Double.self) {
                        Text("\(Format.number(speed))")
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
    }
}
