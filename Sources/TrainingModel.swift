import Combine
import Darwin
import Foundation

@MainActor
final class TrainingModel: ObservableObject {
    enum Page: String, CaseIterable {
        case overview = "Overview"
        case live = "Live Games"
        case system = "System"
    }

    enum Phase: Equatable {
        case ready, connecting, preparing, running, retrying, stopping, stopped, failed

        var title: String {
            switch self {
            case .ready: return "Ready"
            case .connecting: return "Connecting to the Lc0 server"
            case .preparing: return "Loading the network"
            case .running: return "Training running"
            case .retrying: return "Reconnecting to the Lc0 server"
            case .stopping: return "Stopping training"
            case .stopped: return "Stopped"
            case .failed: return "Training paused"
            }
        }
    }

    struct LogEntry: Identifiable {
        let id = UUID()
        let time = Date()
        let text: String
    }

    private struct Session {
        let id: UUID
        let process: Process
        let groupID: pid_t?
        let account: TrainingAccount
        let parallelGames: Int
    }

    @Published private(set) var phase = Phase.ready
    @Published private(set) var problem: String?
    @Published private(set) var device: String?
    @Published private(set) var history = ClientHistory()
    @Published private(set) var refreshing = false
    @Published private(set) var statisticsProblem: String?
    @Published private(set) var storageProblem: String?
    @Published private(set) var log: [LogEntry] = []
    @Published private(set) var metalNotices = 0
    @Published private(set) var sessionGames = 0
    @Published private(set) var gamesInProgress = 0
    @Published private(set) var confirmationEvent = 0
    @Published private(set) var showsBoardGrid = false
    @Published private(set) var setup: TrainingSetupStatus
    @Published var overviewRunID: UUID?
    @Published var page: Page = .overview

    let live = LiveGameModel()
    private let installation: TrainingInstallation
    private let resolveAccount: () throws -> TrainingAccount
    private let fetchConfirmations: (TrainingAccount) async throws -> [ConfirmedGame]
    private var histories = TrainingHistory()
    private var account: TrainingAccount?
    private var session: Session?
    private var gameStarts: [String: Date] = [:]
    private var exitProblem: String?
    private var quitWhenStopped: (() -> Void)?
    private var refreshToken = UUID()
    private var loaded = false
    private var canWriteHistory = true

    var isActive: Bool { session != nil }
    var canStop: Bool { isActive && phase != .stopping }
    var activeRunID: UUID? { session?.id }
    var runningParallelGames: Int? { session?.parallelGames }
    var canShowBoardGrid: Bool { (runningParallelGames ?? 1) > 1 }

    init(installation: TrainingInstallation = TrainingInstallation(),
         resolveAccount: (() throws -> TrainingAccount)? = nil,
         fetchConfirmations: @escaping (TrainingAccount) async throws -> [ConfirmedGame] = LeelaStatistics.fetch(for:)) {
        self.installation = installation
        self.resolveAccount = resolveAccount ?? installation.account
        self.fetchConfirmations = fetchConfirmations
        setup = installation.setupStatus()
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        if FileManager.default.fileExists(atPath: installation.history.path) {
            do {
                let saved = try Data(contentsOf: installation.history)
                histories = try JSONDecoder().decode(TrainingHistory.self, from: saved)
            } catch {
                canWriteHistory = false
                storageProblem = "Could not read the saved training history."
            }
        }
        refresh()
    }

    func checkSetup() {
        let status = installation.setupStatus()
        if setup != status { setup = status }
    }

    func importSetupFile(_ file: URL, as kind: TrainingSetupFile) throws {
        guard !isActive else { throw TrainingError.existingSession }
        switch kind {
        case .client: try installation.installClient(from: file)
        case .login: try installation.importLogin(from: file)
        }
        applySetupChange()
    }

    func saveTrainingLogin(username: String, password: String) throws {
        guard !isActive else { throw TrainingError.existingSession }
        try installation.saveLogin(username: username, password: password)
        applySetupChange()
    }

    private func applySetupChange() {
        checkSetup()
        if let selected = try? resolveAccount() {
            select(selected)
            statisticsProblem = nil
        }
        if phase == .failed {
            phase = .ready
            problem = nil
        }
    }

