import Combine
import Foundation

struct ChessSquare: Hashable {
    private static let files = Array("abcdefgh")
    let index: Int

    init(index: Int) { self.index = index }

    init?(notation: String) {
        let bytes = Array(notation.utf8)
        guard bytes.count == 2, (97...104).contains(bytes[0]), (49...56).contains(bytes[1]) else { return nil }
        index = (56 - Int(bytes[1])) * 8 + Int(bytes[0]) - 97
    }

    var notation: String {
        String(Self.files[index % 8]) + String(8 - index / 8)
    }
}

struct ChessMove {
    let from: ChessSquare
    let to: ChessSquare
    let promotion: String?

    init?(coordinates: String) {
        guard coordinates.count == 4 || coordinates.count == 5,
              let origin = ChessSquare(notation: String(coordinates.prefix(2))),
              let destination = ChessSquare(notation: String(coordinates.dropFirst(2).prefix(2))) else { return nil }
        let piece = coordinates.count == 5 ? String(coordinates.suffix(1)) : nil
        if let piece, !["q", "r", "b", "n"].contains(piece) { return nil }
        from = origin
        to = destination
        promotion = piece
    }

    var title: String {
        let promoted = ["q": "Q", "r": "R", "b": "B", "n": "N"]
        let suffix = promotion.flatMap { promoted[$0] }.map { "=\($0)" } ?? ""
        return "\(from.notation)–\(to.notation)\(suffix)"
    }
}

struct ChessPiece {
    let kind: Character
    let white: Bool

    init?(_ symbol: Character) {
        guard let piece = symbol.lowercased().first, "prnbqk".contains(piece) else { return nil }
        kind = piece
        white = symbol.isUppercase
    }

    var glyph: String {
        switch kind {
        case "k": return "♚"
        case "q": return "♛"
        case "r": return "♜"
        case "b": return "♝"
        case "n": return "♞"
        default: return "♟"
        }
    }

    var spokenName: String {
        let color = white ? "White" : "Black"
        let names: [Character: String] = ["k": "king", "q": "queen", "r": "rook", "b": "bishop", "n": "knight", "p": "pawn"]
        return "\(color) \(names[kind] ?? "piece")"
    }
}

struct ChessPosition {
    let pieces: [ChessPiece?]
    let whiteToMove: Bool
    let turn: Int

    init?(fen: String) {
        let fields = fen.split(separator: " ")
        guard fields.count == 6, fields[1] == "w" || fields[1] == "b",
              let turnNumber = Int(fields[5]), turnNumber > 0 else { return nil }
        let ranks = fields[0].split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else { return nil }

        var board: [ChessPiece?] = []
        for rank in ranks {
            var row: [ChessPiece?] = []
            for symbol in rank {
                if let count = symbol.wholeNumberValue, (1...8).contains(count) {
                    row.append(contentsOf: repeatElement(nil, count: count))
                } else if let piece = ChessPiece(symbol) {
                    row.append(piece)
                } else {
                    return nil
                }
            }
            guard row.count == 8 else { return nil }
            board.append(contentsOf: row)
        }

        pieces = board
        whiteToMove = fields[1] == "w"
        turn = turnNumber
    }
}

enum LiveGameResult: String, Codable {
    case whiteWon = "whitewon"
    case blackWon = "blackwon"
    case draw, interrupted

    var title: String {
        switch self {
        case .whiteWon: return "White wins · 1–0"
        case .blackWon: return "Black wins · 0–1"
        case .draw: return "Draw · ½–½"
        case .interrupted: return "Game interrupted"
        }
    }
}

struct LivePly: Codable {
    let coordinates: String
    let fen: String
    let turn: Int
    let white: Bool

    var move: ChessMove? { ChessMove(coordinates: coordinates) }
}

struct LiveGameRecord: Codable, Identifiable {
    let id: String
    let startFEN: String
    var moves: [LivePly] = []
    var result: LiveGameResult?

    func position(at ply: Int) -> ChessPosition? {
        let fen = ply > 0 && ply <= moves.count ? moves[ply - 1].fen : startFEN
        return ChessPosition(fen: fen)
    }

    mutating func append(coordinates: String, fen: String) {
        guard let move = ChessMove(coordinates: coordinates),
              let prior = position(at: moves.count), let next = ChessPosition(fen: fen),
              prior.pieces[move.from.index]?.white == prior.whiteToMove,
              next.whiteToMove != prior.whiteToMove,
              next.turn == prior.turn + (prior.whiteToMove ? 0 : 1) else { return }
        moves.append(LivePly(coordinates: coordinates, fen: fen, turn: prior.turn, white: prior.whiteToMove))
    }
}

