import Darwin
import Foundation

enum TrainingError: LocalizedError {
    case missingClient, missingEngine, missingLogin, existingSession, engineOverride, serverStatistics

    var errorDescription: String? {
        switch self {
        case .missingClient: return "Open Setup to add the official Lc0 training client."
        case .missingEngine: return "The bundled Lc0 engine could not be found."
        case .missingLogin: return "Open Setup to add your Lc0 training login."
        case .existingSession: return "A training session is already running. Stop it before starting another."
        case .engineOverride: return "Move the extra lc0 binary out of the app's working folder before starting."
        case .serverStatistics: return "Could not read the Lc0 server's game list."
        }
    }
}

struct TrainingInstallation {
    static let parallelGameChoices = 1...8

    let folder: URL
    let engine: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         engine: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lc0")) {
        folder = home.appendingPathComponent("Library/Application Support/Lc0 Training", isDirectory: true)
        self.engine = engine
    }

    var client: URL { folder.appendingPathComponent("lc0-training-client") }
    var login: URL { folder.appendingPathComponent("lc0-training-client-config.json") }
    var history: URL { folder.appendingPathComponent("dashboard-statistics.json") }

    func makeWorkingDirectory() throws -> URL {
        let work = folder.appendingPathComponent("desktop-runtime", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: work.appendingPathComponent("lc0").path) {
            throw TrainingError.engineOverride
        }
        return work
    }

    static func supportedParallelGames(_ count: Int) -> Int {
        parallelGameChoices.contains(count) ? count : parallelGameChoices.lowerBound
    }

    func trainingArguments(parallelGames: Int) -> [String] {
        ["--hostname=https://training.lczero.org", "--train-only", "--parallelism=\(Self.supportedParallelGames(parallelGames))",
         "--config=\(login.path)", "--cache=\(folder.path)"]
    }

    func validateStart() throws {
        if !FileManager.default.isExecutableFile(atPath: client.path) { throw TrainingError.missingClient }
        if !FileManager.default.isExecutableFile(atPath: engine.path) { throw TrainingError.missingEngine }
        try requireIdleClient()
    }

    func requireIdleClient() throws {
        if isClientRunning() { throw TrainingError.existingSession }
    }

    private func isClientRunning() -> Bool {
        let count = Int(proc_listallpids(nil, 0))
        guard count > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: count + 64)
        let available = pids.withUnsafeMutableBufferPointer {
            Int(proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.stride)))
        }
        let expected = client.resolvingSymlinksInPath().path
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(max(available, 0)) where pid > 0 {
            let length = buffer.withUnsafeMutableBufferPointer {
                proc_pidpath(pid, $0.baseAddress, UInt32($0.count))
            }
            if length > 0, String(cString: buffer) == expected { return true }
        }
        return false
    }
}

struct TrainingAccount: Equatable {
    let username: String
    let clientName: String