    func start(parallelGames count: Int = TrainingInstallation.parallelGameChoices.lowerBound) {
        guard session == nil else { return }
        let parallelGames = TrainingInstallation.supportedParallelGames(count)
        do {
            try installation.validateStart()
            let selected = try resolveAccount()
            select(selected)

            let process = Process()
            let pipe = Pipe()
            process.executableURL = installation.client
            process.arguments = installation.trainingArguments(parallelGames: parallelGames)
            process.currentDirectoryURL = try installation.makeWorkingDirectory()
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = installation.engine.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            environment["LC0_DESKTOP_LIVE"] = "1"
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            try? pipe.fileHandleForWriting.close()

            let id = UUID()
            let pid = process.processIdentifier
            let groupID = getpgid(pid) == pid ? pid : nil
            session = Session(id: id, process: process, groupID: groupID, account: selected, parallelGames: parallelGames)
            let beginning = Date()
            gameStarts.removeAll()
            sessionGames = 0
            gamesInProgress = 0
            metalNotices = 0
            problem = nil
            exitProblem = nil
            log = []
            live.follow()
            showsBoardGrid = parallelGames > 1
            phase = .connecting
            overviewRunID = nil
            history.startRun(id: id, at: beginning, parallelGames: parallelGames)
            saveHistory()
            addLog("Training client started.")
            readOutput(pipe.fileHandleForReading, process: process, id: id)
            refresh()
        } catch {
            problem = error.localizedDescription
            phase = .failed
        }
    }

