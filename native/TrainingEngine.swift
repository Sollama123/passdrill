import Foundation

// MARK: - Goals and difficulty

struct TrainingGoals: Equatable {
    var visible: Int
    var memory: Int
    var total: Int { visible + memory }
}

enum TrainingDifficulty: String, CaseIterable {
    case quick, normal, focused, intensive, extreme, custom

    var title: String {
        switch self {
        case .quick: return "Quick"
        case .normal: return "Normal"
        case .focused: return "Focused"
        case .intensive: return "Intensive"
        case .extreme: return "Extreme"
        case .custom: return "Custom"
        }
    }

    var subtitle: String {
        switch self {
        case .quick: return "2 visible · 3 memory · 5 total"
        case .normal: return "3 visible · 7 memory · 10 total"
        case .focused: return "5 visible · 10 memory · 15 total"
        case .intensive: return "5 visible · 20 memory · 25 total"
        case .extreme: return "10 visible · 40 memory · 50 total"
        case .custom: return "Your own repetition counts"
        }
    }

    /// nil for `.custom` (read from the custom controls instead).
    var preset: TrainingGoals? {
        switch self {
        case .quick: return TrainingGoals(visible: 2, memory: 3)
        case .normal: return TrainingGoals(visible: 3, memory: 7)
        case .focused: return TrainingGoals(visible: 5, memory: 10)
        case .intensive: return TrainingGoals(visible: 5, memory: 20)
        case .extreme: return TrainingGoals(visible: 10, memory: 40)
        case .custom: return nil
        }
    }

    static let visibleRange = 0...50
    static let memoryRange = 1...100
    static let defaultVisible = 5
    static let defaultMemory = 10

    static func clampedVisible(_ value: Int) -> Int { min(max(value, visibleRange.lowerBound), visibleRange.upperBound) }
    static func clampedMemory(_ value: Int) -> Int { min(max(value, memoryRange.lowerBound), memoryRange.upperBound) }
}

// MARK: - Options

enum HintStyle: String, CaseIterable {
    case first, last, firstAndLast, groupStarts, reveal2, reveal5

    var title: String {
        switch self {
        case .first: return "Show first character"
        case .last: return "Show last character"
        case .firstAndLast: return "Show first and last characters"
        case .groupStarts: return "Show first character of each group"
        case .reveal2: return "Reveal for 2 seconds"
        case .reveal5: return "Reveal for 5 seconds"
        }
    }
}

struct TrainingOptions: Equatable {
    var resetOnMistake: Bool = true
    var allowBackspace: Bool = true
    var autoSubmit: Bool = false
    var hideAfterVisible: Bool = true
    var maskTyped: Bool = true
    var showMistakes: Bool = true
    var sound: Bool = false
    var haptics: Bool = true
    var autoForgetOnCompletion: Bool = true
    var strictMode: Bool = false
    var unlimitedPractice: Bool = false
    var askBeforeForgetting: Bool = false
    var confirmBeforeReplacing: Bool = true
    var keyboardOnly: Bool = false
    var hintStyle: HintStyle = .first

    /// Strict mode overrides the individual switches it contradicts.
    var effectiveResetOnMistake: Bool { strictMode || resetOnMistake }
    var effectiveAllowBackspace: Bool { strictMode ? false : allowBackspace }
    var effectiveAutoSubmit: Bool { autoSubmit }
}

enum AttemptOutcome: Equatable {
    case correct(completed: Bool)
    case hintedCorrect
    case incorrect
}

// MARK: - Engine

/// Pure training state. The view owns the secret; the engine only counts.
final class TrainingEngine {
    private(set) var visibleGoal: Int
    private(set) var memoryGoal: Int

    private(set) var visibleCorrect = 0
    private(set) var memoryCorrect = 0

    private(set) var totalAttempts = 0
    private(set) var totalCorrect = 0
    private(set) var totalMistakes = 0
    private(set) var consecutiveCorrect = 0
    private(set) var bestConsecutiveCorrect = 0

    private(set) var hintPending = false
    private(set) var completed = false

    var options: TrainingOptions