enum LiveGameEvent {
    case start(id: String, fen: String)
    case move(id: String, coordinates: String, fen: String)
    case end(id: String, result: LiveGameResult)

    init?(line: String) {
        guard line.hasPrefix("lc0live\t") else { return nil }
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard fields.count >= 4, !fields[2].isEmpty else { return nil }
        let id = String(fields[2])
        switch (fields[1], fields.count) {
        case ("start", 4): self = .start(id: id, fen: String(fields[3]))
        case ("move", 5): self = .move(id: id, coordinates: String(fields[3]), fen: String(fields[4]))
        case ("end", 4):
            guard let result = LiveGameResult(rawValue: String(fields[3])) else { return nil }
            self = .end(id: id, result: result)
        default: return nil
        }
    }
}

struct LiveBoardPreview: Equatable {
    let gameID: String
    let fen: String
    let lastMove: String?
    let plies: Int
}

@MainActor
final class LiveGameModel: ObservableObject {
    private struct ActiveBoard {
        let number: Int
        var game: LiveGameRecord
    }

    @Published private var active: [ActiveBoard] = []
    @Published private var lastSeen: LiveGameRecord?
    @Published private(set) var lastCompleted: LiveGameRecord?
    @Published private var review: LiveGameRecord?
    @Published private var selectedPly: Int?
    @Published private var focusedGameID: String?

    var game: LiveGameRecord? {
        let focused = active.first { $0.game.id == focusedGameID }?.game
        return review ?? focused ?? active.first?.game ?? lastSeen ?? lastCompleted
    }
    var ply: Int { min(selectedPly ?? game?.moves.count ?? 0, game?.moves.count ?? 0) }
    var isWatchingLive: Bool { review == nil && !active.isEmpty }
    var canFollow: Bool { review != nil && !active.isEmpty }
    var gamesInProgress: Int { active.count }
    var displayedBoardNumber: Int? {
        guard let id = game?.id else { return nil }
        return active.first { $0.game.id == id }?.number
    }

    var boardPreviews: [Int: LiveBoardPreview] {
        Dictionary(uniqueKeysWithValues: active.map { board in
            let game = board.game
            let last = game.moves.last
            return (board.number, LiveBoardPreview(gameID: game.id, fen: last?.fen ?? game.startFEN,
                                                   lastMove: last?.coordinates, plies: game.moves.count))
        })
    }

    func restore(_ game: LiveGameRecord?) {
        active.removeAll()
        focusedGameID = nil
        lastSeen = nil
        lastCompleted = game
        follow()
    }

    @discardableResult
    func consume(_ event: LiveGameEvent) -> LiveGameRecord? {
        switch event {
        case .start(let id, let fen):
            guard ChessPosition(fen: fen) != nil, !active.contains(where: { $0.game.id == id }) else { return nil }
            // The client can replace its engine when the server switches networks.
            let generation = id.prefix(while: { $0 != ":" })
            let previous = active.map(\.game.id).filter { $0.prefix(while: { $0 != ":" }) != generation }
            for oldID in previous { consume(.end(id: oldID, result: .interrupted)) }
            let occupied = Set(active.map(\.number))
            let number = active.indices.lazy.map { $0 + 1 }.first { !occupied.contains($0) } ?? active.count + 1
            active.append(ActiveBoard(number: number, game: LiveGameRecord(id: id, startFEN: fen)))
        case .move(let id, let coordinates, let fen):
            guard let index = active.firstIndex(where: { $0.game.id == id }) else { return nil }
            active[index].game.append(coordinates: coordinates, fen: fen)
            if review?.id == id { review = active[index].game }
        case .end(let id, let result):
            guard let index = active.firstIndex(where: { $0.game.id == id }) else { return nil }
            var ended = active.remove(at: index).game
            ended.result = result
            lastSeen = ended
            if review?.id == id || (review == nil && focusedGameID == id) { review = ended }
            if focusedGameID == id { focusedGameID = nil }
            if result != .interrupted {
                lastCompleted = ended
                return ended
            }
        }
        return nil
    }

    func interrupt() {
        for id in active.map(\.game.id) { consume(.end(id: id, result: .interrupted)) }
    }

    func focus(_ id: String) -> Bool {
        guard active.contains(where: { $0.game.id == id }) else { return false }
        focusedGameID = id
        follow()
        return true
    }

    func follow() {
        review = nil
        selectedPly = nil
    }

    func showCompleted() {
        guard let lastCompleted else { return }
        review = lastCompleted
        selectedPly = lastCompleted.moves.count
    }

    func select(_ index: Int) {
        guard let game, (0...game.moves.count).contains(index) else { return }
        review = game
        selectedPly = index
    }
}
