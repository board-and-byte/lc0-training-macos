import SwiftUI

struct LiveGameGrid: View {
    let live: LiveGameModel
    let boardCount: Int
    let openBoard: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = 12
            let columns = boardCount <= 4 ? boardCount : boardCount <= 6 ? 3 : 4
            let rows = (boardCount + columns - 1) / columns
            let widthLimit = (geometry.size.width - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let heightLimit = (geometry.size.height - CGFloat(rows - 1) * gap) / CGFloat(rows) - 26
            let tileWidth = max(24, min(widthLimit, max(110, heightLimit), 350))
            let tracks = Array(repeating: GridItem(.fixed(tileWidth), spacing: gap, alignment: .top), count: columns)

            ScrollView {
                TimelineView(.animation(minimumInterval: 0.5, paused: scenePhase == .background)) { _ in
                    let previews = live.boardPreviews
                    LazyVGrid(columns: tracks, spacing: gap) {
                        ForEach(1...boardCount, id: \.self) { number in
                            board(number: number, width: tileWidth, preview: previews[number])
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 1)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityIdentifier("live-board-grid")
    }

    private func board(number: Int, width: CGFloat, preview: LiveBoardPreview?) -> some View {
        let progress = preview.map { $0.plies == 1 ? "1 half-move" : "\($0.plies.formatted(.number.locale(dashboardLocale))) half-moves" } ?? "Waiting"
        return Button {
            if let preview { openBoard(preview.gameID) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("Game \(number)").font(.caption.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(progress)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(muted)
                    if preview != nil {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8, weight: .semibold)).foregroundStyle(mint)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)

                MiniChessboard(preview: preview)
                    .equatable()
                    .frame(width: width - 16, height: width - 16)
                    .clipShape(.rect(cornerRadius: 6))
                    .accessibilityHidden(true)
            }
            .padding(8)
            .frame(width: width)
            .background(surface, in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(panelStroke) }
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .disabled(preview == nil)
        .help(preview != nil ? "Open Game \(number)" : "Waiting for a game")
        .accessibilityLabel("Game \(number)")
        .accessibilityValue(progress)
        .accessibilityIdentifier("parallel-board-\(number)")
    }
}

private struct MiniChessboard: View, Equatable {
    let preview: LiveBoardPreview?

    var body: some View {
        let position = preview.flatMap { ChessPosition(fen: $0.fen) }
        let lastMove = preview?.lastMove.flatMap(ChessMove.init(coordinates:))
        Canvas(opaque: true, rendersAsynchronously: true) { context, size in
            let cell = size.width / 8
            let light = position == nil ? panelStroke : ChessboardAppearance.light
            let dark = position == nil ? canvas : ChessboardAppearance.dark
            let mark = ChessboardAppearance.mark
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))

            for index in 0..<64 {
                let row = index / 8
                let file = index % 8
                let tile = CGRect(x: CGFloat(file) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                if !(row + file).isMultiple(of: 2) {
                    context.fill(Path(tile), with: .color(dark))
                }
                if index == lastMove?.to.index || index == lastMove?.from.index {
                    context.fill(Path(tile), with: .color(mark.opacity(index == lastMove?.to.index ? 0.74 : 0.38)))
                    context.stroke(Path(tile.insetBy(dx: 0.5, dy: 0.5)), with: .color(mark), lineWidth: 1)
                }
                if let piece = position?.pieces[index] {
                    if let artwork = ChessboardAppearance.image(for: piece) {
                        context.draw(Image(nsImage: artwork), in: tile.insetBy(dx: cell * 0.05, dy: cell * 0.05))
                    } else {
                        let glyph = Text(piece.glyph).font(.system(size: cell * 0.76))
                            .foregroundColor(piece.white ? .white : .black)
                        context.draw(glyph, at: CGPoint(x: tile.midX, y: tile.midY))
                    }
                }
            }
        }
    }
}
