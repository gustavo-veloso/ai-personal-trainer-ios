import Foundation
import XCTest
@testable import TrainerCore

final class TrainingDomainTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1000)
    private let variant = ExerciseVariantReference(id: UUID(), loadBasis: .perDumbbell)

    func testConversionPreservesOriginalUnitAndBasis() throws {
        let load = try RecordedLoad(amount: 10, unit: .lb, basis: .perDumbbell)
        XCTAssertEqual(try XCTUnwrap(load.amount(in: .kg)), 4.5359237, accuracy: 0.000001)
        XCTAssertEqual(load.amount, 10)
        XCTAssertEqual(load.unit, .lb)
        XCTAssertEqual(load.basis, .perDumbbell)
        let kg = try RecordedLoad(amount: 10, unit: .kg, basis: .totalBarbell)
        XCTAssertEqual(try XCTUnwrap(kg.amount(in: .lb)), 22.0462262, accuracy: 0.000001)
    }

    func testMissingLoadAndZeroAreDifferent() throws {
        let missing = try RecordedLoad(amount: nil, unit: nil, basis: .bodyweight)
        let zero = try RecordedLoad(amount: 0, unit: .lb, basis: .addedWeight)
        XCTAssertNil(missing.amount(in: .kg))
        XCTAssertEqual(zero.amount(in: .kg), 0)
        XCTAssertNotEqual(missing, zero)
        XCTAssertNotEqual(RepetitionsInReserve.unknown, .zero)
        XCTAssertEqual(RepetitionsInReserve.fourOrMore.rawValue, "4+")
    }

    func testInvalidLoadRejected() {
        for value in [-1.0, Double.infinity, Double.nan] {
            XCTAssertThrowsError(try RecordedLoad(amount: value, unit: .kg, basis: .perDumbbell))
        }
        XCTAssertThrowsError(try RecordedLoad(amount: 5, unit: nil, basis: .totalBarbell))
        XCTAssertThrowsError(try RecordedLoad(amount: 5, unit: .kg, basis: .none))
    }

    func testOverflowInDisplayConversionIsNotReturnedAsInfinity() throws {
        let load = try RecordedLoad(amount: Double.greatestFiniteMagnitude, unit: .kg, basis: .totalBarbell)
        XCTAssertNil(load.amount(in: .lb))
    }

    func testDraftMustBeExplicitlyConfirmedAndDoesNotCopyHistory() throws {
        var session = WorkoutSession(startedAt: start)
        var draft = SetDraft(variant: variant, index: 1)
        XCTAssertTrue(session.sets.isEmpty)
        XCTAssertThrowsError(try session.confirm(draft, at: start))
        draft.repetitions = 10
        draft.load = try RecordedLoad(amount: 20, unit: .lb, basis: .perDumbbell)
        draft.load = nil
        let result = try session.confirm(draft, at: start)
        XCTAssertNil(result.load)
        XCTAssertEqual(result.rir, .unknown)
        XCTAssertEqual(session.sets.count, 1)
    }

    func testEachConfirmedSetRetainsIndependentValues() throws {
        var session = WorkoutSession(startedAt: start)
        let first = SetDraft(variant: variant, index: 1,
            load: try RecordedLoad(amount: 20, unit: .lb, basis: .perDumbbell),
            repetitions: 10, rir: .two, notes: "Synthetic note")
        let second = SetDraft(variant: variant, index: 2,
            load: try RecordedLoad(amount: 22.5, unit: .lb, basis: .perDumbbell),
            repetitions: 8, rir: .one)
        try session.confirm(first, at: start)
        try session.confirm(second, at: start.addingTimeInterval(90))
        XCTAssertEqual(session.sets.map { $0.load?.amount }, [20, 22.5])
        XCTAssertEqual(session.sets.map { $0.repetitions }, [10, 8])
        XCTAssertEqual(session.sets.map { $0.rir }, [.two, .one])
        XCTAssertEqual(session.sets.first?.notes, "Synthetic note")
    }

    func testRejectsInvalidSetAndMismatchedBasis() throws {
        XCTAssertThrowsError(try SetDraft(variant: variant, index: 0, repetitions: 10).confirm(at: start))
        XCTAssertThrowsError(try SetDraft(variant: variant, index: 1, repetitions: 0).confirm(at: start))
        let load = try RecordedLoad(amount: 20, unit: .lb, basis: .totalBarbell)
        XCTAssertThrowsError(try SetDraft(variant: variant, index: 1, load: load, repetitions: 10).confirm(at: start))
    }

    func testDuplicateConfirmationAndFinishedSessionAreRejected() throws {
        var session = WorkoutSession(startedAt: start)
        let draft = SetDraft(variant: variant, index: 1, repetitions: 10)
        try session.confirm(draft, at: start)
        XCTAssertThrowsError(try session.confirm(draft, at: start))
        XCTAssertThrowsError(try session.confirm(SetDraft(variant: variant, index: 1, repetitions: 9), at: start))
        try session.finish(at: start)
        XCTAssertThrowsError(try session.confirm(SetDraft(variant: variant, index: 2, repetitions: 9), at: start))
        XCTAssertEqual(session.sets.count, 1)
    }

    func testSessionTimeValidation() throws {
        var session = WorkoutSession(startedAt: start)
        let draft = SetDraft(variant: variant, index: 1, repetitions: 10)
        XCTAssertThrowsError(try session.confirm(draft, at: start.addingTimeInterval(-1)))
        try session.confirm(draft, at: start.addingTimeInterval(10))
        XCTAssertThrowsError(try session.finish(at: start))
        XCTAssertNil(session.finishedAt)
    }

    func testMachineComparisonRequiresSameKnownStationAndVariant() {
        let id = UUID()
        let station = UUID()
        let a = ExerciseVariantReference(id: id, loadBasis: .machineStack, equipmentStationID: station)
        XCTAssertTrue(a.isComparable(to: ExerciseVariantReference(id: id, loadBasis: .machineStack, equipmentStationID: station)))
        XCTAssertFalse(a.isComparable(to: ExerciseVariantReference(id: id, loadBasis: .machineStack, equipmentStationID: UUID())))
        XCTAssertFalse(a.isComparable(to: ExerciseVariantReference(id: id, loadBasis: .machineStack)))
        let unknown = ExerciseVariantReference(id: id, loadBasis: .machineStack)
        XCTAssertFalse(unknown.isComparable(to: unknown))
        XCTAssertFalse(a.isComparable(to: ExerciseVariantReference(id: UUID(), loadBasis: .machineStack, equipmentStationID: station)))
        XCTAssertFalse(variant.isComparable(to: ExerciseVariantReference(id: variant.id, loadBasis: .totalBarbell)))
    }

    func testHistoryReturnsLatestCompletedComparableWorkingSetsInOrder() throws {
        var old = WorkoutSession(startedAt: start)
        try old.confirm(SetDraft(variant: variant, index: 1, repetitions: 10), at: start)
        try old.finish(at: start.addingTimeInterval(10))
        let later = start.addingTimeInterval(100)
        var latest = WorkoutSession(startedAt: later)
        try latest.confirm(SetDraft(variant: variant, index: 2, repetitions: 8), at: later)
        try latest.confirm(SetDraft(variant: variant, index: 1, repetitions: 9), at: later)
        try latest.confirm(SetDraft(variant: variant, index: 3, repetitions: 5, kind: .warmup), at: later)
        try latest.finish(at: later.addingTimeInterval(10))
        var incomplete = WorkoutSession(startedAt: later.addingTimeInterval(20))
        try incomplete.confirm(SetDraft(variant: variant, index: 1, repetitions: 6), at: later.addingTimeInterval(20))
        let results = WorkoutHistory.previousWorkingSets(for: variant, in: [old, incomplete, latest], before: later.addingTimeInterval(30))
        XCTAssertEqual(results.map(\.index), [1, 2])
        XCTAssertEqual(results.map(\.repetitions), [9, 8])
        let earlier = WorkoutHistory.previousWorkingSets(for: variant, in: [old, latest], before: later)
        XCTAssertEqual(earlier.map(\.repetitions), [10])
    }

    func testHistoryDoesNotReturnIncompatibleMachineStations() throws {
        let a = ExerciseVariantReference(id: UUID(), loadBasis: .machineStack, equipmentStationID: UUID())
        let b = ExerciseVariantReference(id: a.id, loadBasis: .machineStack, equipmentStationID: UUID())
        var session = WorkoutSession(startedAt: start)
        try session.confirm(SetDraft(variant: a, index: 1, repetitions: 10), at: start)
        try session.finish(at: start)
        XCTAssertTrue(WorkoutHistory.previousWorkingSets(for: b, in: [session], before: start).isEmpty)
    }

    func testExerciseRestTargetAndOvertime() throws {
        let target = try RestTarget(seconds: 90)
        let early = try RestMeasurement(target: target, actualSeconds: 65)
        let late = try RestMeasurement(target: target, actualSeconds: 115)
        XCTAssertEqual(early.actualSeconds, 65)
        XCTAssertEqual(early.overtimeSeconds, 0)
        XCTAssertEqual(late.actualSeconds, 115)
        XCTAssertEqual(late.overtimeSeconds, 25)
        XCTAssertEqual(late.target.seconds, 90)
        XCTAssertThrowsError(try RestMeasurement(target: target, actualSeconds: -1))
        XCTAssertThrowsError(try RestTarget(seconds: 0))
        let plan = try PlannedSet(targetRepetitions: 8...12, restTarget: target)
        XCTAssertEqual(plan.restTarget?.seconds, 90)
        XCTAssertThrowsError(try PlannedSet(targetRepetitions: 0...10))
    }

    func testCodableSessionRoundTripPreservesUnknownAndOriginalData() throws {
        var session = WorkoutSession(startedAt: start)
        let draft = SetDraft(variant: variant, index: 1, repetitions: 10, rir: .unknown)
        try session.confirm(draft, at: start)
        try session.finish(at: start)
        let data = try JSONEncoder().encode(session)
        let restored = try JSONDecoder().decode(WorkoutSession.self, from: data)
        XCTAssertEqual(session, restored)
        XCTAssertNil(restored.sets[0].load)
        XCTAssertEqual(restored.sets[0].rir, .unknown)
    }

    func testDecodingDoesNotBypassLoadOrRestValidation() throws {
        let badLoad = Data(#"{"amount":-5,"unit":"lb","basis":"perDumbbell"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(RecordedLoad.self, from: badLoad))
        XCTAssertThrowsError(try JSONDecoder().decode(RestTarget.self, from: Data(#"{"seconds":0}"#.utf8)))
        let badRest = Data(#"{"target":{"seconds":90},"actualSeconds":-1}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(RestMeasurement.self, from: badRest))
    }

    func testDecodingRejectsInvalidConfirmedResultAndDuplicates() throws {
        var session = WorkoutSession(startedAt: start)
        try session.confirm(SetDraft(variant: variant, index: 1, repetitions: 10), at: start)
        let data = try JSONEncoder().encode(session)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var sets = try XCTUnwrap(payload["sets"] as? [[String: Any]])
        sets[0]["repetitions"] = 0
        payload["sets"] = sets
        XCTAssertThrowsError(try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: payload)))
        sets[0]["repetitions"] = 10
        payload["sets"] = [sets[0], sets[0]]
        XCTAssertThrowsError(try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: payload)))
    }
}
