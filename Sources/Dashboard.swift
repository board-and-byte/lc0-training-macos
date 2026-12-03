import Combine
import SwiftUI

let mint = Color(red: 0.59, green: 0.87, blue: 0.70)
let ink = Color(red: 0.92, green: 0.96, blue: 0.93)
let muted = Color(red: 0.58, green: 0.66, blue: 0.62)
let surface = Color(red: 0.068, green: 0.110, blue: 0.094)
let canvas = Color(red: 0.035, green: 0.062, blue: 0.052)
let panelStroke = Color(red: 0.13, green: 0.20, blue: 0.17)
let dashboardLocale = Locale(identifier: "en_US")

struct Dashboard: View {
    private enum Sheet: String, Identifiable {
        case setup, log
        var id: String { rawValue }
    }

    @ObservedObject var model: TrainingModel
    let systemMonitor: SystemMonitor
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("trainingParallelGames") private var preferredParallelGames = TrainingInstallation.parallelGameChoices.lowerBound
    @State private var sheet: Sheet?
    @State private var offeredSetup = false

    private let updates = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        let watchSystem = model.isActive || model.page == .system
        GeometryReader { geometry in
            if model.page == .live {
                livePage
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        sessionHeader(width: geometry.size.width)
                        if model.page == .system {
                            SystemMonitorView(monitor: systemMonitor)
                        } else {
                            OverviewView(model: model, width: min(1430, geometry.size.width - 48))
                        }
                    }
                    .frame(maxWidth: 1430)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
                .id(model.page)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(canvas.ignoresSafeArea())
        .foregroundStyle(ink)
        .tint(mint)
        .environment(\.locale, dashboardLocale)
        .task {
            model.load()
            if !offeredSetup {
                offeredSetup = true
                model.checkSetup()
                if !model.setup.isComplete { sheet = .setup }
            }
        }
        .task(id: watchSystem) { if watchSystem { await systemMonitor.watch() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.checkSetup() }
        }
        .onReceive(updates) { _ in if model.isActive { model.refresh() } }
        .sheet(item: $sheet) { item in
            switch item {
            case .setup: TrainingSetupView(model: model)
            case .log: activitySheet
            }
        }
    }

