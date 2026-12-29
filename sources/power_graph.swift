import Charts
import SwiftUI

struct PowerGraph: View {
    let samples: [Sample]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Watts into battery").menuNote()
            Chart {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .lineStyle(.init(lineWidth: 1))
                ForEach(samples) { sample in
                    LineMark(
                        x: .value("Time", sample.date),
                        y: .value("Watts", sample.watts),
                        series: .value("Segment", sample.segment)
                    )
                    .foregroundStyle(.green)
                    .lineStyle(.init(lineWidth: 2))
                }
                if let last = samples.last {
                    PointMark(x: .value("Time", last.date), y: .value("Watts", last.watts))
                        .foregroundStyle(.green)
                        .symbolSize(36)
                }
            }
            .chartXScale(domain: times)
            .chartYScale(domain: watts)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 100)
            .accessibilityLabel("Graph of watts into the battery over time")
        }
    }

    // At least the last five minutes.
    private var times: ClosedRange<Date> {
        let end = max(samples.last?.date ?? .now, .now)
        let start = min(samples.first?.date ?? end, end.addingTimeInterval(-300))
        return start...end
    }

    private var watts: ClosedRange<Double> {
        let lowest = min(0, samples.map(\.watts).min() ?? 0)
        let highest = max(10, samples.map(\.watts).max() ?? 0)
        return (lowest * 1.15)...(highest * 1.15)
    }
}
