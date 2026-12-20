import Foundation
import StrandTraining

struct LiftCoachNote: Equatable {
    enum Advice: Equatable {

        case addWeight(toKg: Double, byKg: Double, reps: Int)

        case addRep(weightKg: Double, reps: Int)

        case repeatTarget(weightKg: Double, reps: Int)
    }

    let advice: Advice

    let lastReps: [Int]

    static func make(lastSession: [Int: LiftSetCarry], item: LiftPlanItem, incrementKg: Double) -> LiftCoachNote? {
        let sets = lastSession.sorted { $0.key < $1.key }.map(\.value)
            .filter { ($0.weightKg ?? 0) > 0 && ($0.reps ?? 0) > 0 }
        guard let top = sets.compactMap(\.weightKg).max() else { return nil }

        let working = sets.filter { abs(($0.weightKg ?? 0) - top) < 0.01 }
        let reps = working.compactMap(\.reps)
        guard !reps.isEmpty else { return nil }

        let configured = item.routinePlan?.progression.flatMap { $0.policy == .off ? nil : $0 }

        let low = item.targetRepsLow ?? configured?.repsMin ?? (reps.min() ?? 8)
        let high = max(low, item.targetRepsHigh ?? configured?.repsMax ?? low + 2)
        let config: ProgressionConfiguration
        if let configured {
            config = configured
        } else {
            config = ProgressionConfiguration(policy: .doubleProgression, weightIncrementKg: incrementKg,
                                              repsMin: low, repsMax: high)
        }
        let target = Array(repeating: low, count: reps.count)
        let prescription = TrainingProgressionEngine.next(
            configuration: config,
            history: [ProgressionSession(weightKg: top, completedReps: reps, targetReps: target)],
            mode: .weightReps, currentWeightKg: top, currentReps: low)

        let weight = prescription.weightKg ?? top
        let advice: Advice
        switch prescription.reason {
        case .topOfRepRange, .successfulSession, .exceptionalAMRAP:
            guard weight > top + 0.001 else { return nil }
            advice = .addWeight(toKg: weight, byKg: weight - top, reps: prescription.reps ?? config.repsMin)
        case .addRepetition:
            advice = .addRep(weightKg: top, reps: prescription.reps ?? (reps.min() ?? low) + 1)
        case .repeatTarget, .stalledDeload:
            advice = .repeatTarget(weightKg: weight, reps: max(low, prescription.reps ?? low))
        default:
            return nil
        }
        return LiftCoachNote(advice: advice, lastReps: reps)
    }
}
