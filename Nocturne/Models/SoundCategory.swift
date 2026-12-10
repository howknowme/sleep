import Foundation

/// The sound categories Nocturne reports. Raw values are persisted — do not rename them.
enum SoundCategory: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case sleepTalking
    case snoring
    case coughing
    case sneezing
    case laughterCrying
    case breathing
    case movement
    case doorFootsteps
    case loudNoise

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleepTalking: "Sleep talking"
        case .snoring: "Snoring"
        case .coughing: "Coughing"
        case .sneezing: "Sneezing"
        case .laughterCrying: "Laughter & crying"
        case .breathing: "Irregular breathing"
        case .movement: "Movement"
        case .doorFootsteps: "Door & footsteps"
        case .loudNoise: "Loud noise"
        }
    }

    var shortTitle: String {
        switch self {
        case .sleepTalking: "Talking"
        case .snoring: "Snoring"
        case .coughing: "Cough"
        case .sneezing: "Sneeze"
        case .laughterCrying: "Laugh/cry"
        case .breathing: "Breathing"
        case .movement: "Movement"
        case .doorFootsteps: "Door/steps"
        case .loudNoise: "Noise"
        }
    }

    /// SF Symbol name.
    var symbol: String {
        switch self {
        case .sleepTalking: "quote.bubble"
        case .snoring: "zzz"
        case .coughing: "lungs"
        case .sneezing: "wind"
        case .laughterCrying: "face.smiling"
        case .breathing: "waveform.path.ecg"
        case .movement: "bed.double"
        case .doorFootsteps: "door.left.hand.open"
        case .loudNoise: "speaker.wave.3"
        }
    }

    /// Baseline classifier confidence needed to count as an event at medium sensitivity.
    var baseThreshold: Double {
        switch self {
        case .sleepTalking: 0.60
        case .snoring: 0.55
        case .coughing: 0.60
        case .sneezing: 0.60
        case .laughterCrying: 0.65
        case .breathing: 0.55
        case .movement: 0.50
        case .doorFootsteps: 0.60
        case .loudNoise: 0.70
        }
    }

    /// Display order in lists and the chart.
    var sortIndex: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
