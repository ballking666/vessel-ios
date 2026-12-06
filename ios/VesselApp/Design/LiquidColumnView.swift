import SwiftUI

struct LiquidColumnView: View {
    let fill: LiquidFill
    let accent: VesselAccent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [VesselTheme.elevated, VesselTheme.canvas], startPoint: .leading, endPoint: .trailing))
            LiquidInk(ratio: fill.ratio, tones: accent.tones, quiet: reduceMotion)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: fill.ratio)
                .clipShape(Capsule()).padding(3)
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08), accent.tones[0].opacity(0.6)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4)
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.26)).frame(width: 2, height: proxy.size.height * 0.42)
                    .offset(x: proxy.size.width * 0.21, y: proxy.size.height * 0.13)
            }
            if fill.overflows {
                Image(systemName: "sparkles").font(.caption.bold()).foregroundStyle(VesselTheme.butter)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                    .padding(4).background(VesselTheme.elevated, in: Circle()).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("容器液位")
        .accessibilityValue(fill.overflows ? "超出预算" : "\(Int((fill.ratio * 100).rounded()))%")
    }
}

private struct LiquidInk: View, Animatable {
    var ratio: Double
    let tones: [Color]
    let quiet: Bool
    var animatableData: Double {
        get { ratio }
        set { ratio = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: quiet || ratio <= 0)) { timeline in
            Canvas { context, size in
                guard ratio > 0, size.width > 0 else { return }
                let phase = quiet ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 120) * .pi / 3
                let level = size.height * (1 - ratio)
                let rear = wave(size, level: level - 2, phase: -phase * 1.5, amplitude: 2.6)
                let front = wave(size, level: level, phase: phase, amplitude: 2.2)
                context.fill(rear, with: .color(tones[0].opacity(0.76)))
                context.fill(front, with: .linearGradient(Gradient(colors: tones), startPoint: CGPoint(x: 0, y: level),
                                                            endPoint: CGPoint(x: size.width * 0.8, y: size.height)))
                var water = context
                water.clip(to: front)
                for i in 0..<5 {
                    let travel = (phase / (4 * .pi) + Double(i) * 0.23).truncatingRemainder(dividingBy: 1)
                    let x = size.width * (0.25 + 0.48 * abs(sin(Double(i) + phase / 4)))
                    let y = size.height - (size.height - level) * travel
                    let radius = CGFloat(i % 2 + 1)
                    water.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                               with: .color(.white.opacity(0.3)))
                }
            }
        }
    }

    private func wave(_ size: CGSize, level: CGFloat, phase: Double, amplitude: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height + 1))
        for i in 0...28 {
            let fraction = Double(i) / 28
            let y = level + sin(fraction * 2 * .pi + phase) * amplitude
            path.addLine(to: CGPoint(x: size.width * fraction, y: y))
        }
        path.addLine(to: CGPoint(x: size.width, y: size.height + 1))
        path.closeSubpath()
        return path
    }
}
