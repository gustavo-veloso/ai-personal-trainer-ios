import Foundation

public enum ManualWorkoutError: Error, Equatable {
    case invalidPlan, invalidInput, duplicateExercise, activeWorkout, noWorkout
    case pendingRest, setAlreadyConfirmed, invalidRestTime, incompleteSession, invalidState
}

public struct ManualExercisePlan: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let variant: ExerciseVariantReference
    public let stationName: String?
    public let sets: Int
    public let minReps: Int
    public let maxReps: Int
    public let rest: RestTarget
    public let catalogVersion: Int

    public init(id: UUID = UUID(), variant: ExerciseVariantReference, stationName: String?,
                sets: Int, minReps: Int, maxReps: Int, rest: RestTarget) throws {
        self.id = id
        self.variant = variant
        self.stationName = stationName
        self.sets = sets
        self.minReps = minReps
        self.maxReps = maxReps
        self.rest = rest
        self.catalogVersion = ExerciseCatalog.version
        try validate()
    }

    public func validate() throws {
        guard (1...6).contains(sets), (1...200).contains(minReps),
              (minReps...200).contains(maxReps), (1...1800).contains(rest.seconds),
              stationName.map({ !$0.isEmpty && $0.count <= 100 }) ?? true,
              (stationName == nil) == (variant.equipmentStationID == nil),
              catalogVersion == ExerciseCatalog.version,
              let exercise = ExerciseCatalog.all.first(where: { $0.id == variant.id }),
              exercise.loadBasis == variant.loadBasis else { throw ManualWorkoutError.invalidPlan }
        if !exercise.requiresKnownStation && stationName != nil { throw ManualWorkoutError.invalidPlan }
    }
}

public extension CatalogExercise {
    var requiresKnownStation: Bool { [.machine, .cable, .smith].contains(equipment) }
}

public struct SetEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let planID: UUID
    public let index: Int
    public var loadText: String
    public var repsText: String
    public var rir: RepetitionsInReserve
    public var notes: String

    public init(id: UUID = UUID(), planID: UUID, index: Int) {
        self.id = id
        self.planID = planID
        self.index = index
        loadText = ""
        repsText = ""
        rir = .unknown
        notes = ""
    }

    public func makeDraft(plan: ManualExercisePlan, unit: WeightUnit) throws -> SetDraft {
        let reps = repsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard plan.id == planID, (1...plan.sets).contains(index),
              let count = Int(reps), (1...1000).contains(count),
              loadText.count <= 20, repsText.count <= 5, notes.count <= 1000 else {
            throw ManualWorkoutError.invalidInput
        }
        let value = loadText.trimmingCharacters(in: .whitespacesAndNewlines)
        let load: RecordedLoad?
        if value.isEmpty {
            load = nil
        } else {
            guard plan.variant.loadBasis != .bodyweight, plan.variant.loadBasis != .none,
                  let amount = Double(value.replacingOccurrences(of: ",", with: ".")),
                  amount.isFinite, amount >= 0 else { throw ManualWorkoutError.invalidInput }
            load = try RecordedLoad(amount: amount, unit: unit, basis: plan.variant.loadBasis)
        }
        return SetDraft(id: id, variant: plan.variant, index: index, load: load, repetitions: count,
                        rir: rir, notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes)
    }
}

public struct ActiveRest: Codable, Equatable, Sendable {
    public let setID: UUID
    public let startedAt: Date
    public let target: RestTarget

    public func elapsed(at date: Date) -> Int? {
        let seconds = date.timeIntervalSince(startedAt)
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return nil }
        return Int(seconds)
    }
}

public struct LoggedRest: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID // confirmed source set identifier
    public let measurement: RestMeasurement
    public let endedAt: Date
}

