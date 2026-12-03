import AppKit
import Combine
import SwiftUI

struct TrainingLogo: View {
    let running: Bool
    let confirmationEvent: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var power = LogoPower()

    private static let artwork = Bundle.main.url(forResource: "LC0-Logo", withExtension: "jpg")
        .flatMap(NSImage.init(contentsOf:))
    // The three windows fall in the gaps between the original letters.
    private let letterWidths = [0.39, 0.23, 0.38]
    private let red = Color(red: 1, green: 0.14, blue: 0.20)
    private let background = Color(red: 0.041, green: 0.020, blue: 0.024)

    private var animates: Bool { !reduceMotion && scenePhase == .active }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.width * 1.02, size.height * 2)
            ZStack {
                background
                ambientLight(radius: size.width * 0.53)
                scanLines
                if animates {
                    confirmationLight(radius: size.width * 0.58)
                }
                if let artwork = Self.artwork {
                    display(artwork, side: side)
                    if animates && running {
                        reflection(artwork, side: side)
                    }
                } else {
                    wordmark(fontSize: min(size.width * 0.22, size.height * 0.53))
                }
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
        .accessibilityLabel("Lc0 logo")
        .accessibilityIdentifier("training-logo")
        .task(id: animates) { if animates { await power.turnOn() } }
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

    private var scanLines: some View {
        Canvas { context, size in
            var lines = Path()
            for y in stride(from: 3.0, to: size.height, by: 5) {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(red.opacity(0.065)), lineWidth: 0.5)
        }
    }

    private func display(_ artwork: NSImage, side: CGFloat) -> some View {
        logoImage(artwork, side: side)
            .mask {
                HStack(spacing: 0) {
                    ForEach(letterWidths.indices, id: \.self) { index in
                        Rectangle()
                            .frame(width: side * letterWidths[index])
                            .opacity(!animates || index < power.litLetters ? 1 : 0.17)
                    }
                }
            }
            .blendMode(.screen)
    }

    private func wordmark(fontSize: CGFloat) -> some View {
        HStack(spacing: fontSize * 0.035) {
            ForEach(Array("Lc0".enumerated()), id: \.offset) { index, letter in
                Text(String(letter))
                    .opacity(!animates || index < power.litLetters ? 1 : 0.17)
            }
        }
        .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
        .foregroundStyle(red.gradient)
        .shadow(color: red.opacity(0.45), radius: fontSize * 0.15)
        .accessibilityHidden(true)
    }

    private func reflection(_ artwork: NSImage, side: CGFloat) -> some View {
        PhaseAnimator([false, true]) { reachesRight in
            Rectangle()
                .fill(.linearGradient(colors: [.clear, Color(red: 1, green: 0.68, blue: 0.49), .clear],
                                      startPoint: .leading, endPoint: .trailing))
                .frame(width: side * 0.26, height: side * 0.58)
                .rotationEffect(.degrees(17))
                .offset(x: side * (reachesRight ? 0.61 : -0.61))
        } animation: { reachesRight in
            .linear(duration: reachesRight ? 4.8 : 0)
        }
        .frame(width: side, height: side)
        .mask { logoImage(artwork, side: side).luminanceToAlpha() }
        .blendMode(.plusLighter)
    }

    private func confirmationLight(radius: CGFloat) -> some View {
        glow(strength: 0.37, radius: radius)
            .phaseAnimator([0, 1, 2], trigger: confirmationEvent) { light, step in
                light.opacity(step == 1 ? 1 : 0)
            } animation: { step in
                .easeOut(duration: step == 1 ? 0.17 : 0.74)
            }
    }

    private func logoImage(_ artwork: NSImage, side: CGFloat) -> some View {
        Image(nsImage: artwork)
            .resizable()
            .interpolation(.high)
            .frame(width: side, height: side)
    }
}

@MainActor
private final class LogoPower: ObservableObject {
    @Published private(set) var litLetters = 0

    func turnOn() async {
        for digit in 1...3 where digit > litLetters {
            do { try await Task.sleep(for: .milliseconds(115)) }
            catch { return }
            withAnimation(.easeOut(duration: 0.24)) { litLetters = digit }
        }
    }
}
