import Foundation

public enum DomainError: Error, Equatable {
    case invalidLoad
    case missingLoadUnit
    case incompatibleLoadBasis
    case invalidRepetitions
    case invalidSetIndex
    case invalidRestTarget
    case invalidRestMeasurement
    case invalidSessionTime
    case duplicateSet
    case sessionFinished
}

public enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case lb, kg

    fileprivate func convert(_ amount: Double, to target: Self) -> Double {
        guard self != target else { return amount }
        return self == .lb ? amount * 0.45359237 : amount / 0.45359237
    }
}

public enum LoadBasis: String, Codable, Hashable, CaseIterable, Sendable {
    case perDumbbell, totalBarbell, machineStack, bodyweight, addedWeight, assistedWeight, none
}

/// The unit and basis describe the original record. An absent amount is not zero.
public struct RecordedLoad: Codable, Equatable, Sendable {
    public let amount: Double?
    public let unit: WeightUnit?
    public let basis: LoadBasis

    public init(amount: Double?, unit: WeightUnit?, basis: LoadBasis) throws {
        guard amount.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw DomainError.invalidLoad
        }
        guard amount == nil || unit != nil else { throw DomainError.missingLoadUnit }
        guard basis != .none || amount == nil else { throw DomainError.invalidLoad }
        self.amount = amount
        self.unit = unit
        self.basis = basis
    }

    /// A display conversion never changes the original stored amount or unit.
    public func amount(in target: WeightUnit) -> Double? {
        guard let amount, let unit else { return nil }
        let converted = unit.convert(amount, to: target)
        return converted.isFinite ? converted : nil
    }

    private enum CodingKeys: String, CodingKey { case amount, unit, basis }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            amount: values.decodeIfPresent(Double.self, forKey: .amount),
            unit: values.decodeIfPresent(WeightUnit.self, forKey: .unit),
            basis: values.decode(LoadBasis.self, forKey: .basis)
        )
    }
}

/// 4+ means at least four; it must not be reduced to an exact integer.
/// Unknown is distinct from zero.
public enum RepetitionsInReserve: String, Codable, CaseIterable, Sendable {
    case zero = "0", one = "1", two = "2", three = "3", fourOrMore = "4+", unknown
}

public enum SetKind: String, Codable, CaseIterable, Sendable {
    case warmup, working
}

/// Stable variant identity. For a machine stack, the station must be known
/// and equal before previous loads are treated as comparable.
public struct ExerciseVariantReference: Codable, Hashable, Sendable {
    public let id: UUID
    public let loadBasis: LoadBasis
    public let equipmentStationID: UUID?

    public init(id: UUID, loadBasis: LoadBasis, equipmentStationID: UUID? = nil) {
        self.id = id
        self.loadBasis = loadBasis
        self.equipmentStationID = equipmentStationID
    }

    public func isComparable(to other: Self) -> Bool {
        guard id == other.id, loadBasis == other.loadBasis else { return false }
        if loadBasis == .machineStack {
            guard let equipmentStationID, equipmentStationID == other.equipmentStationID else {
                return false
            }
        } else if equipmentStationID != other.equipmentStationID {
            return false
        }
        return true
    }
}

public struct RestTarget: Codable, Equatable, Sendable {
    public let seconds: Int

    public init(seconds: Int) throws {
        guard seconds > 0 else { throw DomainError.invalidRestTarget }
        self.seconds = seconds
    }

    private enum CodingKeys: String, CodingKey { case seconds }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(seconds: values.decode(Int.self, forKey: .seconds))
    }
}

/// The elapsed time is supplied by the runtime's measured clock interval.
/// No paused state exists. A missing measurement remains absent.
public struct RestMeasurement: Codable, Equatable, Sendable {
    public let target: RestTarget
    public let actualSeconds: Int

    public init(target: RestTarget, actualSeconds: Int) throws {
        guard actualSeconds >= 0 else { throw DomainError.invalidRestMeasurement }
        self.target = target
        self.actualSeconds = actualSeconds
    }

    public var overtimeSeconds: Int { max(0, actualSeconds - target.seconds) }

    private enum CodingKeys: String, CodingKey { case target, actualSeconds }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            target: values.decode(RestTarget.self, forKey: .target),
            actualSeconds: values.decode(Int.self, forKey: .actualSeconds)
        )
    }
}

/// A target belongs to the prescribed exercise, not the profile.
/// The previous session is not part of this planned or editable record.
public struct PlannedSet: Codable, Equatable, Sendable {
    public let id: UUID
    public let targetRepetitions: ClosedRange<Int>
    public let targetRIR: RepetitionsInReserve
    public let restTarget: RestTarget?

    public init(
        id: UUID = UUID(), targetRepetitions: ClosedRange<Int>,
        targetRIR: RepetitionsInReserve = .unknown, restTarget: RestTarget? = nil
    ) throws {
        guard targetRepetitions.lowerBound > 0 else { throw DomainError.invalidRepetitions }
        self.id = id
        self.targetRepetitions = targetRepetitions
        self.targetRIR = targetRIR
        self.restTarget = restTarget
    }

    private enum CodingKeys: String, CodingKey {
        case id, targetRepetitions, targetRIR, restTarget
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            targetRepetitions: values.decode(ClosedRange<Int>.self, forKey: .targetRepetitions),
            targetRIR: values.decode(RepetitionsInReserve.self, forKey: .targetRIR),
            restTarget: values.decodeIfPresent(RestTarget.self, forKey: .restTarget)
        )
    }
}

