import SwiftUI

struct OverviewTrainingSignal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private let heights: [CGFloat] = [5, 8, 13, 17, 12, 8, 5]
    private let steps = Array(0...6) + Array((1...5).reversed())

    var body: some View {
        Group {
            if reduceMotion || scenePhase == .background {
                bars(highlight: 3)
            } else {
                PhaseAnimator(steps) { index in
                    bars(highlight: index)
                } animation: { _ in
                    .easeInOut(duration: 0.16)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(canvas.opacity(0.55), in: Capsule())
        .overlay { Capsule().strokeBorder(panelStroke) }
        .accessibilityHidden(true)
    }

    private func bars(highlight: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(heights.indices, id: \.self) { index in
                let distance = abs(index - highlight)
                Capsule()
                    .fill(mint.opacity(distance == 0 ? 0.94 : distance == 1 ? 0.57 : 0.27))
                    .frame(width: 3, height: heights[index])
            }
        }
    }
}

