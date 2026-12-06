import SwiftUI

struct LiquidColumnView: View {
    let fill: LiquidFill
    let accent: VesselAccent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var displayRatio: Double {
        guard fill.ratio > 0 else { return 0 }
        return max(0.11, fill.ratio)
    }

    var body: some View {
        ZStack {
            // Deep dark-glass inner chamber matching PC LiquidColumn
            Capsule()
                .fill(LinearGradient(colors: [VesselTheme.glassDark, Color(rgb: 0x161128)],
                                     startPoint: .leading, endPoint: .trailing))

            // Subtle ambient glow from liquid inside glass
            if displayRatio > 0 {
                Capsule()
                    .fill(RadialGradient(colors: [accent.primary.opacity(0.28), .clear],
                                         center: UnitPoint(x: 0.5, y: max(0.2, 1 - displayRatio * 0.6)),
                                         startRadius: 2, endRadius: 56))
                    .padding(2)
            }

            // Two-layer animated wave liquid + glowing meniscus rim + rising bubbles
            LiquidInk(ratio: displayRatio, tones: accent.tones, rim: accent.rimHighlight, quiet: reduceMotion)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: displayRatio)
                .clipShape(Capsule())
                .padding(3)

            // Frosted architectural glass border
            Capsule()
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.10), accent.tones[0].opacity(0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.3
                )

            // Left specular glass highlight strip
            GeometryReader { proxy in
                Capsule()
                    .fill(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.05)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 2.5, height: proxy.size.height * 0.52)
                    .offset(x: proxy.size.width * 0.19, y: proxy.size.height * 0.12)
            }

            if fill.overflows {
                Image(systemName: "sparkles")
                    .font(.caption2.bold())
                    .foregroundStyle(VesselTheme.butter)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                    .padding(4)
                    .background(VesselTheme.elevated, in: Circle())
                    .overlay(Circle().strokeBorder(VesselTheme.butter.opacity(0.5), lineWidth: 0.8))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 5)
            }
        }
        .shadow(color: displayRatio > 0 ? accent.primary.opacity(0.22) : .clear, radius: 10, y: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("容器液位")
        .accessibilityValue(fill.overflows ? "超出预算" : "\(Int((fill.ratio * 100).rounded()))%")
    }
}

private struct LiquidInk: View, Animatable {
    var ratio: Double
    let tones: [Color]
    let rim: Color
    let quiet: Bool

    var animatableData: Double {
        get { ratio }
        set { ratio = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: quiet || ratio <= 0)) { timeline in
            Canvas { context, size in
                guard ratio > 0, size.width > 0 else { return }
                let phase = quiet ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 120) * .pi / 2.8
                let level = size.height * (1 - ratio)
                let rear = wave(size, level: level - 2.2, phase: -phase * 1.4, amplitude: 2.8)
                let front = wave(size, level: level, phase: phase, amplitude: 2.4)
                let meniscus = waveLine(size, level: level, phase: phase, amplitude: 2.4)

                // Back wave (translucent top highlight)
                context.fill(rear, with: .color(tones[0].opacity(0.45)))

                // Main vertical twilight gradient body
                context.fill(front, with: .linearGradient(Gradient(colors: tones),
                                                          startPoint: CGPoint(x: 0, y: level),
                                                          endPoint: CGPoint(x: size.width * 0.6, y: size.height)))

                // Signature PC Vessel glowing meniscus rim line
                context.stroke(meniscus, with: .color(rim.opacity(0.88)), lineWidth: 1.5)

                // Rising translucent bubbles clipped inside front liquid
                var water = context
                water.clip(to: front)
                for i in 0..<5 {
                    let travel = (phase / (4 * .pi) + Double(i) * 0.23).truncatingRemainder(dividingBy: 1)
                    let x = size.width * (0.24 + 0.50 * abs(sin(Double(i) * 1.3 + phase / 4)))
                    let y = size.height - (size.height - level) * travel
                    let radius = CGFloat(i % 2 == 0 ? 1.8 : 1.1)
                    water.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                               with: .color(.white.opacity(0.36)))
                }
            }
        }
    }

    private func wave(_ size: CGSize, level: CGFloat, phase: Double, amplitude: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height + 2))
        for i in 0...28 {
            let fraction = Double(i) / 28
            let y = level + sin(fraction * 2 * .pi + phase) * amplitude
            path.addLine(to: CGPoint(x: size.width * fraction, y: y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height + 2))
        path.closeSubpath()
        return path
    }

    private func waveLine(_ size: CGSize, level: CGFloat, phase: Double, amplitude: Double) -> Path {
        var path = Path()
        for i in 0...28 {
            let fraction = Double(i) / 28
            let pt = CGPoint(x: size.width * fraction, y: level + sin(fraction * 2 * .pi + phase) * amplitude)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
}
