import AppKit
import SwiftUI

struct TrainingLogo: View {
    let running: Bool
    let confirmationEvent: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private static let artwork = Bundle.main.url(forResource: "BoardAndByte", withExtension: "png")
        .flatMap(NSImage.init(contentsOf:))
    private let red = Color(red: 1, green: 0.14, blue: 0.20)
    private let background = Color(red: 0.076, green: 0.079, blue: 0.092)

    private var animates: Bool { !reduceMotion && scenePhase == .active }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.width * 0.42, size.height * 0.78)
            ZStack {
                background
                ambientLight(radius: size.width * 0.53)
                if animates {
                    confirmationLight(radius: size.width * 0.58)
                }
                HStack(spacing: side * 0.13) {
                    if let artwork = Self.artwork {
                        Image(nsImage: artwork)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: side, height: side)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(.white.opacity(0.09))
                            }
                    }
                    Text("Board & Byte")
                        .font(.system(size: min(34, side * 0.23), weight: .semibold))
                        .tracking(-0.6)
                        .foregroundStyle(Color(red: 0.98, green: 0.96, blue: 0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 14)
            }
            .frame(width: size.width, height: size.height)
        }
        .clipShape(.rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.linearGradient(colors: [red.opacity(0.39), red.opacity(0.10), red.opacity(0.22)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Board & Byte")
        .accessibilityIdentifier("training-logo")
    }

    @ViewBuilder
    private func ambientLight(radius: CGFloat) -> some View {
        if animates && running {
            PhaseAnimator([0.13, 0.29]) { strength in
                glow(strength: strength, radius: radius)
            } animation: { _ in .easeInOut(duration: 2.6) }
        } else {
            glow(strength: running ? 0.20 : 0.13, radius: radius)
        }
    }

    private func glow(strength: Double, radius: CGFloat) -> some View {
        RadialGradient(stops: [
            .init(color: red.opacity(strength), location: 0),
            .init(color: red.opacity(strength * 0.35), location: 0.58),
            .init(color: .clear, location: 1)
        ], center: .center, startRadius: 10, endRadius: radius)
    }

    private func confirmationLight(radius: CGFloat) -> some View {
        glow(strength: 0.37, radius: radius)
            .phaseAnimator([0, 1, 2], trigger: confirmationEvent) { light, step in
                light.opacity(step == 1 ? 1 : 0)
            } animation: { step in
                .easeOut(duration: step == 1 ? 0.17 : 0.74)
            }
    }
}
