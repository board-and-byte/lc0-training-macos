import Charts
import Combine
import SwiftUI

@MainActor
final class SystemMonitor: ObservableObject {
    private let sampler = SystemSampler()
    @Published private(set) var readings: [SystemReading] = []

    func watch() async {
        await sampler.resetCPU()
        while !Task.isCancelled {
            let reading = await sampler.read()
            guard !Task.isCancelled else { return }
            let cutoff = reading.time.addingTimeInterval(-120)
            if let last = readings.last, !(0...8).contains(reading.time.timeIntervalSince(last.time)) {
                readings = [reading]
            } else {
                readings = readings.filter { $0.time >= cutoff } + [reading]
            }
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
        }
    }
}

struct SystemMonitorView: View {
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let blue = Color(red: 0.51, green: 0.79, blue: 0.99)
    private let lavender = Color(red: 0.75, green: 0.76, blue: 0.98)
    private let amber = Color(red: 0.99, green: 0.77, blue: 0.47)
    private let numberFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))
        .locale(dashboardLocale)
    private let timeFormat = Date.FormatStyle.dateTime.hour().minute().second()
        .locale(dashboardLocale)

    private var latest: SystemReading? { monitor.readings.last }

    private var timeRange: ClosedRange<Date> {
        let end = latest?.time ?? .now
        let elapsed = end.timeIntervalSince(monitor.readings.first?.time ?? end)
        return end.addingTimeInterval(-max(15, elapsed))...end
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("System Monitor")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Mac activity over the past two minutes")
                        .font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Label(latest == nil ? "Waiting for readings" : "Live · every 2 s", systemImage: "waveform.path")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(mint)
                    .fixedSize()
            }

            HStack(alignment: .top, spacing: 12) {
                loadCard("CPU", icon: "cpu", color: blue, value: percent(latest?.cpu), series: \.cpu)
                loadCard("GPU", icon: "display", color: mint, value: percent(latest?.gpu), series: \.gpu)
                loadCard("Memory Used", icon: "memorychip", color: lavender,
                         value: latest?.memoryUsed.map(gigabytes) ?? "—",
                         detail: latest.map { "of \(gigabytes($0.memoryTotal))" }, series: \.memoryPercent)
            }

            temperatures
        }
        .accessibilityIdentifier("system-monitor")
    }

    private func loadCard(_ title: String, icon: String, color: Color, value: String, detail: String? = nil,
                          series: KeyPath<SystemReading, Double?>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold)).foregroundStyle(color)
            numericValue(value, size: 29)
            Text(detail ?? "Total utilization")
                .font(.caption).foregroundStyle(muted)
                .lineLimit(1)
            Chart(monitor.readings) { reading in
                if let value = reading[keyPath: series] {
                    AreaMark(x: .value("Time", reading.time), y: .value("Utilization", value))
                        .foregroundStyle(.linearGradient(colors: [color.opacity(0.45), color.opacity(0.04)],
                                                         startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", reading.time), y: .value("Utilization", value))
                        .foregroundStyle(color)
                    if reading.time == latest?.time {
                        PointMark(x: .value("Time", reading.time), y: .value("Utilization", value))
                            .symbolSize(18).foregroundStyle(color)
                    }
                }
            }
            .chartXScale(domain: timeRange, range: .plotDimension(endPadding: 4))
            .chartYScale(domain: 0.0...100.0)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0.0, 50.0, 100.0]) { tick in
                    AxisGridLine().foregroundStyle(panelStroke)
                    AxisValueLabel {
                        if let value = tick.as(Double.self) {
                            Text(percent(value)).font(.caption2).foregroundStyle(muted)
                        }
                    }
                }
            }
            .frame(height: 71)
            .accessibilityHidden(true)
        }
        .overviewPanel(padding: 14, accent: color, intensity: 0.24)
        .accessibilityElement(children: .combine)
    }

    private var temperatures: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Temperature and Cooling")
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Text("Hottest CPU and GPU sensors")
                        .font(.caption).foregroundStyle(muted)
                }
                Spacer()
                if let latest {
                    let (title, color) = thermalLabel(latest.thermalState)
                    Label(title, systemImage: "thermometer.medium")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(color.opacity(0.11), in: Capsule())
                        .accessibilityLabel("Thermal state · \(title)")
                }
            }
            HStack(alignment: .top, spacing: 18) {
                temperatureValue("CPU", latest?.cpuTemperature, color: amber)
                temperatureValue("GPU", latest?.gpuTemperature, color: mint)
                Spacer(minLength: 6)
                VStack(alignment: .leading, spacing: 5) {
                    Label("Fans", systemImage: "fan")
                        .font(.caption.weight(.semibold)).foregroundStyle(muted)
                    if let fans = latest?.fans, !fans.isEmpty {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(fans) { fan in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Fan \(fan.id)").font(.caption2).foregroundStyle(muted)
                                    numericValue("\(Int(fan.rpm.rounded()).formatted(.number.locale(dashboardLocale))) rpm", size: 13)
                                }
                            }
                        }
                    } else {
                        Text("—").foregroundStyle(muted)
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if let temperatureRange {
                temperatureChart(range: temperatureRange)
            } else if latest != nil {
                Text("Waiting for temperature readings.")
                    .font(.caption).foregroundStyle(muted)
            }
        }
        .overviewPanel(accent: amber, intensity: 0.13)
    }

    private func temperatureValue(_ title: String, _ value: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(color)
            }
            numericValue(value.map { "\($0.formatted(numberFormat)) °C" } ?? "—", size: 23)
        }
        .accessibilityElement(children: .combine)
    }

    private var temperatureRange: ClosedRange<Double>? {
        let values = monitor.readings.flatMap { [$0.cpuTemperature, $0.gpuTemperature].compactMap(\.self) }
        guard let low = values.min(), let high = values.max() else { return nil }
        let bottom = floor((low - 3) / 5) * 5
        let top = ceil((high + 3) / 5) * 5
        return bottom...max(bottom + 15, top)
    }

    private func temperatureChart(range: ClosedRange<Double>) -> some View {
        Chart(monitor.readings) { reading in
            if let cpu = reading.cpuTemperature {
                LineMark(x: .value("Time", reading.time), y: .value("Temperature", cpu), series: .value("Sensor", "CPU"))
                    .foregroundStyle(amber)
                if reading.time == latest?.time {
                    PointMark(x: .value("Time", reading.time), y: .value("Temperature", cpu))
                        .foregroundStyle(amber).symbolSize(19)
                }
            }
            if let gpu = reading.gpuTemperature {
                LineMark(x: .value("Time", reading.time), y: .value("Temperature", gpu), series: .value("Sensor", "GPU"))
                    .foregroundStyle(mint)
                if reading.time == latest?.time {
                    PointMark(x: .value("Time", reading.time), y: .value("Temperature", gpu))
                        .foregroundStyle(mint).symbolSize(19)
                }
            }
        }
        .chartXScale(domain: timeRange, range: .plotDimension(startPadding: 4, endPadding: 6))
        .chartYScale(domain: range)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { tick in
                AxisGridLine().foregroundStyle(panelStroke)
                AxisValueLabel {
                    if let value = tick.as(Double.self) {
                        Text("\(value.formatted(numberFormat)) °C").font(.caption2).foregroundStyle(muted)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(panelStroke.opacity(0.7))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date.formatted(timeFormat))
                            .font(.caption2).foregroundStyle(muted)
                    }
                }
            }
        }
        .frame(height: 115)
        .accessibilityHidden(true)
    }

    private func thermalLabel(_ state: ProcessInfo.ThermalState) -> (String, Color) {
        switch state {
        case .nominal: return ("Normal", mint)
        case .fair: return ("Elevated", amber)
        case .serious: return ("High", .orange)
        case .critical: return ("Critical", .red)
        @unknown default: return ("Unknown", muted)
        }
    }

    private func numericValue(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: text)
    }

    private func gigabytes(_ bytes: UInt64) -> String {
        "\((Double(bytes) / 1_073_741_824).formatted(numberFormat)) GB"
    }

    private func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()).formatted(.number.locale(dashboardLocale)))%" } ?? "—"
    }
}