    func stop() {
        guard let running = session, phase != .stopping else { return }
        phase = .stopping
        signal(running, SIGINT)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, let current = self.session, current.id == running.id else { return }
            self.signal(current, SIGTERM)
            try? await Task.sleep(for: .seconds(2))
            guard let stillRunning = self.session, stillRunning.id == running.id else { return }
            self.signal(stillRunning, SIGKILL)
        }
    }

    func stopForQuit(_ done: @escaping () -> Void) {
        quitWhenStopped = done
        stop()
    }

    private func signal(_ running: Session, _ value: Int32) {
        if let group = running.groupID {
            // Foundation launches this task in its own group. Stop Lc0 as well as the Go client.
            _ = kill(-group, value)
        } else if running.process.isRunning {
            if value == SIGINT { running.process.interrupt() }
            else if value == SIGTERM { running.process.terminate() }
            else { _ = kill(running.process.processIdentifier, value) }
        }
    }

    private func readOutput(_ reader: FileHandle, process: Process, id: UUID) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var pending = Data()
            var bytes = [UInt8](repeating: 0, count: 8192)
            let descriptor = reader.fileDescriptor
            while true {
                let count = bytes.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                pending.append(contentsOf: bytes.prefix(count))
                guard let end = pending.lastIndex(of: 10) else { continue }
                let batch = String(decoding: pending[...end], as: UTF8.self)
                pending.removeSubrange(...end)
                DispatchQueue.main.async { [weak self] in self?.consume(batch, id: id) }
            }
            let remainder = String(decoding: pending, as: UTF8.self)
            try? reader.close()
            process.waitUntilExit()
            let exitCode = process.terminationStatus
            DispatchQueue.main.async { [weak self] in
                self?.consume(remainder, id: id)
                self?.finish(id: id, exitCode: exitCode)
            }
        }
    }

    private func consume(_ batch: String, id: UUID) {
        guard session?.id == id else { return }
        for entry in batch.split(whereSeparator: \.isNewline) {
            let line = String(entry)
            if let event = LiveGameEvent(line: line) {
                consumeLiveEvent(event, runID: id)
                continue
            }
            switch TrainingEvent(line: line) {
            case .preparing:
                if phase != .stopping { phase = .preparing }
                addLog(line)
            case .engineReady(let name):
                device = name
                if phase != .stopping { phase = .running }
                addLog("Metal initialized on \(name).")
            case .computed:
                sessionGames += 1
                history.recordGame(at: Date())
                saveHistory()
                if phase != .stopping { phase = .running }
                addLog("Game \(sessionGames) complete. Uploading to the Lc0 server.")
            case .uploadFinished:
                addLog("Refreshing the confirmed games list.")
                refresh()
            case .metalNotice:
                metalNotices += 1
            case .retrying:
                if phase != .stopping { phase = .retrying }
                addLog("The training client will retry in 30 seconds.")
            case .wrongPassword, .loginPrompt:
                exitProblem = "The Lc0 server rejected the login. Open Setup to update your training credentials."
                stop()
            case .other:
                let normalized = line.lowercased()
                if normalized.contains("error") || normalized.contains("failed") || normalized.contains("upgrade") {
                    addLog(line)
                }
            }
        }
    }

    private func consumeLiveEvent(_ event: LiveGameEvent, runID: UUID) {
        var beginning: Date?
        switch event {
        case .start(let id, _):
            let generation = id.prefix(while: { $0 != ":" })
            gameStarts = gameStarts.filter { $0.key.prefix(while: { $0 != ":" }) == generation }
            if gameStarts[id] == nil { gameStarts[id] = Date() }
        case .end(let id, _):
            beginning = gameStarts.removeValue(forKey: id)
        case .move:
            break
        }

        let completed = live.consume(event)
        if gamesInProgress != live.gamesInProgress { gamesInProgress = live.gamesInProgress }
        guard let completed, let result = completed.result else { return }
        let finished = Date()
        let game = RunGame(id: completed.id, completedAt: finished,
                           duration: beginning.map { max(0, finished.timeIntervalSince($0)) },
                           plies: completed.moves.count, result: result)
        history.lastGame = completed
        history.editRun(runID) { $0.games.append(game) }
        saveHistory()
    }

    private func finish(id: UUID, exitCode: Int32) {
        guard session?.id == id else { return }
        let requested = phase == .stopping
        session = nil
        live.interrupt()
        gamesInProgress = 0
        gameStarts.removeAll()
        let ended = Date()
        history.editRun(id) { $0.endedAt = ended }
        saveHistory()
        if let issue = exitProblem {
            phase = .failed
            problem = issue
        } else if !requested && exitCode != 0 {
            phase = .failed
            problem = "The training client exited early. See the log for details."
            addLog("Training client exited with status \(exitCode).")
        } else {
            phase = .stopped
            addLog("Training stopped.")
        }
        if let done = quitWhenStopped {
            quitWhenStopped = nil
            done()
        } else {
            refresh()
        }
    }

    func refresh() {
        do {
            let selected = try session?.account ?? resolveAccount()
            select(selected)
            guard !refreshing else { return }
            refreshing = true
            let token = UUID()
            refreshToken = token
            let fetch = fetchConfirmations
            Task { @MainActor [weak self] in
                let result: Result<[ConfirmedGame], Error>
                do { result = .success(try await fetch(selected)) }
                catch { result = .failure(error) }
                guard let self, self.refreshToken == token else { return }
                self.refreshing = false
                switch result {
                case .success(let games):
                    let hadBaseline = self.history.lastSync != nil
                    let added = self.history.recordConfirmations(games, at: Date())
                    if hadBaseline && added > 0 { self.confirmationEvent += 1 }
                    self.statisticsProblem = nil
                    self.saveHistory()
                case .failure:
                    self.statisticsProblem = TrainingError.serverStatistics.localizedDescription
                }
            }
        } catch {
            statisticsProblem = "Set up an Lc0 training login to see server statistics."
        }
    }

    func reviewLastGame() {
        guard live.lastCompleted != nil else { return }
        live.showCompleted()
        showsBoardGrid = false
        page = .live
    }

    func showBoardGrid() { showsBoardGrid = true }

    func openLiveBoard(_ id: String) {
        if live.focus(id) { showsBoardGrid = false }
    }

    private func select(_ selected: TrainingAccount) {
        guard selected != account else { return }
        account = selected
        refreshToken = UUID()
        refreshing = false
        overviewRunID = nil
        history = histories.clients[selected.clientPath] ?? ClientHistory()
        live.restore(history.lastGame)
    }

    private func saveHistory() {
        guard let account else { return }
        histories.clients[account.clientPath] = history
        guard canWriteHistory else { return }
        do {
            let data = try JSONEncoder().encode(histories)
            try data.write(to: installation.history, options: .atomic)
            storageProblem = nil
        } catch {
            storageProblem = "Could not save the training history."
        }
    }

    private func addLog(_ text: String) {
        let clean = text.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
        log.append(LogEntry(text: String(clean.prefix(500))))
        if log.count > 100 { log.removeFirst(log.count - 100) }
    }
}
