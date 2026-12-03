import AppKit
import SwiftUI

struct LiveGameView<SessionControls: View>: View {
    @ObservedObject var live: LiveGameModel
    let hasRunningSession: Bool
    let showBoardGrid: (() -> Void)?
    @ViewBuilder var sessionControls: () -> SessionControls

    private struct MoveCell: Identifiable {
        let id: Int
        let ply: LivePly
    }

    private struct Turn: Identifiable {
        let id: Int
        let white: MoveCell?
        let black: MoveCell?
    }

    var body: some View {
        GeometryReader { geometry in
            let boardControlsHeight: CGFloat = 78
            let gap: CGFloat = geometry.size.width < 740 ? 14 : 20
            let sidebarWidth = min(285, max(218, geometry.size.width * 0.27))
            let boardWidth = max(112, min(geometry.size.width - sidebarWidth - gap,
                                          geometry.size.height - boardControlsHeight))
            HStack(alignment: .top, spacing: gap) {
                boardPanel(width: boardWidth)
                VStack(alignment: .leading, spacing: 12) {
                    sessionControls()
                    movesPanel
                }
                .frame(width: sidebarWidth, height: min(geometry.size.height, boardWidth + boardControlsHeight))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var position: ChessPosition? { live.game?.position(at: live.ply) }

    private var lastMove: ChessMove? {
        guard let game = live.game, live.ply > 0 else { return nil }
        return game.moves[live.ply - 1].move
    }

    private var stateLabel: String {
        if let result = live.game?.result { return result.title }
        guard let position else { return "Waiting for the starting position" }
        let side = position.whiteToMove ? "White to move" : "Black to move"
        return live.isWatchingLive ? "Live · \(side)" : side
    }

    private func boardPanel(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                let prefix = showBoardGrid != nil ? live.displayedBoardNumber.map { "Game \($0) · " } ?? "" : ""
                Label(prefix + stateLabel, systemImage: live.isWatchingLive ? "dot.radiowaves.left.and.right" : "circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(live.isWatchingLive ? mint : muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityIdentifier("live-position-status")
                Spacer(minLength: 0)
                if let showBoardGrid {
                    Button(action: showBoardGrid) { Label("All Boards", systemImage: "square.grid.2x2") }
                        .buttonStyle(DashboardButton())
                        .fixedSize()
                        .accessibilityIdentifier("show-board-grid")
                }
            }
            .frame(width: width, height: 24)

            Chessboard(position: position, lastMove: lastMove)
                .frame(width: width, height: width)

            HStack(spacing: 8) {
                navigationButton("Previous move", icon: "chevron.left") { live.select(live.ply - 1) }
                    .disabled(live.ply == 0)
                    .accessibilityIdentifier("previous-ply")
                navigationButton("Next move", icon: "chevron.right") { live.select(live.ply + 1) }
                    .disabled(live.ply >= (live.game?.moves.count ?? 0))
                    .accessibilityIdentifier("next-ply")
                if let game = live.game {
                    Text(live.ply == 0 ? "Starting position" : "\(live.ply) of \(game.moves.count) half-moves")
                        .font(.caption)
                        .foregroundStyle(muted)
                        .monospacedDigit()
                        .accessibilityIdentifier("live-ply-counter")
                }
                Spacer(minLength: 0)
                if live.canFollow {
                    Button("Live") { live.follow() }
                        .buttonStyle(DashboardButton(primary: true))
                        .accessibilityIdentifier("follow-live")
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var movesPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Moves").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let archived = live.lastCompleted, archived.id != live.game?.id {
                    Button("Last Game") { live.showCompleted() }
                        .buttonStyle(DashboardButton())
                        .accessibilityIdentifier("show-last-game")
                }
            }

            if let game = live.game, !game.moves.isEmpty {
                HStack(spacing: 4) {
                    Text("#").frame(width: 29, alignment: .leading)
                    Text("White").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5)
                    Text("Black").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(muted)

                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(turns(for: game)) { turn in
                                HStack(spacing: 4) {
                                    Text("\(turn.id).")
                                        .font(.caption).foregroundStyle(muted).monospacedDigit()
                                        .frame(width: 29, alignment: .leading)
                                    moveCell(turn.white)
                                    moveCell(turn.black)
                                }
                                .id(turn.id)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: live.ply, initial: true) { _, ply in
                        if game.moves.indices.contains(ply - 1) {
                            scroll.scrollTo(game.moves[ply - 1].turn, anchor: .bottom)
                        }
                    }
                }
                .id(game.id)
                .accessibilityIdentifier("live-move-list")
            } else {
                Text(hasRunningSession ? "Moves will appear as Lc0 plays." : "Start training to watch the next game live.")
                    .font(.subheadline)
                    .foregroundStyle(muted)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surface, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(panelStroke) }
    }

    private func turns(for game: LiveGameRecord) -> [Turn] {
        let cells = game.moves.enumerated().map { MoveCell(id: $0.offset + 1, ply: $0.element) }
        let grouped = Dictionary(grouping: cells, by: { $0.ply.turn })
        return grouped.keys.sorted().map { turn in
            Turn(id: turn, white: grouped[turn]?.first(where: { $0.ply.white }),
                 black: grouped[turn]?.first(where: { !$0.ply.white }))
        }
    }

    @ViewBuilder
    private func moveCell(_ cell: MoveCell?) -> some View {
        if let cell, let move = cell.ply.move {
            Button { live.select(cell.id) } label: {
                Text(move.title)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(cell.id == live.ply ? canvas : ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 25, alignment: .leading)
                    .padding(.horizontal, 5)
                    .background(cell.id == live.ply ? mint : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Move \(cell.ply.turn), \(cell.ply.white ? "White" : "Black"), \(move.title)")
            .accessibilityAddTraits(cell.id == live.ply ? .isSelected : [])
        } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: 25).accessibilityHidden(true)
        }
    }

    private func navigationButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 12) }
            .buttonStyle(DashboardButton())
            .accessibilityLabel(label)
            .help(label)
    }
}