public struct ManualSession: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { workout.id }
    public let plan: [ManualExercisePlan]
    public let unit: WeightUnit
    public let goalRevisionID: UUID?
    public private(set) var workout: WorkoutSession
    public private(set) var entries: [SetEntry]
    public private(set) var activeRest: ActiveRest?
    public private(set) var rests: [LoggedRest]

    public init(plan: [ManualExercisePlan], unit: WeightUnit, goalRevisionID: UUID?, start: Date) throws {
        guard !plan.isEmpty, plan.count <= 30, Set(plan.map { $0.variant.id }).count == plan.count,
              Set(plan.map(\.id)).count == plan.count, start.timeIntervalSince1970.isFinite else { throw ManualWorkoutError.invalidPlan }
        for item in plan { try item.validate() }
        self.plan = plan
        self.unit = unit
        self.goalRevisionID = goalRevisionID
        workout = WorkoutSession(startedAt: start)
        entries = plan.flatMap { item in (1...item.sets).map { SetEntry(planID: item.id, index: $0) } }
        rests = []
    }

    public func confirmed(_ id: UUID) -> ConfirmedSet? { workout.sets.first { $0.id == id } }

    public mutating func update(_ entry: SetEntry) throws {
        guard workout.finishedAt == nil, confirmed(entry.id) == nil,
              let i = entries.firstIndex(where: { $0.id == entry.id }),
              entries[i].index == entry.index, entries[i].planID == entry.planID,
              entry.loadText.count <= 20, entry.repsText.count <= 5, entry.notes.count <= 1000 else {
            throw ManualWorkoutError.invalidInput
        }
        entries[i] = entry
    }

    public mutating func confirm(_ entryID: UUID, at now: Date) throws {
        guard workout.finishedAt == nil, activeRest == nil else { throw ManualWorkoutError.pendingRest }
        guard confirmed(entryID) == nil, let entry = entries.first(where: { $0.id == entryID }),
              let item = plan.first(where: { $0.id == entry.planID }) else { throw ManualWorkoutError.setAlreadyConfirmed }
        guard !entries.contains(where: { $0.planID == item.id && $0.index < entry.index && confirmed($0.id) == nil }) else {
            throw ManualWorkoutError.invalidInput
        }
        let draft = try entry.makeDraft(plan: item, unit: unit)
        guard now.timeIntervalSince1970.isFinite, workout.sets.last.map({ $0.confirmedAt <= now }) ?? true,
              rests.last.map({ $0.endedAt <= now }) ?? true else {
            throw ManualWorkoutError.invalidRestTime
        }
        try workout.confirm(draft, at: now)
        activeRest = ActiveRest(setID: entryID, startedAt: now, target: item.rest)
    }

    public mutating func startNextSet(at now: Date) throws {
        guard let activeRest, let elapsed = activeRest.elapsed(at: now) else {
            throw ManualWorkoutError.invalidRestTime
        }
        let measurement = try RestMeasurement(target: activeRest.target, actualSeconds: elapsed)
        rests.append(LoggedRest(id: activeRest.setID, measurement: measurement, endedAt: now))
        self.activeRest = nil
    }

    public mutating func finish(at now: Date) throws {
        guard !workout.sets.isEmpty, now.timeIntervalSince1970.isFinite,
              rests.last.map({ $0.endedAt <= now }) ?? true else { throw ManualWorkoutError.incompleteSession }
        try workout.finish(at: now)
        // No next set followed the final confirmation. Do not fabricate a rest measurement.
        activeRest = nil
        let completedIDs = Set(workout.sets.map(\.id))
        entries = entries.map { row in
            completedIDs.contains(row.id) ? row : SetEntry(id: row.id, planID: row.planID, index: row.index)
        }
    }

    public func validate() throws {
        guard !plan.isEmpty, plan.count <= 30, Set(plan.map(\.id)).count == plan.count,
              Set(plan.map { $0.variant.id }).count == plan.count,
              Set(entries.map(\.id)).count == entries.count,
              entries.count == plan.reduce(0, { $0 + $1.sets }) else { throw ManualWorkoutError.invalidState }
        for item in plan {
            try item.validate()
            let rows = entries.filter { $0.planID == item.id }
            guard rows.map(\.index).sorted() == Array(1...item.sets) else { throw ManualWorkoutError.invalidState }
        }
        for entry in entries {
            guard let item = plan.first(where: { $0.id == entry.planID }),
                  entry.loadText.count <= 20, entry.repsText.count <= 5, entry.notes.count <= 1000 else {
                throw ManualWorkoutError.invalidState
            }
            if let set = confirmed(entry.id) {
                let draft = try entry.makeDraft(plan: item, unit: unit)
                guard try draft.confirm(at: set.confirmedAt) == set else { throw ManualWorkoutError.invalidState }
            }
        }
        guard workout.sets.allSatisfy({ set in entries.contains(where: { $0.id == set.id }) }),
              Set(rests.map(\.id)).count == rests.count else { throw ManualWorkoutError.invalidState }
        for rest in rests {
            guard let set = confirmed(rest.id), rest.endedAt >= set.confirmedAt,
                  let entry = entries.first(where: { $0.id == rest.id }),
                  let item = plan.first(where: { $0.id == entry.planID }),
                  rest.measurement.target == item.rest,
                  ActiveRest(setID: rest.id, startedAt: set.confirmedAt, target: item.rest).elapsed(at: rest.endedAt) == rest.measurement.actualSeconds else {
                throw ManualWorkoutError.invalidState
            }
        }
        if let activeRest {
            guard let last = workout.sets.last, workout.finishedAt == nil, activeRest.setID == last.id,
                  activeRest.startedAt == last.confirmedAt, !rests.contains(where: { $0.id == last.id }),
                  let entry = entries.first(where: { $0.id == last.id }),
                  plan.first(where: { $0.id == entry.planID })?.rest == activeRest.target else {
                throw ManualWorkoutError.invalidState
            }
        }
    }
}