    private var livePage: some View {
        let showGrid: (() -> Void)? = model.canShowBoardGrid ? { model.showBoardGrid() } : nil
        return VStack(alignment: .leading, spacing: 15) {
            header(compact: true)
            if let problem = model.problem { feedback(problem, symbol: "exclamationmark.circle") }
            if model.showsBoardGrid, let parallel = model.runningParallelGames, parallel > 1 {
                controlStrip()
                LiveGameGrid(live: model.live, boardCount: parallel, openBoard: model.openLiveBoard)
            } else {
                LiveGameView(live: model.live, hasRunningSession: model.isActive, showBoardGrid: showGrid) {
                    controlStrip(compact: true)
                }
            }
        }
        .frame(maxWidth: 1430)
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func sessionHeader(width: CGFloat) -> some View {
        header(compact: model.page == .system || width < 760)
        controlStrip(compact: width < 760)
        if let problem = model.problem { feedback(problem, symbol: "exclamationmark.circle") }
    }

    private func header(compact: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                Text("Lc0 Training")
                    .font(.system(size: compact ? 28 : 38, weight: .semibold))
                    .tracking(compact ? -0.8 : -1.7)
                    .accessibilityAddTraits(.isHeader)
                Label(model.device.map { "\($0) · Metal" } ?? "Apple Silicon · Metal", systemImage: "cpu")
                    .font(.subheadline)
                    .foregroundStyle(muted)
            }
            Spacer(minLength: 10)
            Picker("View", selection: $model.page) {
                ForEach(TrainingModel.Page.allCases, id: \.self) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 270)
            .accessibilityIdentifier("dashboard-view")
            Button { sheet = .setup } label: {
                Label("Setup", systemImage: "gearshape").labelStyle(.iconOnly)
            }
            .buttonStyle(DashboardButton())
            .help("Training setup")
            .disabled(model.isActive)
            .accessibilityIdentifier("training-setup")
            Button { sheet = .log } label: {
                Label("Log", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(DashboardButton())
        }
    }

    private func controlStrip(compact: Bool = false) -> some View {
        Group {
            if compact {
                VStack(alignment: .leading, spacing: 9) {
                    trainingStatus
                    parallelGamePicker
                    HStack(spacing: 7) { trainingButtons(expand: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 12) {
                    trainingStatus
                    if model.phase == .running {
                        OverviewTrainingSignal()
                    }
                    Spacer(minLength: 14)
                    parallelGamePicker
                    trainingButtons(expand: false)
                }
            }
        }
        .padding(compact ? 11 : 13)
        .background(surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(panelStroke) }
    }

    private var trainingStatus: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.phase == .running ? mint : muted)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.setup.isComplete || model.isActive ? model.phase.title : "Setup required")
                    .font(.headline)
                    .accessibilityIdentifier("training-status")
                if let count = model.runningParallelGames, count > 1 {
                    let active = model.gamesInProgress
                    Text(active == 1 ? "1 active game" : "\(active.formatted(.number.locale(dashboardLocale))) active games")
                        .font(.caption).foregroundStyle(muted)
                        .accessibilityIdentifier("active-parallel-games")
                }
            }
        }
    }

    private var parallelGamePicker: some View {
        HStack(spacing: 7) {
            Text("Parallel").font(.caption).foregroundStyle(muted).accessibilityHidden(true)
            Picker("Parallel games", selection: Binding(
                get: { model.runningParallelGames ?? TrainingInstallation.supportedParallelGames(preferredParallelGames) },
                set: { preferredParallelGames = $0 }
            )) {
                ForEach(TrainingInstallation.parallelGameChoices, id: \.self) { count in
                    Text(count == 1 ? "1 game" : "\(count.formatted(.number.locale(dashboardLocale))) games").tag(count)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()
            .disabled(model.isActive)
            .help("Number of parallel games in the next session")
            .accessibilityIdentifier("training-parallelism")
        }
    }

    @ViewBuilder
    private func trainingButtons(expand: Bool) -> some View {
        Button {
            model.checkSetup()
            if model.setup.isComplete { model.start(parallelGames: preferredParallelGames) }
            else { sheet = .setup }
        } label: {
            Label(model.setup.isComplete ? "Start" : "Set Up",
                  systemImage: model.setup.isComplete ? "play.fill" : "gearshape")
                .frame(maxWidth: expand ? .infinity : nil)
        }
        .buttonStyle(DashboardButton(primary: true))
        .disabled(model.isActive)
        .accessibilityIdentifier("start-training")
        Button { model.stop() } label: {
            Label("Stop", systemImage: "stop.fill").frame(maxWidth: expand ? .infinity : nil)
        }
        .buttonStyle(DashboardButton())
        .disabled(!model.canStop)
        .accessibilityIdentifier("stop-training")
    }

    private var activitySheet: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                title("Training Log")
                Spacer()
                Button("Close") { sheet = nil }.buttonStyle(DashboardButton())
            }
            if model.metalNotices > 0 {
                let count = model.metalNotices
                feedback(count == 1 ? "1 Metal notice since start." : "\(count.formatted(.number.locale(dashboardLocale))) Metal notices since start.",
                         symbol: "info.circle")
            }
            if model.log.isEmpty { Text("Training messages will appear here.").foregroundStyle(muted) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(model.log.reversed()) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(entry.time.formatted(.dateTime.hour().minute().second().locale(dashboardLocale)))
                                .foregroundStyle(muted).monospacedDigit()
                            Text(entry.text).textSelection(.enabled)
                        }
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 610, height: 330)
        .background(canvas)
    }

    private func title(_ value: String) -> some View {
        Text(value).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func feedback(_ message: String, symbol: String) -> some View {
        Label(message, systemImage: symbol).font(.caption).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct DashboardButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .foregroundStyle(primary && enabled ? canvas : enabled ? ink : muted)
            .background(primary && enabled ? mint : surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(primary && enabled ? mint : panelStroke) }
            .opacity(configuration.isPressed ? 0.76 : enabled ? 1 : 0.62)
    }
}
