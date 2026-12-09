import Foundation
import SwiftData

/// Copies Hevy workouts and routines into the local SwiftData store.
/// Items already imported (matched by Hevy ID) are skipped, so it is safe to run again.
@MainActor
struct HevyImporter {
    let context: ModelContext
    private var exercisesByName: [String: Exercise] = [:]

    struct Result {
        var workouts = 0
        var routines = 0
        var newExercises = 0
    }

    init(context: ModelContext) {
        self.context = context
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        for exercise in all {
            exercisesByName[Self.key(exercise.name)] = exercise
        }
    }

    mutating func importAll(workouts: [HevyWorkout], routines: [HevyRoutine]) throws -> Result {
        var result = Result()
        let before = exercisesByName.count

        let existingWorkoutIDs = Set(((try? context.fetch(FetchDescriptor<Workout>())) ?? []).compactMap(\.hevyID))
        for hevy in workouts where !existingWorkoutIDs.contains(hevy.id) {
            importWorkout(hevy)
            result.workouts += 1
        }

        let existingRoutineIDs = Set(((try? context.fetch(FetchDescriptor<Routine>())) ?? []).compactMap(\.hevyID))
        for hevy in routines where !existingRoutineIDs.contains(hevy.id) {
            importRoutine(hevy)
            result.routines += 1
        }

        result.newExercises = exercisesByName.count - before
        try context.save()
        return result
    }

    private mutating func importWorkout(_ hevy: HevyWorkout) {
        let workout = Workout(name: hevy.title, startedAt: hevy.startTime)
        workout.endedAt = hevy.endTime ?? hevy.startTime
        workout.hevyID = hevy.id
        context.insert(workout)

        for (order, hevyExercise) in hevy.exercises.sorted(by: { $0.index < $1.index }).enumerated() {
            let entry = WorkoutExercise(order: order)
            context.insert(entry)
            entry.exercise = exercise(named: hevyExercise.title)
            entry.workout = workout

            for (setOrder, hevySet) in hevyExercise.sets.sorted(by: { $0.index < $1.index }).enumerated() {
                let set = WorkoutSet(order: setOrder, weight: hevySet.weightKg ?? 0, reps: hevySet.reps ?? 0)
                set.isDone = true
                context.insert(set)
                set.entry = entry
            }
        }
    }

    private mutating func importRoutine(_ hevy: HevyRoutine) {
        let routine = Routine(name: hevy.title)
        if let created = hevy.createdAt { routine.createdAt = created }
        routine.hevyID = hevy.id
        context.insert(routine)

        for (order, hevyExercise) in hevy.exercises.sorted(by: { $0.index < $1.index }).enumerated() {
            let item = RoutineItem(order: order, setCount: max(hevyExercise.sets.count, 1))
            context.insert(item)
            item.exercise = exercise(named: hevyExercise.title)
            item.routine = routine
        }
    }

    // MARK: - Exercise matching

    /// Finds a library exercise for a Hevy title such as "Bench Press (Barbell)",
    /// or creates a custom one.
    private mutating func exercise(named title: String) -> Exercise {
        let (base, equipmentWord) = Self.split(title)
        var candidates = [title, base]
        if let equipmentWord { candidates.append("\(equipmentWord) \(base)") }

        for candidate in candidates {
            if let match = exercisesByName[Self.key(candidate)] { return match }
        }

        let equipment = equipmentWord.flatMap { Equipment(rawValue: $0.lowercased()) } ?? .other
        let exercise = Exercise(name: title, muscle: .fullBody, equipment: equipment, isCustom: true)
        context.insert(exercise)
        exercisesByName[Self.key(title)] = exercise
        return exercise
    }

    /// "Bench Press (Barbell)" -> ("Bench Press", "Barbell")
    static func split(_ title: String) -> (base: String, equipment: String?) {
        guard title.hasSuffix(")"), let open = title.lastIndex(of: "(") else {
            return (title, nil)
        }
        let base = title[..<open].trimmingCharacters(in: .whitespaces)
        let inner = title[title.index(after: open)..<title.index(before: title.endIndex)]
            .trimmingCharacters(in: .whitespaces)
        return (base, inner.isEmpty ? nil : inner)
    }

    static func key(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