public struct StationReference: Codable, Equatable, Sendable {
    public let id: UUID
    public let exerciseID: UUID
    public let name: String
}

public struct WorkoutState: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public private(set) var draftPlan: [ManualExercisePlan]
    public private(set) var active: ManualSession?
    public private(set) var history: [ManualSession]
    public private(set) var stations: [StationReference]

    public init() {
        schemaVersion = 1
        draftPlan = []
        active = nil
        history = []
        stations = []
    }

    public mutating func add(exercise: CatalogExercise, station: String, sets: Int, minReps: Int,
                             maxReps: Int, restSeconds: Int) throws {
        guard active == nil, draftPlan.count < 30 else { throw ManualWorkoutError.activeWorkout }
        guard !draftPlan.contains(where: { $0.variant.id == exercise.id }) else { throw ManualWorkoutError.duplicateExercise }
        let name = station.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 100, exercise.requiresKnownStation || name.isEmpty else { throw ManualWorkoutError.invalidPlan }
        let stationID: UUID?
        var newStation: StationReference?
        if name.isEmpty { stationID = nil }
        else if let known = stations.first(where: { $0.exerciseID == exercise.id && $0.name == name }) {
            stationID = known.id
        } else {
            let reference = StationReference(id: UUID(), exerciseID: exercise.id, name: name)
            stationID = reference.id
            newStation = reference
        }
        let item = try ManualExercisePlan(variant: exercise.variant(stationID: stationID),
                                        stationName: name.isEmpty ? nil : name, sets: sets,
                                        minReps: minReps, maxReps: maxReps, rest: RestTarget(seconds: restSeconds))
        draftPlan.append(item)
        if let newStation { stations.append(newStation) }
    }

    public mutating func remove(_ id: UUID) {
        guard active == nil else { return }
        draftPlan.removeAll { $0.id == id }
    }

    public mutating func start(unit: WeightUnit, goalRevisionID: UUID?, at date: Date) throws {
        guard active == nil else { throw ManualWorkoutError.activeWorkout }
        active = try ManualSession(plan: draftPlan, unit: unit, goalRevisionID: goalRevisionID, start: date)
    }

    public mutating func update(_ entry: SetEntry) throws {
        guard var session = active else { throw ManualWorkoutError.noWorkout }
        try session.update(entry)
        active = session
    }

    public mutating func confirm(_ id: UUID, at date: Date) throws {
        guard var session = active else { throw ManualWorkoutError.noWorkout }
        try session.confirm(id, at: date)
        active = session
    }

    public mutating func startNextSet(at date: Date) throws {
        guard var session = active else { throw ManualWorkoutError.noWorkout }
        try session.startNextSet(at: date)
        active = session
    }

    public mutating func finish(at date: Date) throws {
        guard var session = active else { throw ManualWorkoutError.noWorkout }
        try session.finish(at: date)
        history.append(session)
        active = nil
    }

    public mutating func cancelEmpty() throws {
        guard let session = active, session.workout.sets.isEmpty else { throw ManualWorkoutError.incompleteSession }
        active = nil
    }

    public func previous(for plan: ManualExercisePlan, before date: Date) -> [ConfirmedSet] {
        guard let exercise = ExerciseCatalog.all.first(where: { $0.id == plan.variant.id }),
              !exercise.requiresKnownStation || plan.variant.equipmentStationID != nil else { return [] }
        return WorkoutHistory.previousWorkingSets(for: plan.variant, in: history.map(\.workout), before: date)
    }

    public func validate() throws {
        guard schemaVersion == 1, draftPlan.count <= 30,
              Set(draftPlan.map(\.id)).count == draftPlan.count,
              Set(draftPlan.map { $0.variant.id }).count == draftPlan.count,
              Set(stations.map(\.id)).count == stations.count,
              Set(history.map(\.id)).count == history.count,
              history.allSatisfy({ $0.workout.finishedAt != nil }),
              active.map({ $0.workout.finishedAt == nil && !history.map(\.id).contains($0.id) }) ?? true else {
            throw ManualWorkoutError.invalidState
        }
        for item in draftPlan { try item.validate() }
        for session in history { try session.validate() }
        try active?.validate()
        for item in draftPlan + history.flatMap(\.plan) + (active?.plan ?? []) {
            if let id = item.variant.equipmentStationID {
                guard stations.contains(where: { $0.id == id && $0.exerciseID == item.variant.id && $0.name == item.stationName }) else {
                    throw ManualWorkoutError.invalidState
                }
            }
        }
    }
}