    init(goals: TrainingGoals, options: TrainingOptions = TrainingOptions()) {
        self.visibleGoal = max(0, goals.visible)
        self.memoryGoal = max(1, goals.memory)
        self.options = options
    }

    var totalGoal: Int { visibleGoal + memoryGoal }
    /// Goal-credited repetitions. Raw counters may exceed a goal after it is
    /// lowered or in unlimited practice; displays never show excess credit.
    var creditedVisible: Int { min(visibleCorrect, visibleGoal) }
    var creditedMemory: Int { min(memoryCorrect, memoryGoal) }
    var totalEarned: Int { creditedVisible + creditedMemory }
    var remaining: Int { max(0, visibleGoal - visibleCorrect) + max(0, memoryGoal - memoryCorrect) }
    var hasReachedGoals: Bool { visibleCorrect >= visibleGoal && memoryCorrect >= memoryGoal }
    var progress: Double {
        guard totalGoal > 0 else { return 0 }
        return min(1, Double(totalEarned) / Double(totalGoal))
    }
    var progressPercent: Int { Int((progress * 100).rounded()) }
    var accuracyPercent: Int {
        guard totalAttempts > 0 else { return 100 }
        return Int((Double(totalCorrect) / Double(totalAttempts) * 100).rounded())
    }

    /// Reconciles completion after goals or options change outside an attempt.
    func reconcileCompletion() {
        completed = hasReachedGoals && !options.unlimitedPractice
    }

    func updateGoals(_ goals: TrainingGoals) {
        visibleGoal = max(0, goals.visible)
        memoryGoal = max(1, goals.memory)
        reconcileCompletion()
    }

    /// Start (or restart) practice with the current goals. Does not touch the secret.
    func start() {
        visibleCorrect = 0
        memoryCorrect = 0
        totalAttempts = 0
        totalCorrect = 0
        totalMistakes = 0
        consecutiveCorrect = 0
        bestConsecutiveCorrect = 0
        hintPending = false
        completed = false
    }

    /// A hint or reveal breaks the memory combo when "require consecutive
    /// correct memory attempts" is on. It never removes visible progress.
    func recordHint(passwordVisible: Bool) {
        guard !passwordVisible else { return }
        hintPending = true
        if options.effectiveResetOnMistake {
            memoryCorrect = 0
            consecutiveCorrect = 0
        }
    }

    func recordReveal(passwordVisible: Bool) {
        // Showing the password means the next hidden attempt is not blind.
        guard !passwordVisible else { return }
        recordHint(passwordVisible: false)
    }

    @discardableResult
    func attempt(correct: Bool, passwordVisible: Bool) -> AttemptOutcome {
        totalAttempts += 1
        let wasHinted = hintPending
        hintPending = false

        if correct {
            totalCorrect += 1

            if passwordVisible {
                visibleCorrect = min(visibleGoal, visibleCorrect + 1)
                consecutiveCorrect = 0
            } else if wasHinted {
                if options.effectiveResetOnMistake {
                    memoryCorrect = 0
                    consecutiveCorrect = 0
                }
                return .hintedCorrect
            } else {
                // A blind correct attempt earns exactly one repetition. It fills
                // the memory goal first; if the password was hidden before the
                // visible goal was reached, further blind attempts fill the
                // remaining visible slots instead of dead-ending (or awarding
                // unearned reps).
                if memoryCorrect < memoryGoal {
                    memoryCorrect += 1
                } else if visibleCorrect < visibleGoal {
                    visibleCorrect += 1
                } else {
                    memoryCorrect += 1 // only reached in unlimited practice beyond the goals
                }
                consecutiveCorrect += 1
                bestConsecutiveCorrect = max(bestConsecutiveCorrect, consecutiveCorrect)
            }

            let reached = visibleCorrect >= visibleGoal && memoryCorrect >= memoryGoal
            if reached && !options.unlimitedPractice {
                completed = true
                return .correct(completed: true)
            }
            return .correct(completed: false)
        } else {
            totalMistakes += 1
            consecutiveCorrect = 0

            if options.effectiveResetOnMistake {
                if passwordVisible {
                    visibleCorrect = 0
                } else {
                    memoryCorrect = 0
                }
                consecutiveCorrect = 0
            }
            return .incorrect
        }
    }
}