    private func escaped(_ component: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return component.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    var clientPath: String { "/client/\(escaped(username))/\(escaped(clientName))" }
}

struct ConfirmedGame {
    let id: String
    let date: Date
}

enum LeelaStatistics {
    private static let rows = /(?is)<tr\b[^>]*>(.*?)<\/tr\s*>/
    private static let gameLink = /(?i)href\s*=\s*["']\/game\/([0-9]+)["']/
    private static let timestamp = /([0-9]{4}-[0-9]{2}-[0-9]{2})\s+([0-9]{2}:[0-9]{2}:[0-9]{2})\s+([+-][0-9]{2}:[0-9]{2})/

    static func fetch(for account: TrainingAccount) async throws -> [ConfirmedGame] {
        guard let url = URL(string: "https://training.lczero.org" + account.clientPath) else {
            throw TrainingError.serverStatistics
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https", http.url?.host == "training.lczero.org",
              let html = String(data: data, encoding: .utf8) else { throw TrainingError.serverStatistics }
        return try games(in: html)
    }

    static func games(in html: String) throws -> [ConfirmedGame] {
        // Go's HTML template escapes the plus sign in timestamps, including +00:00.
        guard html.contains("User/Client "), html.contains("Created At") else {
            throw TrainingError.serverStatistics
        }
        let formatter = ISO8601DateFormatter()
        var games: [ConfirmedGame] = []
        for row in html.matches(of: rows) {
            let contents = row.1.replacingOccurrences(of: "&#43;", with: "+")
            guard let link = contents.firstMatch(of: gameLink) else { continue }
            guard let time = contents.firstMatch(of: timestamp),
                  let date = formatter.date(from: "\(time.1)T\(time.2)\(time.3)") else {
                throw TrainingError.serverStatistics
            }
            games.append(ConfirmedGame(id: String(link.1), date: date))
        }
        return games
    }
}

struct TrainingHistory: Codable {
    var clients: [String: ClientHistory] = [:]
}

struct ClientHistory: Codable {
    var computed: [String: Int] = [:]
    var confirmed: [String: Date] = [:]
    var lastSync: Date?
    var lastGame: LiveGameRecord?
    private var runs: [TrainingRun]?

    var trainingRuns: [TrainingRun] { runs ?? [] }
    var latestConfirmation: Date? { confirmed.values.max() }

    mutating func recordGame(at date: Date, calendar: Calendar = .current) {
        computed[Self.dayKey(date, calendar: calendar), default: 0] += 1
    }

    @discardableResult
    mutating func recordConfirmations(_ games: [ConfirmedGame], at date: Date) -> Int {
        var added = 0
        for game in games {
            if confirmed.updateValue(game.date, forKey: game.id) == nil { added += 1 }
        }
        lastSync = date
        return added
    }

    mutating func startRun(id: UUID, at date: Date, parallelGames: Int) {
        if runs == nil { runs = [] }
        runs?.append(TrainingRun(id: id, startedAt: date, parallelGames: parallelGames))
    }

    mutating func editRun(_ id: UUID, _ edit: (inout TrainingRun) -> Void) {
        guard var existing = runs, let index = existing.lastIndex(where: { $0.id == id }) else { return }
        edit(&existing[index])
        runs = existing
    }

    func computed(on date: Date, calendar: Calendar = .current) -> Int {
        computed[Self.dayKey(date, calendar: calendar), default: 0]
    }

    func confirmed(on date: Date, calendar: Calendar = .current) -> Int {
        confirmed.values.lazy.filter { calendar.isDate($0, inSameDayAs: date) }.count
    }

    func recentDays(upTo date: Date, count: Int = 7, calendar: Calendar = .current) -> [DayCount] {
        let today = calendar.startOfDay(for: date)
        let totals = confirmed.values.reduce(into: [Date: Int]()) { counts, timestamp in
            counts[calendar.startOfDay(for: timestamp), default: 0] += 1
        }
        return (0..<max(0, count)).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayCount(day: day, count: totals[day, default: 0], computed: computed(on: day, calendar: calendar))
        }
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}

struct DayCount: Identifiable, Equatable {
    let day: Date
    let count: Int
    let computed: Int
    var id: Date { day }
}

struct TrainingCalendar {
    static let weekCount = 12
    static let daysPerWeek = 7

    let weeks: [[DayCount?]]
    let confirmedTotal: Int
    let busiestDay: Int
    let today: Date

    init(history: ClientHistory, through date: Date, calendar: Calendar = .current) {
        today = calendar.startOfDay(for: date)
        let daysSinceMonday = (calendar.component(.weekday, from: today) + 5) % Self.daysPerWeek
        let dayCount = (Self.weekCount - 1) * Self.daysPerWeek + daysSinceMonday + 1
        let recordedDays = history.recentDays(upTo: today, count: dayCount, calendar: calendar)
        let cells = recordedDays.map(Optional.some)
            + Array(repeating: nil, count: Self.weekCount * Self.daysPerWeek - recordedDays.count)
        weeks = stride(from: 0, to: cells.count, by: Self.daysPerWeek).map { index in
            Array(cells[index..<(index + Self.daysPerWeek)])
        }
        confirmedTotal = recordedDays.reduce(0) { $0 + $1.count }
        busiestDay = recordedDays.map(\.count).max() ?? 0
    }
}

struct ActivityTotals: Equatable {
    let computed: Int
    let confirmed: Int
    let activeDays: Int

    init(days: [DayCount]) {
        computed = days.reduce(0) { $0 + $1.computed }
        confirmed = days.reduce(0) { $0 + $1.count }
        activeDays = days.filter { $0.computed > 0 || $0.count > 0 }.count
    }
}

struct TrainingRun: Identifiable, Codable, Equatable {
    let id: UUID
    let startedAt: Date
    var endedAt: Date?
    var parallelGames: Int?
    var games: [RunGame] = []

    var lastRecordedAt: Date { games.last?.completedAt ?? startedAt }

    func elapsed(through date: Date) -> TimeInterval {
        max(0, (endedAt ?? date).timeIntervalSince(startedAt))
    }

    var medianGameDuration: TimeInterval? {
        let durations = games.compactMap(\.duration).sorted()
        guard !durations.isEmpty else { return nil }
        let middle = durations.count / 2
        return durations.count.isMultiple(of: 2)
            ? (durations[middle - 1] + durations[middle]) / 2
            : durations[middle]
    }
}

struct RunGame: Identifiable, Codable, Equatable {
    let id: String
    let completedAt: Date
    let duration: TimeInterval?
    let plies: Int
    let result: LiveGameResult
}

struct SessionTempo {
    static let interval: TimeInterval = 15 * 60

    struct Bucket: Identifiable {
        let id: Int
        let start: TimeInterval
        let end: TimeInterval
        let count: Int
    }

    struct DurationPoint: Identifiable {
        let id: String
        let finishedAfter: TimeInterval
        let duration: TimeInterval
    }

    let elapsed: TimeInterval
    let buckets: [Bucket]
    let durations: [DurationPoint]

    init(run: TrainingRun, through date: Date) {
        let completed = run.games.filter { $0.result != .interrupted }
        let end = max(run.endedAt ?? date, completed.map(\.completedAt).max() ?? run.startedAt)
        let elapsed = max(0, end.timeIntervalSince(run.startedAt))
        self.elapsed = elapsed

        let interval = Self.interval
        let bucketCount = max(1, Int(ceil(elapsed / interval)))
        var counts = Array(repeating: 0, count: bucketCount)
        var points: [DurationPoint] = []
        for game in completed {
            let finishedAfter = max(0, game.completedAt.timeIntervalSince(run.startedAt))
            // A game that finishes at the interval boundary belongs to the interval just completed.
            let bucket = max(0, Int(ceil(finishedAfter / interval)) - 1)
            counts[bucket] += 1
            if let duration = game.duration, duration.isFinite, duration >= 0 {
                points.append(DurationPoint(id: game.id, finishedAfter: finishedAfter, duration: duration))
            }
        }
        buckets = counts.enumerated().map { index, count in
            Bucket(id: index, start: Double(index) * interval,
                   end: min(elapsed, Double(index + 1) * interval), count: count)
        }
        durations = points
    }
}

struct RunStatistics {
    let averagePlies: Double?
    let results: [LiveGameResult: Int]
    let completedGames: Int

    init(games: [RunGame]) {
        let completed = games.filter { $0.result != .interrupted }
        completedGames = completed.count
        averagePlies = completed.isEmpty ? nil : Double(completed.reduce(0) { $0 + $1.plies }) / Double(completed.count)
        results = completed.reduce(into: [:]) { $0[$1.result, default: 0] += 1 }
    }
}

enum TrainingEvent: Equatable {
    case preparing, engineReady(String), computed, uploadFinished, metalNotice, retrying, wrongPassword, loginPrompt, other

    init(line: String) {
        let metalReady = "Initialized metal backend on device "
        if line.hasPrefix(metalReady) { self = .engineReady(String(line.dropFirst(metalReady.count))) }
        else if line.hasPrefix("Downloading network") || line.hasPrefix("Downloading book") || line.hasPrefix("Loading weights file") { self = .preparing }
        else if line.hasPrefix("Uploading game: ") { self = .computed }
        else if line.contains("Completed ") && line.contains(" games in ") && line.contains("games/day") { self = .uploadFinished }
        else if line.contains("Failed to import MPS module") { self = .metalNotice }
        else if line.contains("Incorrect password") { self = .wrongPassword }
        else if line.contains("Enter username") || line.contains("You must specify a username") { self = .loginPrompt }
        else if line.contains("Sleeping for 30 seconds") { self = .retrying }
        else { self = .other }
    }
}
