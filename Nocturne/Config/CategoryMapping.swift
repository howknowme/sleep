import Foundation

/// The single place that maps SoundAnalysis built-in classifier labels
/// (`SNClassifierIdentifier.version1`) to Nocturne categories.
///
/// Edit this table to tune what counts as what. Labels are matched
/// case-insensitively; labels that are not listed are ignored by the classifier
/// path (very loud unlisted sounds are still caught by the loudness detector and
/// reported as `.loudNoise`).
enum CategoryMapping {
    static let table: [String: SoundCategory] = [
        // Sleep talking
        "speech": .sleepTalking,
        "whispering": .sleepTalking,
        "shout": .sleepTalking,
        "yell": .sleepTalking,
        "humming": .sleepTalking,
        "mumbling": .sleepTalking,

        // Snoring
        "snoring": .snoring,

        // Coughing
        "cough": .coughing,
        "coughing": .coughing,
        "throat_clearing": .coughing,

        // Sneezing
        "sneeze": .sneezing,
        "sneezing": .sneezing,
        "nose_blowing": .sneezing,
        "sniff": .sneezing,

        // Laughter / crying
        "laughter": .laughterCrying,
        "giggling": .laughterCrying,
        "chuckle_chortle": .laughterCrying,
        "belly_laugh": .laughterCrying,
        "snicker": .laughterCrying,
        "baby_laughter": .laughterCrying,
        "crying_sobbing": .laughterCrying,
        "baby_crying": .laughterCrying,
        "screaming": .laughterCrying,

        // Breathing irregularities
        "gasp": .breathing,
        "breathing": .breathing,
        "sigh": .breathing,
        "wheeze": .breathing,
        "pant": .breathing,

        // Movement / rustling
        "rustling": .movement,
        "rustle": .movement,
        "crumpling_crinkling": .movement,
        "squeak": .movement,
        "zipper": .movement,
        "rub": .movement,

        // Door / footsteps
        "door": .doorFootsteps,
        "door_slam": .doorFootsteps,
        "knock": .doorFootsteps,
        "footsteps": .doorFootsteps,
        "person_walking": .doorFootsteps,
        "cupboard_open_or_close": .doorFootsteps,
        "drawer_open_or_close": .doorFootsteps,
        "door_sliding": .doorFootsteps,

        // Farts
        "fart": .flatulence,

        // Other loud noise
        "slam": .loudNoise,
        "thump_thud": .loudNoise,
        "bang": .loudNoise,
        "glass_breaking": .loudNoise,
        "shatter": .loudNoise,
        "dog_bark": .loudNoise,
        "dog": .loudNoise,
        "siren": .loudNoise,
        "car_horn": .loudNoise,
        "alarm_clock": .loudNoise,
        "thunder": .loudNoise,
        "fireworks": .loudNoise,
    ]

    /// Labels never treated as events.
    static let ignored: Set<String> = ["silence", "noise"]

    static func category(for label: String) -> SoundCategory? {
        let key = label.lowercased()
        guard !ignored.contains(key) else { return nil }
        return table[key]
    }

    /// Collapses raw label confidences into the best confidence per category.
    static func categoryScores(from labels: [(label: String, confidence: Double)]) -> [SoundCategory: Double] {
        var scores: [SoundCategory: Double] = [:]
        for item in labels {
            guard let category = category(for: item.label) else { continue }
            scores[category] = max(scores[category] ?? 0, item.confidence)
        }
        return scores
    }
}
