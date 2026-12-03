import CoreFoundation
import Darwin
import Foundation

enum TrainingClientArchitecture: Equatable {
    case appleSilicon, intel

    init?(executable: URL) {
        guard let architectures = CFBundleCopyExecutableArchitecturesForURL(executable as CFURL) as? [NSNumber] else {
            return nil
        }
        if architectures.contains(NSNumber(value: CPU_TYPE_ARM64)) {
            self = .appleSilicon
        } else if architectures.contains(NSNumber(value: CPU_TYPE_X86_64)) {
            self = .intel
        } else {
            return nil
        }
    }
}

struct TrainingSetupStatus: Equatable {
    let clientInstalled: Bool
    let architecture: TrainingClientArchitecture?
    let username: String?

    var isComplete: Bool { clientInstalled && username != nil }
}

enum TrainingSetupFile {
    case client, login
}

private enum SetupError: LocalizedError {
    case invalidClient, invalidLogin, incompleteLogin

    var errorDescription: String? {
        switch self {
        case .invalidClient: return "Choose the macOS training client file from Leela Chess Zero."
        case .invalidLogin: return "Choose a valid lc0-training-client-config.json file."
        case .incompleteLogin: return "Enter a username without spaces and a training password."
        }
    }
}

private struct TrainingLogin: Codable {
    let user: String
    let password: String
    let host: String?

    enum CodingKeys: String, CodingKey {
        case user = "User", password = "Pass", host = "Localhost"
    }

    var account: TrainingAccount? {
        guard !password.isEmpty else { return nil }
        // Leela accepts username/client. Otherwise it combines the host name and GPU ID.
        let identity = user.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard let username = identity.first, !username.isEmpty else { return nil }
        let hostname = host.flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown"
        let clientName = identity.count == 2 && !identity[1].isEmpty ? String(identity[1]) : "\(hostname)_-1"
        return TrainingAccount(username: String(username), clientName: clientName)
    }

    static func read(from url: URL) throws -> Self {
        let file = url.resolvingSymlinksInPath()
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw SetupError.invalidLogin
        }
        let contents = try Data(contentsOf: file)
        return try JSONDecoder().decode(Self.self, from: contents)
    }
}

extension TrainingInstallation {
    func account() throws -> TrainingAccount {
        guard let login = try? TrainingLogin.read(from: login), let account = login.account else {
            throw TrainingError.missingLogin
        }
        return account
    }

    func setupStatus() -> TrainingSetupStatus {
        let executable = client.resolvingSymlinksInPath()
        let installed = FileManager.default.isExecutableFile(atPath: executable.path)
            && (try? executable.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        let credentials = try? TrainingLogin.read(from: login)
        return TrainingSetupStatus(clientInstalled: installed,
                                   architecture: installed ? TrainingClientArchitecture(executable: executable) : nil,
                                   username: credentials?.account == nil ? nil : credentials?.user)
    }

    func installClient(from selectedFile: URL) throws {
        try requireIdleClient()
        let source = selectedFile.resolvingSymlinksInPath()
        guard (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              TrainingClientArchitecture(executable: source) != nil else { throw SetupError.invalidClient }

        let files = FileManager.default
        let pending = try stagingFile()
        defer { try? files.removeItem(at: pending) }
        try files.copyItem(at: source, to: pending)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pending.path)
        try replace(client, with: pending)
    }

    func importLogin(from file: URL) throws {
        try requireIdleClient()
        guard let credentials = try? TrainingLogin.read(from: file), credentials.account != nil else {
            throw SetupError.invalidLogin
        }
        try writeLogin(credentials)
    }

    func saveLogin(username: String, password: String) throws {
        try requireIdleClient()
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = (try? TrainingLogin.read(from: login))?.host
        let credentials = TrainingLogin(user: user, password: password, host: host)
        guard !user.contains(where: \.isWhitespace), credentials.account != nil else {
            throw SetupError.incompleteLogin
        }
        try writeLogin(credentials)
    }

    private func stagingFile() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return folder.appendingPathComponent(".setup-\(UUID().uuidString)")
    }

    private func writeLogin(_ credentials: TrainingLogin) throws {
        let data = try JSONEncoder().encode(credentials)
        let pending = try stagingFile()
        let descriptor = open(pending.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { try? FileManager.default.removeItem(at: pending) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.close()
        try replace(login, with: pending)
    }

    private func replace(_ destination: URL, with pending: URL) throws {
        // Both files are on the same volume, so a failed install leaves the previous file intact.
        guard rename(pending.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
