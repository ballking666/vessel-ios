import CoreHaptics
import UIKit

@MainActor final class VesselHaptics {
    static let shared = VesselHaptics()
    static let preference = "vessel.haptics.enabled"
    enum Cue { case deposit, start, pause, finish, check, tab }
    private var engine: CHHapticEngine?

    func play(_ cue: Cue) {
        guard UserDefaults.standard.object(forKey: Self.preference) as? Bool ?? true else { return }
        if cue == .tab || cue == .check {
            UIImpactFeedbackGenerator(style: cue == .tab ? .soft : .light).impactOccurred()
            return
        }
        do {
            guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { fallback(cue); return }
            if engine == nil { engine = try CHHapticEngine() }
            guard let engine else { fallback(cue); return }
            try engine.start()
            let intensity: Float = cue == .pause ? 0.32 : 0.65
            let beat = CHHapticEvent(eventType: .hapticTransient, parameters: [
                .init(parameterID: .hapticIntensity, value: intensity),
                .init(parameterID: .hapticSharpness, value: 0.36)
            ], relativeTime: 0)
            var events = [beat]
            if cue == .deposit || cue == .finish {
                events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [
                    .init(parameterID: .hapticIntensity, value: 0.45)
                ], relativeTime: 0.10))
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            engine = nil
            fallback(cue)
        }
    }

    private func fallback(_ cue: Cue) {
        if cue == .deposit || cue == .finish { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        else { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }
}
