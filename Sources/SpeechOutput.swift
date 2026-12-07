import UIKit
import AudioToolbox

/// Silent, non-visual cues only — no speech, no listening. Just a light
/// haptic tap so you can feel that something happened without looking.
final class HapticCue {
    func tap(_ kind: Kind) {
        let generator = UIImpactFeedbackGenerator(style: kind == .heard ? .light : .medium)
        generator.impactOccurred()
    }

    enum Kind { case heard, answered }
}