/// Draft fields belong only to the current session. Reference values must
/// remain outside this type, so clearing a draft cannot copy past results.
public struct SetDraft: Codable, Equatable, Sendable {
    public let id: UUID
    public let variant: ExerciseVariantReference
    public let index: Int
    public var load: RecordedLoad?
    public var repetitions: Int?
    public var rir: RepetitionsInReserve
    public var kind: SetKind
    public var notes: String?

    public init(
        id: UUID = UUID(), variant: ExerciseVariantReference, index: Int,
        load: RecordedLoad? = nil, repetitions: Int? = nil,
        rir: RepetitionsInReserve = .unknown, kind: SetKind = .working,
        notes: String? = nil
    ) {
        self.id = id
        self.variant = variant
        self.index = index
        self.load = load
        self.repetitions = repetitions
        self.rir = rir
        self.kind = kind
        self.notes = notes
    }

    public func confirm(at time: Date) throws -> ConfirmedSet {
        try ConfirmedSet(draft: self, confirmedAt: time)
    }
}

/// Only this type may enter a completed set history.
public struct ConfirmedSet: Codable, Equatable, Sendable {
    public let id: UUID
    public let variant: ExerciseVariantReference
    public let index: Int
    public let load: RecordedLoad?
    public let repetitions: Int
    public let rir: RepetitionsInReserve
    public let kind: SetKind
    public let notes: String?
    public let confirmedAt: Date

    fileprivate init(draft: SetDraft, confirmedAt: Date) throws {
        guard draft.index > 0 else { throw DomainError.invalidSetIndex }
        guard let repetitions = draft.repetitions, repetitions > 0 else {
            throw DomainError.invalidRepetitions
        }
        if let load = draft.load, load.basis != draft.variant.loadBasis {
            throw DomainError.incompatibleLoadBasis
        }
        self.id = draft.id
        self.variant = draft.variant
        self.index = draft.index
        self.load = draft.load
        self.repetitions = repetitions
        self.rir = draft.rir
        self.kind = draft.kind
        self.notes = draft.notes
        self.confirmedAt = confirmedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, variant, index, load, repetitions, rir, kind, notes, confirmedAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let draft = SetDraft(
            id: try values.decode(UUID.self, forKey: .id),
            variant: try values.decode(ExerciseVariantReference.self, forKey: .variant),
            index: try values.decode(Int.self, forKey: .index),
            load: try values.decodeIfPresent(RecordedLoad.self, forKey: .load),
            repetitions: try values.decode(Int.self, forKey: .repetitions),
            rir: try values.decode(RepetitionsInReserve.self, forKey: .rir),
            kind: try values.decode(SetKind.self, forKey: .kind),
            notes: try values.decodeIfPresent(String.self, forKey: .notes)
        )
        try self.init(draft: draft, confirmedAt: values.decode(Date.self, forKey: .confirmedAt))
    }
}

public struct WorkoutSession: Codable, Equatable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public private(set) var finishedAt: Date?
    public private(set) var sets: [ConfirmedSet]

    public init(id: UUID = UUID(), startedAt: Date) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = nil
        self.sets = []
    }

    @discardableResult
    public mutating func confirm(_ draft: SetDraft, at time: Date) throws -> ConfirmedSet {
        guard finishedAt == nil else { throw DomainError.sessionFinished }
        guard time >= startedAt else { throw DomainError.invalidSessionTime }
        let result = try draft.confirm(at: time)
        guard !sets.contains(where: {
            $0.id == result.id || ($0.variant.id == result.variant.id && $0.index == result.index)
        }) else {
            throw DomainError.duplicateSet
        }
        sets.append(result)
        return result
    }

    public mutating func finish(at time: Date) throws {
        guard finishedAt == nil else { throw DomainError.sessionFinished }
        guard time >= startedAt, sets.allSatisfy({ $0.confirmedAt <= time }) else {
            throw DomainError.invalidSessionTime
        }
        finishedAt = time
    }

    private enum CodingKeys: String, CodingKey { case id, startedAt, finishedAt, sets }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            startedAt: try values.decode(Date.self, forKey: .startedAt)
        )
        let decodedSets = try values.decode([ConfirmedSet].self, forKey: .sets)
        for result in decodedSets {
            let draft = SetDraft(
                id: result.id, variant: result.variant, index: result.index,
                load: result.load, repetitions: result.repetitions, rir: result.rir,
                kind: result.kind, notes: result.notes
            )
            try confirm(draft, at: result.confirmedAt)
        }
        if let finishedAt = try values.decodeIfPresent(Date.self, forKey: .finishedAt) {
            try finish(at: finishedAt)
        }
    }
}

/// Read-only reference results from the latest completed comparable session.
/// The caller can present these beside blank current drafts without copying them.
public enum WorkoutHistory {
    public static func previousWorkingSets(
        for variant: ExerciseVariantReference,
        in sessions: [WorkoutSession],
        before cutoff: Date
    ) -> [ConfirmedSet] {
        let candidates = sessions.filter { session in
            guard let finishedAt = session.finishedAt, finishedAt <= cutoff else { return false }
            return session.sets.contains { $0.kind == .working && $0.variant.isComparable(to: variant) }
        }
        guard let latest = candidates.max(by: { left, right in
            let l = left.finishedAt ?? left.startedAt
            let r = right.finishedAt ?? right.startedAt
            return l == r ? left.id.uuidString < right.id.uuidString : l < r
        }) else { return [] }
        return latest.sets
            .filter { $0.kind == .working && $0.variant.isComparable(to: variant) }
            .sorted { $0.index < $1.index }
    }
}
