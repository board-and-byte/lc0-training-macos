import Charts
import SwiftUI

struct TrainingCalendarView: View {
    let data: TrainingCalendar
    let hasServerData: Bool
    let width: CGFloat

    private static let weekdayLabels = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let dateFormat = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).year()
        .locale(dashboardLocale)
    private static let monthFormat = Date.FormatStyle.dateTime.month(.abbreviated)
        .locale(dashboardLocale)
    private let spacing: CGFloat = 5
    private let weekdayWidth: CGFloat = 30

    private var cellWidth: CGFloat {
        let available = width - 30 - 200 - weekdayWidth - spacing * CGFloat(data.weeks.count)
        return min(54, max(15, available / CGFloat(data.weeks.count)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Training Calendar")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: 17) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(hasServerData ? data.confirmedTotal.formatted(.number.locale(dashboardLocale)) : "—")
                        .font(.system(size: 37, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.linearGradient(colors: [Color(red: 0.53, green: 0.79, blue: 1), mint],
                                                         startPoint: .leading, endPoint: .trailing))
                    Text("Confirmed Games")
                        .font(.subheadline.weight(.medium))
                    Text(hasServerData ? "\(TrainingCalendar.weekCount) calendar weeks" : "Waiting for server data")
                        .font(.caption)
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                VStack(alignment: .trailing, spacing: spacing) {
                    monthLabels
                    ForEach(Self.weekdayLabels.indices, id: \.self) { weekday in
                        HStack(spacing: spacing) {
                            Text(Self.weekdayLabels[weekday])
                                .frame(width: weekdayWidth, alignment: .leading)
                                .accessibilityHidden(true)
                            ForEach(data.weeks.indices, id: \.self) { index in
                                dayCell(data.weeks[index][weekday])
                            }
                        }
                    }
                    if data.busiestDay > 0 { legend }
                }
                .font(.caption2)
                .foregroundStyle(muted)
            }
        }
        .accessibilityIdentifier("training-calendar")
    }

    private var monthLabels: some View {
        HStack(spacing: spacing) {
            Color.clear.frame(width: weekdayWidth, height: 12)
            ForEach(data.weeks.indices, id: \.self) { index in
                let days = data.weeks[index].compactMap { $0?.day }
                let month = days.first { Calendar.current.component(.day, from: $0) == 1 }
                    ?? (index == 0 ? days.first : nil)
                Text(month?.formatted(Self.monthFormat) ?? "")
                    .fixedSize()
                    .frame(width: cellWidth, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func dayCell(_ day: DayCount?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        if let day {
            let label = day.day.formatted(Self.dateFormat)
            let value = hasServerData
                ? (day.count == 1 ? "1 saved confirmation" : "\(day.count.formatted(.number.locale(dashboardLocale))) saved confirmations")
                : "Waiting for server data"
            shape.fill(cellColor(Double(day.count) / Double(max(1, data.busiestDay))))
                .overlay {
                    shape.strokeBorder(day.day == data.today ? ink.opacity(0.76) : panelStroke)
                }
                .frame(width: cellWidth, height: 16)
                .help("\(label) · \(value)")
                .accessibilityLabel(label)
                .accessibilityValue(value)
        } else {
            shape.strokeBorder(panelStroke.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                .frame(width: cellWidth, height: 16)
                .accessibilityHidden(true)
        }
    }

    private var legend: some View {
        HStack(spacing: 5) {
            Text("Games per day")
                .padding(.trailing, 4)
            Text("0")
            ForEach(0...5, id: \.self) { step in
                RoundedRectangle(cornerRadius: 2)
                    .fill(cellColor(Double(step) / 5))
                    .frame(width: 13, height: 8)
            }
            Text(data.busiestDay.formatted(.number.locale(dashboardLocale)))
        }
        .monospacedDigit()
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    private func cellColor(_ fraction: Double) -> Color {
        guard fraction > 0 else { return Color(red: 0.09, green: 0.15, blue: 0.15) }
        return Color(red: 0.20 + 0.39 * fraction,
                     green: 0.47 + 0.40 * fraction,
                     blue: 0.78 - 0.08 * fraction)
    }
}

struct SessionTempoView: View {
    let tempo: SessionTempo

    private var minutes: ClosedRange<Double> { 0...(max(60, tempo.elapsed) / 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Session Pace")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            chartLabel("Games per 15 minutes", color: Color(red: 0.52, green: 0.77, blue: 0.98))
            gamesChart
            chartLabel("Time per game", color: mint)
            if tempo.durations.isEmpty {
                Text("No durations recorded for these games.")
                    .font(.caption)
                    .foregroundStyle(muted)
            } else {
                durationChart
            }
            Text("Since session start")
                .font(.caption2)
                .foregroundStyle(muted)
                .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("session-tempo")
    }

    private func chartLabel(_ label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(label).font(.caption).foregroundStyle(muted)
        }
    }

    private var gamesChart: some View {
        let peak = tempo.buckets.map(\.count).max() ?? 0
        let limit = max(2, peak + 1)
        let tickStep = max(1, Int(ceil(Double(peak) / 3)))
        let ticks = Array(stride(from: 0, through: limit, by: tickStep))
        return Chart(tempo.buckets) { bucket in
            RectangleMark(xStart: .value("Interval start", bucket.start / 60),
                          xEnd: .value("Interval end", bucket.end / 60),
                          yStart: .value("Games", 0), yEnd: .value("Games", bucket.count))
                .cornerRadius(3)
                .foregroundStyle(.linearGradient(colors: [Color(red: 0.22, green: 0.45, blue: 0.71), mint],
                                                 startPoint: .bottom, endPoint: .top))
                .accessibilityLabel("\(timeLabel(bucket.start)) to \(timeLabel(bucket.end))")
                .accessibilityValue(bucket.count == 1 ? "1 game" : "\(bucket.count.formatted(.number.locale(dashboardLocale))) games")
        }
        .chartXScale(domain: minutes, range: .plotDimension(startPadding: 4, endPadding: 12))
        .chartYScale(domain: 0...limit)
        .chartXAxis {
            if tempo.durations.isEmpty { timeAxis }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: ticks) { value in
                AxisGridLine().foregroundStyle(panelStroke)
                AxisValueLabel {
                    if let count = value.as(Int.self) { axisLabel(count.formatted(.number.locale(dashboardLocale))) }
                }
            }
        }
        .frame(height: 89)
        .accessibilityLabel("Games completed in 15-minute intervals")
        .accessibilityIdentifier("session-tempo-games")
    }

    private var durationChart: some View {
        let longest = tempo.durations.map(\.duration).max() ?? 0
        return Chart(tempo.durations) { point in
            PointMark(x: .value("Since session start", point.finishedAfter / 60),
                      y: .value("Duration in minutes", point.duration / 60))
                .foregroundStyle(mint)
                .symbolSize(30)
                .accessibilityLabel("Completed after \(timeLabel(point.finishedAfter))")
                .accessibilityValue(timeLabel(point.duration))
        }
        .chartXScale(domain: minutes, range: .plotDimension(startPadding: 4, endPadding: 12))
        .chartYScale(domain: 0...max(1, longest * 1.12 / 60))
        .chartXAxis { timeAxis }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(panelStroke)
                AxisValueLabel {
                    if let minutes = value.as(Double.self) { axisLabel(timeLabel(minutes * 60)) }
                }
            }
        }
        .frame(height: 108)
        .accessibilityLabel("Duration of each completed game")
        .accessibilityIdentifier("session-tempo-duration")
    }

    private var timeAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 5)) { value in
            AxisGridLine().foregroundStyle(panelStroke.opacity(0.7))
            AxisValueLabel {
                if let minutes = value.as(Double.self) {
                    Text(timeLabel(minutes * 60)).font(.caption2).foregroundStyle(muted)
                }
            }
        }
    }

    private func axisLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(muted)
            .frame(width: 40, alignment: .trailing)
    }

    private func timeLabel(_ seconds: TimeInterval) -> String {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).locale(dashboardLocale)
        if seconds >= 3600 { return "\((seconds / 3600).formatted(format)) h" }
        if seconds >= 60 || seconds == 0 { return "\((seconds / 60).formatted(format)) min" }
        return "\(seconds.rounded().formatted(.number.locale(dashboardLocale))) s"
    }
}
