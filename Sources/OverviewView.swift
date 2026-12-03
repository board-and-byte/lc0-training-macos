import Charts
import SwiftUI

private let localColor = Color(red: 0.49, green: 0.80, blue: 0.97)
private let rateColor = Color(red: 0.73, green: 0.77, blue: 0.98)
private let localBars = LinearGradient(colors: [Color(red: 0.18, green: 0.47, blue: 0.65), localColor],
                                       startPoint: .bottom, endPoint: .top)
private let confirmedBars = LinearGradient(colors: [Color(red: 0.18, green: 0.53, blue: 0.42), mint],
                                           startPoint: .bottom, endPoint: .top)

struct OverviewView: View {
    private enum Period: Int, CaseIterable {
        case week = 7
        case month = 30
    }

    @ObservedObject var model: TrainingModel
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("overviewPeriodDays") private var period: Period = .week

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let date = max(context.date, Date())
            VStack(alignment: .leading, spacing: 16) {
                today(at: date)
                if width >= 850 {
                    HStack(alignment: .top, spacing: 16) {
                        activity(at: date)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        logoPanel
                            .frame(width: min(width * 0.42, 595))
                    }
                } else {
                    VStack(spacing: 16) {
                        activity(at: date)
                        logoPanel
                    }
                }
                TrainingCalendarView(data: TrainingCalendar(history: model.history, through: date),
                                     hasServerData: model.history.lastSync != nil || !model.history.confirmed.isEmpty,
                                     width: width)
                    .overviewPanel(accent: localColor)
                runHistory(at: date)
                if let problem = model.storageProblem {
                    Label(problem, systemImage: "externaldrive.badge.exclamationmark")
                        .font(.caption).foregroundStyle(muted)
                }
            }
        }
    }

    private func today(at date: Date) -> some View {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                heading("Today")
                Spacer()
                Text(date.formatted(.dateTime.day().month(.wide).locale(dashboardLocale)))
                    .font(.subheadline)
                    .foregroundStyle(muted)
            }
            HStack(spacing: 10) {
                OverviewMetric(symbol: "cpu", tint: localColor, title: "Computed Locally",
                               value: model.history.computed(on: date).formatted(.number.locale(dashboardLocale)),
                               detail: "Yesterday \(model.history.computed(on: yesterday).formatted(.number.locale(dashboardLocale)))")
                confirmationMetric(at: date)
                let run = model.history.trainingRuns.last
                let isCurrent = run?.id == model.activeRunID && model.activeRunID != nil
                let elapsed = run?.elapsed(through: isCurrent ? date : run?.lastRecordedAt ?? date) ?? 0
                let games = run?.games.count ?? 0
                let rate = elapsed > 0 && games > 0
                    ? (Double(games) * 3600 / elapsed).formatted(.number.precision(.fractionLength(1)).locale(dashboardLocale)) : "—"
                OverviewMetric(symbol: "speedometer", tint: rateColor, title: "Games per Hour",
                               value: rate, detail: isCurrent ? "Current session" : "Last session")
            }
        }
    }

    private func confirmationMetric(at date: Date) -> some View {
        let confirmed = model.history.lastSync.map { _ in model.history.confirmed(on: date).formatted(.number.locale(dashboardLocale)) } ?? "—"
        let detail = model.history.latestConfirmation.map { timestamp in
            Calendar.current.isDate(timestamp, inSameDayAs: date)
                ? "Last at \(timestamp.formatted(.dateTime.hour().minute().locale(dashboardLocale)))"
                : "Last on \(timestamp.formatted(.dateTime.day().month(.abbreviated).locale(dashboardLocale)))"
        } ?? "Leela training"
        return OverviewMetric(symbol: "checkmark.seal.fill", tint: mint, title: "Server Confirmed",
                              value: confirmed, detail: detail)
            .accessibilityIdentifier("confirmed-metric")
            .phaseAnimator([0, 1, 2], trigger: model.confirmationEvent) { card, phase in
                let glow = phase == 1 && !reduceMotion
                card.overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(mint.opacity(glow ? 0.08 : 0))
                        .allowsHitTesting(false)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(mint.opacity(glow ? 0.8 : 0), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
                .shadow(color: mint.opacity(glow ? 0.28 : 0), radius: 10)
            } animation: { phase in
                reduceMotion ? nil : .easeOut(duration: phase == 1 ? 0.24 : 0.85)
            }
    }

    private func activity(at date: Date) -> some View {
        let days = model.history.recentDays(upTo: date, count: period.rawValue)
        let totals = ActivityTotals(days: days)
        let interval = period == .week ? 1 : 5
        let ticks = days.enumerated().compactMap { index, day in
            index.isMultiple(of: interval) || index == days.count - 1 ? day.day : nil
        }
        let maximum = max(4, (days.map { max($0.count, $0.computed) }.max() ?? 0) + 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                heading("Training Activity")
                Spacer(minLength: 0)
                Picker("Time period", selection: $period) {
                    ForEach(Period.allCases, id: \.self) { period in
                        Text("\(period.rawValue) days").tag(period)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 124)
                .accessibilityIdentifier("overview-period")

                Button { model.refresh() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 12, height: 12)
                }
                .buttonStyle(DashboardButton())
                .disabled(model.refreshing)
                .help("Refresh server statistics")
                .accessibilityLabel("Refresh server statistics")
            }

            HStack(spacing: 12) {
                activityValue("Computed Locally", totals.computed.formatted(.number.locale(dashboardLocale)), color: localColor)
                activityValue("Server Confirmed",
                              model.history.lastSync == nil ? "—" : totals.confirmed.formatted(.number.locale(dashboardLocale)), color: mint)
                activityValue("Active Days", "\(totals.activeDays.formatted(.number.locale(dashboardLocale))) / \(period.rawValue)")
                    .help("Days with at least one locally computed or server-confirmed game")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(canvas.opacity(0.54), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("activity-period-totals")

            Chart(days) { day in
                BarMark(x: .value("Day", day.day, unit: .day), y: .value("Games", day.computed))
                    .position(by: .value("Source", "Computed Locally"))
                    .foregroundStyle(localBars)
                    .cornerRadius(3)
                    .accessibilityLabel("Computed locally on \(day.day.formatted(.dateTime.day().month().locale(dashboardLocale)))")
                    .accessibilityValue(day.computed.formatted(.number.locale(dashboardLocale)))
                BarMark(x: .value("Day", day.day, unit: .day), y: .value("Games", day.count))
                    .position(by: .value("Source", "Server Confirmed"))
                    .foregroundStyle(confirmedBars)
                    .cornerRadius(3)
                    .accessibilityLabel("Server confirmed on \(day.day.formatted(.dateTime.day().month().locale(dashboardLocale)))")
                    .accessibilityValue(day.count.formatted(.number.locale(dashboardLocale)))
            }
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: ticks) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day().locale(dashboardLocale)).foregroundStyle(muted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
                    AxisGridLine().foregroundStyle(panelStroke)
                    AxisValueLabel(format: IntegerFormatStyle<Int>.number.locale(dashboardLocale)).foregroundStyle(muted)
                }
            }
            .chartYScale(domain: 0...maximum)
            .frame(height: 159)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.42), value: days)
            .accessibilityIdentifier("daily-training-chart")
            .overlay {
                if totals.activeDays == 0, !model.refreshing {
                    Text("No games recorded for this period.")
                        .font(.caption).foregroundStyle(muted)
                        .padding(7).background(surface, in: .rect(cornerRadius: 5))
                }
            }

            if let issue = model.statisticsProblem {
                Label(issue, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(muted)
            } else if model.refreshing {
                Text("Refreshing server statistics…").font(.caption).foregroundStyle(muted)
            } else if let sync = model.history.lastSync {
                Label("Last synced \(sync.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(dashboardLocale)))",
                      systemImage: "arrow.trianglehead.clockwise")
                    .font(.caption).foregroundStyle(muted)
            }
        }
        .overviewPanel(accent: localColor)
    }

    private var logoPanel: some View {
        let panelWidth = width >= 850 ? min(width * 0.42, 595) : width
        return VStack(alignment: .leading, spacing: 10) {
            TrainingLogo(running: model.phase == .running, confirmationEvent: model.confirmationEvent)
                .frame(height: min(304, panelWidth * 9 / 16))
            if let game = model.history.lastGame, let result = game.result {
                HStack(spacing: 9) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.title3).foregroundStyle(mint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        heading("Last Game")
                        Text("\(result.title) · \(game.moves.count.formatted(.number.locale(dashboardLocale))) half-moves")
                            .font(.caption).foregroundStyle(muted)
                    }
                    Spacer(minLength: 0)
                    Button("View") { model.reviewLastGame() }
                        .buttonStyle(DashboardButton())
                        .accessibilityLabel("View the last game")
                        .accessibilityIdentifier("overview-review-last-game")
                }
                .overviewPanel(padding: 11, accent: mint, intensity: 0.09)
            }
        }
    }

    private func runHistory(at date: Date) -> some View {
        let runs = model.history.trainingRuns
        let run = runs.first(where: { $0.id == model.overviewRunID }) ?? runs.last
        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                heading("Session History")
                Spacer()
                if let run {
                    Picker("Session", selection: Binding(
                        get: { model.overviewRunID ?? run.id },
                        set: { model.overviewRunID = $0 }
                    )) {
                        ForEach(runs.reversed()) { item in
                            Text(item.startedAt.formatted(.dateTime.day().month().year().hour().minute().second().locale(dashboardLocale)))
                                .tag(item.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .accessibilityIdentifier("overview-session-picker")
                }
            }
            if let run {
                runDetails(run, at: date)
            } else {
                Label("Game and timing details will appear after your first session.",
                      systemImage: "clock")
                    .font(.subheadline).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .overviewPanel(accent: mint)
        .accessibilityIdentifier("overview-session-panel")
    }

    private func runDetails(_ run: TrainingRun, at date: Date) -> some View {
        let active = model.activeRunID == run.id
        let state = active ? "Running" : run.endedAt == nil ? "Interrupted" : "Ended"
        let statistics = RunStatistics(games: run.games)
        let chartEnd = active ? date : run.endedAt ?? run.lastRecordedAt
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(state, systemImage: "circle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(active ? mint : muted)
                if let count = run.parallelGames {
                    Text("\(count.formatted(.number.locale(dashboardLocale))) parallel").font(.caption).foregroundStyle(muted)
                        .accessibilityLabel(count == 1 ? "1 game at a time" : "\(count.formatted(.number.locale(dashboardLocale))) parallel games")
                }
                Spacer()
                if let end = run.endedAt {
                    Text("Ended at \(end.formatted(.dateTime.hour().minute().locale(dashboardLocale)))").font(.caption).foregroundStyle(muted)
                }
            }
            HStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: active ? 1 : 60)) { context in
                    runValue("Elapsed Time", duration(run.elapsed(through: active ? context.date : run.lastRecordedAt)))
                        .accessibilityIdentifier("elapsed-training")
                }
                runValue("Games", run.games.count.formatted(.number.locale(dashboardLocale)))
                runValue("Median Game Time", run.medianGameDuration.map(duration) ?? "—")
                runValue("Avg. Half-moves", statistics.averagePlies?.formatted(.number.precision(.fractionLength(1)).locale(dashboardLocale)) ?? "—")
            }

            if run.games.isEmpty {
                Text(active ? "The timeline starts with the first completed game." : "No games completed in this session.")
                    .font(.caption).foregroundStyle(muted)
            } else {
                if width >= 850, statistics.completedGames > 0 {
                    HStack(alignment: .top, spacing: 16) {
                        runChart(run, through: chartEnd)
                            .frame(maxWidth: .infinity)
                        outcomeBreakdown(statistics)
                            .frame(width: min(340, width * 0.34))
                    }
                } else {
                    runChart(run, through: chartEnd)
                    if statistics.completedGames > 0 { outcomeBreakdown(statistics) }
                }
                if statistics.completedGames > 0 {
                    SessionTempoView(tempo: SessionTempo(run: run, through: chartEnd))
                        .overviewPanel(padding: 12, accent: localColor, intensity: 0.12)
                }
                recentGames(run)
            }
        }
    }

    private struct Outcome: Identifiable {
        let id: LiveGameResult
        let title: String
        let color: Color
    }

    private func outcomeBreakdown(_ statistics: RunStatistics) -> some View {
        let outcomes = [
            Outcome(id: .whiteWon, title: "White", color: Color(red: 0.91, green: 0.93, blue: 0.82)),
            Outcome(id: .draw, title: "Draw", color: mint),
            Outcome(id: .blackWon, title: "Black", color: rateColor)
        ]
        let total = Double(statistics.completedGames)
        return VStack(alignment: .leading, spacing: 9) {
            heading("Game Results")
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(outcomes) { outcome in
                        let portion = Double(statistics.results[outcome.id, default: 0]) / total
                        if portion > 0 {
                            Rectangle()
                                .fill(.linearGradient(colors: [outcome.color.opacity(0.57), outcome.color],
                                                      startPoint: .bottom, endPoint: .top))
                                .frame(width: geometry.size.width * portion)
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            .accessibilityHidden(true)

            HStack(spacing: 8) {
                ForEach(outcomes) { outcome in
                    let count = statistics.results[outcome.id, default: 0]
                    let percentage = (Double(count) / total).formatted(.percent.precision(.fractionLength(0)).locale(dashboardLocale))
                    activityValue(outcome.title, "\(count.formatted(.number.locale(dashboardLocale))) · \(percentage)", color: outcome.color)
                }
            }
        }
        .overviewPanel(padding: 12, accent: mint, intensity: 0.12)
        .accessibilityIdentifier("run-outcome-breakdown")
    }

    private func runChart(_ run: TrainingRun, through date: Date) -> some View {
        let times = [run.startedAt] + run.games.map(\.completedAt)
        let end = max(date, times.max() ?? run.startedAt).addingTimeInterval(1)
        return Chart {
            ForEach(times.indices, id: \.self) { index in
                let time = times[index]
                AreaMark(x: .value("Time", time), y: .value("Completed Games", index))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(.linearGradient(colors: [mint.opacity(0.32), mint.opacity(0.04)],
                                                     startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", time), y: .value("Completed Games", index))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(mint)
                if index > 0 {
                    PointMark(x: .value("Time", time), y: .value("Completed Games", index))
                        .foregroundStyle(mint)
                        .symbolSize(29)
                        .accessibilityLabel("Game \(index.formatted(.number.locale(dashboardLocale)))")
                        .accessibilityValue(time.formatted(.dateTime.hour().minute().second().locale(dashboardLocale)))
                }
            }
        }
        .chartXScale(domain: run.startedAt...end)
        .chartYScale(domain: 0...max(3, run.games.count + 1))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.hour().minute().locale(dashboardLocale)).foregroundStyle(muted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                AxisGridLine().foregroundStyle(panelStroke)
                AxisValueLabel(format: IntegerFormatStyle<Int>.number.locale(dashboardLocale)).foregroundStyle(muted)
            }
        }
        .frame(height: 112)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: times)
        .accessibilityIdentifier("session-timeline-chart")
    }

    private func recentGames(_ run: TrainingRun) -> some View {
        VStack(spacing: 6) {
            gameRow("Time", "Result", "Half-moves", "Duration")
                .foregroundStyle(muted)
            ForEach(run.games.suffix(4).reversed()) { game in
                gameRow(game.completedAt.formatted(.dateTime.hour().minute().second().locale(dashboardLocale)), game.result.title,
                        game.plies.formatted(.number.locale(dashboardLocale)), game.duration.map(duration) ?? "—")
            }
        }
        .font(.caption)
        .monospacedDigit()
        .accessibilityIdentifier("recent-session-games")
    }

    private func gameRow(_ time: String, _ result: String, _ plies: String, _ duration: String) -> some View {
        HStack(spacing: 9) {
            Text(time).frame(width: 99, alignment: .leading)
            Text(result).frame(maxWidth: .infinity, alignment: .leading)
            Text(plies).frame(width: 73, alignment: .trailing)
            Text(duration).frame(width: 82, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private func activityValue(_ label: String, _ value: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if let color { Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true) }
                Text(label).font(.caption).foregroundStyle(muted)
            }
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: value)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func runValue(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(muted)
            Text(value).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func duration(_ elapsed: TimeInterval) -> String {
        let seconds = Int(max(0, elapsed))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
}

private struct OverviewMetric: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: value)
            Text(detail).font(.caption2).foregroundStyle(muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.78)
        .overviewPanel(padding: 14, accent: tint, intensity: 0.30)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func overviewPanel(padding: CGFloat = 15, accent: Color, intensity: Double = 0.14) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14)
                shape.fill(surface)
                    .overlay {
                        shape.fill(.linearGradient(stops: [
                            .init(color: accent.opacity(intensity), location: 0),
                            .init(color: accent.opacity(intensity * 0.38), location: 0.52),
                            .init(color: .clear, location: 1)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.linearGradient(colors: [accent.opacity(intensity * 1.65), panelStroke, panelStroke],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
    }
}
