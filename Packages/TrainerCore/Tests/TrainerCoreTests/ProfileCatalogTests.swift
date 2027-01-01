import Foundation
import XCTest
@testable import TrainerCore

final class ProfileCatalogTests: XCTestCase {
    func testCatalogIdentifiersAndVariants() {
        XCTAssertEqual(Set(ExerciseCatalog.all.map(\.id)).count, ExerciseCatalog.all.count)
        let extensionExercise = ExerciseCatalog.matching("Leg extension").first!
        let curl = ExerciseCatalog.matching("leg curl").first!
        XCTAssertNotEqual(extensionExercise.id, curl.id)
        XCTAssertFalse(extensionExercise.variant().isComparable(to: curl.variant()))
        XCTAssertEqual(ExerciseCatalog.matching("incline").first?.loadBasis, .perDumbbell)
        XCTAssertEqual(ExerciseCatalog.matching("puxada").first?.equipment, .cable)
        XCTAssertTrue(ExerciseCatalog.matching("curl", muscle: .chest).isEmpty)
        XCTAssertFalse(ExerciseCatalog.matching("", muscle: .shoulders).isEmpty)
    }

    func testVersionedGoalsPreservePreviousRevisionAndArchive() throws {
        let date = Date(timeIntervalSince1970: 1000)
        var history = GoalHistory()
        let a = try GoalRevision(effectiveAt: date, kind: .strength, priorities: [.back])
        let b = try GoalRevision(effectiveAt: date.addingTimeInterval(30), kind: .hypertrophy, priorities: [.shoulders])
        try history.activate(a)
        try history.activate(b)
        XCTAssertEqual(history.active?.id, b.id)
        XCTAssertEqual(history.revisions[0].priorities, [.back])
        XCTAssertEqual(history.revisions[0].archivedAt, b.effectiveAt)
        XCTAssertThrowsError(try history.activate(a))
        try history.archiveActive(at: date.addingTimeInterval(60))
        XCTAssertNil(history.active)
        XCTAssertEqual(history.revisions.count, 2)
        let decoded = try JSONDecoder().decode(GoalHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded, history)
    }

    func testInvalidGoalAndProfile() throws {
        let date = Date(timeIntervalSince1970: 1000)
        XCTAssertThrowsError(try GoalRevision(effectiveAt: date, kind: .other, priorities: [], details: String(repeating: "x", count: 501)))
        var history = GoalHistory()
        try history.activate(GoalRevision(effectiveAt: date, kind: .strength, priorities: []))
        XCTAssertThrowsError(try history.archiveActive(at: date.addingTimeInterval(-1)))
        let bad = UserPreferences(trainingDays: 8)
        XCTAssertThrowsError(try bad.validate())
        XCTAssertNoThrow(try UserPreferences().validate())
    }

    func testPreferenceEditsDoNotChangeGoals() throws {
        var state = ProfileState()
        try state.goals.activate(GoalRevision(effectiveAt: Date(), kind: .consistency, priorities: []))
        let goals = state.goals
        state.preferences.weightUnit = .lb
        state.preferences.language = .portuguese
        XCTAssertEqual(state.goals, goals)
        XCTAssertEqual(try JSONDecoder().decode(ProfileState.self, from: JSONEncoder().encode(state)), state)
    }
}