enum ChessboardAppearance {
    private static let pieceArt: [String: NSImage] = {
        let urls = Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: "ChessPieces/Classic") ?? []
        return urls.reduce(into: [:]) { images, url in
            images[url.deletingPathExtension().lastPathComponent] = NSImage(contentsOf: url)
        }
    }()

    static let light = Color(red: 0.83, green: 0.88, blue: 0.80)
    static let dark = Color(red: 0.30, green: 0.43, blue: 0.41)
    static let mark = Color(red: 0.98, green: 0.80, blue: 0.43)

    static func image(for piece: ChessPiece) -> NSImage? {
        pieceArt[(piece.white ? "w" : "b") + piece.kind.uppercased()]
    }
}

private struct Chessboard: View {
    let position: ChessPosition?
    let lastMove: ChessMove?
    private let rim = Color(red: 0.085, green: 0.15, blue: 0.13)
    private let files = Array("abcdefgh")

    var body: some View {
        GeometryReader { geometry in
            let rail: CGFloat = geometry.size.width < 260 ? 14 : 20
            let rimWidth: CGFloat = geometry.size.width < 260 ? 5 : 8
            let cell = (geometry.size.width - rail - rimWidth * 2) / 8
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(0..<8) { row in
                        Text("\(8 - row)").frame(width: rail, height: cell)
                    }
                }
                .font(.system(.caption2, design: .monospaced)).foregroundStyle(muted).accessibilityHidden(true)

                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(0..<8) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<8) { file in
                                    tile(row: row, file: file, cell: cell)
                                }
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.20)) }

                    HStack(spacing: 0) {
                        ForEach(files, id: \.self) { file in
                            Text(String(file)).frame(width: cell, height: rail)
                        }
                    }
                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(muted).accessibilityHidden(true)
                }
            }
            .padding(rimWidth)
        }
        .background(rim, in: RoundedRectangle(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(panelStroke) }
        .shadow(color: .black.opacity(0.23), radius: 12, x: 0, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chessboard")
        .accessibilityIdentifier("live-chessboard")
    }

    private func tile(row: Int, file: Int, cell: CGFloat) -> some View {
        let square = ChessSquare(index: row * 8 + file)
        let piece = position?.pieces[square.index]
        let isDestination = square == lastMove?.to
        let highlighted = square == lastMove?.from || isDestination
        let base = (row + file).isMultiple(of: 2) ? ChessboardAppearance.light : ChessboardAppearance.dark
        let mark = ChessboardAppearance.mark
        return ZStack {
            Rectangle().fill(base)
            if highlighted {
                Rectangle().fill(mark.opacity(isDestination ? 0.66 : 0.29))
                Rectangle().strokeBorder(mark.opacity(isDestination ? 1 : 0.77), lineWidth: isDestination ? 2 : 1)
                    .padding(1)
            }
            if let piece {
                if let artwork = ChessboardAppearance.image(for: piece) {
                    Image(nsImage: artwork)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: cell, height: cell)
                        .scaleEffect(0.90)
                } else {
                    Text(piece.glyph)
                        .font(.system(size: cell * 0.76))
                        .foregroundStyle(piece.white ? Color(white: 0.98) : Color(red: 0.068, green: 0.14, blue: 0.11))
                }
            }
        }
        .frame(width: cell, height: cell)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(square.notation), \(piece?.spokenName ?? "empty")\(highlighted ? ", last move" : "")")
        .accessibilityHidden(piece == nil && !highlighted)
    }
}
