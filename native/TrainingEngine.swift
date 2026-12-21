import Foundation

/// The drill: copy it, recall it as the cues fade, recall it clean, then recall
/// it once more after a pause. The engine only counts; it never sees the secret.
struct TrainingEngine {
    enum Stage: Equatable {
        case copy                 // password visible
        case fade(step: Int)      // the last `hiddenChunks` chunks hidden
        case recall               // all hidden, several in a row
        case wait                 // pause before the delayed check
        case delayed              // one recall after the pause
        case learned
    }

    static let copyGoal = 2
    static let recallGoal = 3
    static let pause: TimeInterval = 60

    let chunkCount: Int
    let fadeSteps: Int
    private(set) var stage = Stage.copy
    private(set) var streak = 0
    private(set) var attempts = 0
    private(set) var mistakes = 0
    private(set) var delayedCheckPassed = false
    private(set) var peeked = false
    private var missesInRow = 0

    init(chunkCount: Int) {
        self.chunkCount = max(1, chunkCount)
        fadeSteps = min(self.chunkCount - 1, 3)
    }

    var hiddenChunks: Int {
        switch stage {
        case .copy: return 0
        case .fade(let step): return (chunkCount * step + fadeSteps) / (fadeSteps + 1)
        default: return chunkCount
        }
    }

    /// Completed steps out of `totalSteps`, for the progress bar.
    var stepsDone: Int {
        switch stage {
        case .copy: return streak
        case .fade(let step): return Self.copyGoal + step - 1
        case .recall: return Self.copyGoal + fadeSteps + streak
        case .wait, .delayed: return totalSteps - 1
        case .learned: return totalSteps
        }
    }
    var totalSteps: Int { Self.copyGoal + fadeSteps + Self.recallGoal + 1 }

    /// The next attempt will not count, because the password was shown.
    mutating func peek() {
        guard stage != .copy, stage != .wait, stage != .learned else { return }
        peeked = true
        if stage == .recall { streak = 0 }
    }

    mutating func attempt(correct: Bool) {
        guard stage != .wait, stage != .learned else { return }
        attempts += 1
        let assisted = peeked
        peeked = false
        guard correct else { return miss() }
        missesInRow = 0
        if assisted { return }
        switch stage {
        case .copy:
            streak += 1
            if streak == Self.copyGoal { enter(fadeSteps > 0 ? .fade(step: 1) : .recall) }
        case .fade(let step):
            enter(step < fadeSteps ? .fade(step: step + 1) : .recall)
        case .recall:
            streak += 1
            if streak == Self.recallGoal { enter(.wait) }
        case .delayed:
            delayedCheckPassed = true
            enter(.learned)
        case .wait, .learned:
            break
        }
    }

    /// Two misses in a row bring back one level of cues.
    private mutating func miss() {
        mistakes += 1
        missesInRow += 1
        streak = 0
        if stage == .delayed { return enter(.recall) }
        guard missesInRow >= 2 else { return }
        switch stage {
        case .fade(let step): enter(step > 1 ? .fade(step: step - 1) : .copy)
        case .recall: enter(fadeSteps > 0 ? .fade(step: fadeSteps) : .copy)
        default: break
        }
    }

    mutating func endPause() { if stage == .wait { enter(.delayed) } }

    mutating func skipDelayedCheck() { if stage == .wait || stage == .delayed { enter(.learned) } }

    private mutating func enter(_ next: Stage) {
        stage = next
        streak = 0
        missesInRow = 0
        peeked = false
    }

    /// Split a password into memorable pieces: after each separator for phrases,
    /// otherwise in fours (never leaving a single character on its own).
    static func chunks(_ secret: [UInt8], isPhrase: Bool) -> [Range<Int>] {
        let separators = Set(" -_.".utf8)
        var result: [Range<Int>] = []
        var start = 0
        if isPhrase {
            for i in secret.indices where separators.contains(secret[i]) && i + 1 < secret.count {
                result.append(start..<(i + 1))
                start = i + 1
            }
        }
        if result.isEmpty {
            while secret.count - start > 5 {
                result.append(start..<(start + 4))
                start += 4
            }
        }
        if start < secret.count { result.append(start..<secret.count) }
        return result
    }
}
