import Foundation
import XCTest
@testable import TrainerCore

final class ManualWorkoutTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1000)
    let exercise = ExerciseCatalog.all[0]

    private func setup() throws -> WorkoutState {
        var state = WorkoutState()
        try state.add(exercise: exercise, station: "", sets: 3, minReps: 8, maxReps: 12, restSeconds: 90)
        try state.start(unit: .lb, goalRevisionID: nil, at: start)
        return state
    }

    private func enter(_ state: inout WorkoutState, row: Int, load: String, reps: String) throws -> UUID {
        var entry = try XCTUnwrap(state.active?.entries[row])
        entry.loadText = load
        entry.repsText = reps
        entry.rir = .two
        try state.update(entry)
        return entry.id
    }

    func testConfirmRestOvertimeAndReload() throws {
        var state = try setup()
        let first = try enter(&state, row: 0, load: "12,5", reps: "10")
        try state.confirm(first, at: start)
        XCTAssertEqual(state.active?.workout.sets.first?.load?.amount, 12.5)
        XCTAssertEqual(state.active?.activeRest?.elapsed(at: start.addingTimeInterval(115)), 115)
        let restored = try JSONDecoder().decode(WorkoutState.self, from: JSONEncoder().encode(state))
        try restored.validate()
        state = restored
        let second = try enter(&state, row: 1, load: "", reps: "8")
        XCTAssertThrowsError(try state.confirm(second, at: start.addingTimeInterval(115)))
        try state.startNextSet(at: start.addingTimeInterval(115))
        XCTAssertEqual(state.active?.rests.first?.measurement.overtimeSeconds, 25)
        try state.confirm(second, at: start.addingTimeInterval(130))
        XCTAssertNil(state.active?.confirmed(second)?.load)
        try state.finish(at: start.addingTimeInterval(140))
        XCTAssertEqual(state.history.first?.workout.sets.count, 2)
        XCTAssertEqual(state.history.first?.rests.count, 1)
        XCTAssertNil(state.active)
        try state.validate()
    }

    func testPreviousIsReferenceNotDraft() throws {
        var state = try setup()
        let first = try enter(&state, row: 0, load: "20", reps: "10")
        try state.confirm(first, at: start)
        try state.finish(at: start.addingTimeInterval(10))
        let later = start.addingTimeInterval(20)
        try state.start(unit: .kg, goalRevisionID: UUID(), at: later)
        let item = try XCTUnwrap(state.active?.plan.first)
        XCTAssertEqual(state.previous(for: item, before: later).first?.load?.amount, 20)
        XCTAssertEqual(state.active?.entries.first?.loadText, "")
        XCTAssertEqual(state.active?.entries.first?.repsText, "")
        XCTAssertTrue(state.active?.workout.sets.isEmpty == true)
    }

    func testMachineStationUnknownHasNoPreviousResults() throws {
        let machine = try XCTUnwrap(ExerciseCatalog.all.first(where: { $0.requiresKnownStation }))
        var state = WorkoutState()
        try state.add(exercise: machine, station: "", sets: 1, minReps: 8, maxReps: 12, restSeconds: 90)
        try state.start(unit: .lb, goalRevisionID: nil, at: start)
        let id = try enter(&state, row: 0, load: "10", reps: "10")
        try state.confirm(id, at: start)
        try state.finish(at: start.addingTimeInterval(10))
        let plan = try XCTUnwrap(state.draftPlan.first)
        XCTAssertTrue(state.previous(for: plan, before: start.addingTimeInterval(20)).isEmpty)
        state.remove(plan.id)
        try state.add(exercise: machine, station: "Synthetic Station A", sets: 1, minReps: 8, maxReps: 12, restSeconds: 60)
        let station = state.draftPlan[0].variant.equipmentStationID
        state.remove(state.draftPlan[0].id)
        try state.add(exercise: machine, station: "Synthetic Station A", sets: 1, minReps: 8, maxReps: 12, restSeconds: 60)
        XCTAssertEqual(state.draftPlan[0].variant.equipmentStationID, station)
    }

    func testNoImplicitConfirmationAndCancelEmpty() throws {
        var state = try setup()
        let second = try enter(&state, row: 1, load: "10", reps: "10")
        XCTAssertThrowsError(try state.confirm(second, at: start))
        XCTAssertThrowsError(try state.finish(at: start))
        try state.cancelEmpty()
        XCTAssertTrue(state.history.isEmpty)
        XCTAssertNil(state.active)
        try state.start(unit: .lb, goalRevisionID: nil, at: start)
        let first = try enter(&state, row: 0, load: "-1", reps: "10")
        XCTAssertThrowsError(try state.confirm(first, at: start))
    }

    func testEarlyRestAndClockRollback() throws {
        var state = try setup()
        let first = try enter(&state, row: 0, load: "", reps: "10")
        try state.confirm(first, at: start)
        XCTAssertThrowsError(try state.startNextSet(at: start.addingTimeInterval(-10)))
        try state.startNextSet(at: start.addingTimeInterval(65))
        XCTAssertEqual(state.active?.rests.first?.measurement.actualSeconds, 65)
        XCTAssertEqual(state.active?.rests.first?.measurement.overtimeSeconds, 0)
        try state.validate()
    }
}
