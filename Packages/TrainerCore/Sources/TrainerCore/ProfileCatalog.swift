import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case english, portuguese
    public func text(_ en: String, _ pt: String) -> String {
        self == .portuguese ? pt : en
    }
}

public enum TrainingExperience: String, Codable, CaseIterable, Sendable {
    case unspecified, beginner, intermediate, advanced
}

public struct UserPreferences: Codable, Equatable, Sendable {
    public var language: AppLanguage
    public var weightUnit: WeightUnit
    public var experience: TrainingExperience
    public var trainingDays: Int?
    public init(language: AppLanguage = .english, weightUnit: WeightUnit = .kg,
                experience: TrainingExperience = .unspecified, trainingDays: Int? = nil) {
        self.language = language
        self.weightUnit = weightUnit
        self.experience = experience
        self.trainingDays = trainingDays
    }
    public func validate() throws {
        if let trainingDays, !(1...7).contains(trainingDays) { throw ProfileError.invalidDays }
    }
}

public enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest, upperChest, shoulders, back, biceps, triceps, quadriceps, hamstrings, glutes, calves, core
    public var id: String { rawValue }
    public func name(_ language: AppLanguage) -> String {
        switch self {
        case .chest: return language.text("Chest", "Peitoral")
        case .upperChest: return language.text("Upper chest", "Peitoral superior")
        case .shoulders: return language.text("Shoulders", "Ombros")
        case .back: return language.text("Back", "Costas")
        case .biceps: return language.text("Biceps", "Bíceps")
        case .triceps: return language.text("Triceps", "Tríceps")
        case .quadriceps: return language.text("Quadriceps", "Quadríceps")
        case .hamstrings: return language.text("Hamstrings", "Posterior de coxa")
        case .glutes: return language.text("Glutes", "Glúteos")
        case .calves: return language.text("Calves", "Panturrilhas")
        case .core: return language.text("Core", "Abdômen")
        }
    }
}

public enum GoalKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case hypertrophy, strength, conditioning, consistency, other
    public var id: String { rawValue }
    public func name(_ language: AppLanguage) -> String {
        switch self {
        case .hypertrophy: return language.text("Muscle growth", "Hipertrofia")
        case .strength: return language.text("Strength", "Força")
        case .conditioning: return language.text("Fitness", "Condicionamento")
        case .consistency: return language.text("Consistency", "Consistência")
        case .other: return language.text("Other", "Outro")
        }
    }
}

public enum ProfileError: Error, Equatable {
    case invalidDays, invalidGoalDate, invalidDetails, duplicateGoal, invalidHistory
}

public struct GoalRevision: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let effectiveAt: Date
    public let kind: GoalKind
    public let priorities: Set<MuscleGroup>
    public let details: String
    public private(set) var archivedAt: Date?

    public init(id: UUID = UUID(), effectiveAt: Date, kind: GoalKind, priorities: Set<MuscleGroup>, details: String = "") throws {
        guard effectiveAt.timeIntervalSince1970.isFinite else { throw ProfileError.invalidGoalDate }
        guard details.count <= 500 else { throw ProfileError.invalidDetails }
        self.id = id
        self.effectiveAt = effectiveAt
        self.kind = kind
        self.priorities = priorities
        self.details = details
        self.archivedAt = nil
    }
    fileprivate mutating func archive(at date: Date) throws {
        guard archivedAt == nil, date.timeIntervalSince1970.isFinite, date >= effectiveAt else {
            throw ProfileError.invalidGoalDate
        }
        archivedAt = date
    }
}

public struct GoalHistory: Codable, Equatable, Sendable {
    public private(set) var revisions: [GoalRevision]
    public init() { revisions = [] }
    public var active: GoalRevision? { revisions.last.flatMap { $0.archivedAt == nil ? $0 : nil } }

    public mutating func activate(_ revision: GoalRevision) throws {
        guard revision.archivedAt == nil else { throw ProfileError.invalidHistory }
        guard !revisions.contains(where: { $0.id == revision.id }) else { throw ProfileError.duplicateGoal }
        if let last = revisions.last {
            guard revision.effectiveAt >= (last.archivedAt ?? last.effectiveAt) else {
                throw ProfileError.invalidGoalDate
            }
        }
        if active != nil { try archiveActive(at: revision.effectiveAt) }
        revisions.append(revision)
    }

    public mutating func archiveActive(at date: Date) throws {
        guard active != nil else { throw ProfileError.invalidHistory }
        try revisions[revisions.count - 1].archive(at: date)
    }

    private enum CodingKeys: String, CodingKey { case revisions }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let records = try c.decode([GoalRevision].self, forKey: .revisions)
        self.init()
        for record in records {
            let fresh = try GoalRevision(id: record.id, effectiveAt: record.effectiveAt, kind: record.kind,
                                         priorities: record.priorities, details: record.details)
            guard active == nil else { throw ProfileError.invalidHistory }
            try activate(fresh)
            if let archive = record.archivedAt { try archiveActive(at: archive) }
        }
    }
}

public struct ProfileState: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public var preferences: UserPreferences
    public var goals: GoalHistory
    public init(preferences: UserPreferences = UserPreferences(), goals: GoalHistory = GoalHistory()) {
        schemaVersion = 1
        self.preferences = preferences
        self.goals = goals
    }
    public func validate() throws {
        guard schemaVersion == 1 else { throw ProfileError.invalidHistory }
        try preferences.validate()
        for revision in goals.revisions {
            guard revision.details.count <= 500 else { throw ProfileError.invalidDetails }
        }
    }
}

public enum EquipmentKind: String, Codable, CaseIterable, Sendable {
    case dumbbell, barbell, smith, machine, cable, bodyweight
    public func name(_ language: AppLanguage) -> String {
        switch self {
        case .dumbbell: return language.text("Dumbbells", "Halteres")
        case .barbell: return language.text("Barbell", "Barra")
        case .smith: return language.text("Smith machine", "Smith")
        case .machine: return language.text("Machine", "Máquina")
        case .cable: return language.text("Cable", "Cabo")
        case .bodyweight: return language.text("Body weight", "Peso corporal")
        }
    }
}

public struct CatalogExercise: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let english: String
    public let portuguese: String
    public let muscle: MuscleGroup
    public let equipment: EquipmentKind
    public let loadBasis: LoadBasis
    public func name(_ language: AppLanguage) -> String { language.text(english, portuguese) }
    public func variant(stationID: UUID? = nil) -> ExerciseVariantReference {
        ExerciseVariantReference(id: id, loadBasis: loadBasis, equipmentStationID: stationID)
    }
}

/// Stable identifiers are allocated once and must never be reassigned.
/// Catalog text is general identification, not a training prescription.
public enum ExerciseCatalog {
    public static let version = 1
    private static func exercise(_ number: UInt8, _ en: String, _ pt: String,
                                 _ muscle: MuscleGroup, _ equipment: EquipmentKind, _ basis: LoadBasis) -> CatalogExercise {
        let id = UUID(uuid: (0xA7, 0x10, 0x01, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
        return CatalogExercise(id: id, english: en, portuguese: pt, muscle: muscle, equipment: equipment, loadBasis: basis)
    }
    public static let all: [CatalogExercise] = [
        exercise(1, "Incline dumbbell press", "Supino inclinado com halteres", .upperChest, .dumbbell, .perDumbbell),
        exercise(2, "Flat dumbbell press", "Supino reto com halteres", .chest, .dumbbell, .perDumbbell),
        exercise(3, "Barbell bench press", "Supino reto com barra", .chest, .barbell, .totalBarbell),
        exercise(4, "Chest press", "Supino na máquina", .chest, .machine, .machineStack),
        exercise(5, "Cable fly", "Crucifixo no cabo", .chest, .cable, .machineStack),
        exercise(6, "Dumbbell shoulder press", "Desenvolvimento com halteres", .shoulders, .dumbbell, .perDumbbell),
        exercise(7, "Dumbbell lateral raise", "Elevação lateral com halteres", .shoulders, .dumbbell, .perDumbbell),
        exercise(8, "Cable lateral raise", "Elevação lateral no cabo", .shoulders, .cable, .machineStack),
        exercise(9, "Lat pulldown", "Puxada alta", .back, .cable, .machineStack),
        exercise(10, "Seated machine row", "Remada sentada na máquina", .back, .machine, .machineStack),
        exercise(11, "Pull-up", "Barra fixa", .back, .bodyweight, .bodyweight),
        exercise(12, "Assisted pull-up", "Barra fixa assistida", .back, .machine, .assistedWeight),
        exercise(13, "Dumbbell curl", "Rosca com halteres", .biceps, .dumbbell, .perDumbbell),
        exercise(14, "Cable triceps pushdown", "Tríceps no cabo", .triceps, .cable, .machineStack),
        exercise(15, "Smith squat", "Agachamento no Smith", .quadriceps, .smith, .totalBarbell),
        exercise(16, "Leg press", "Leg press", .quadriceps, .machine, .machineStack),
        exercise(17, "Leg extension", "Cadeira extensora", .quadriceps, .machine, .machineStack),
        exercise(18, "Seated leg curl", "Mesa flexora sentada", .hamstrings, .machine, .machineStack),
        exercise(19, "Romanian deadlift", "Levantamento terra romeno", .hamstrings, .barbell, .totalBarbell),
        exercise(20, "Barbell hip thrust", "Elevação pélvica com barra", .glutes, .barbell, .totalBarbell),
        exercise(21, "Standing calf raise", "Elevação de panturrilha em pé", .calves, .machine, .machineStack),
        exercise(22, "Push-up", "Flexão de braços", .chest, .bodyweight, .bodyweight),
        exercise(23, "Bodyweight squat", "Agachamento livre sem carga", .quadriceps, .bodyweight, .bodyweight),
        exercise(24, "Crunch", "Abdominal", .core, .bodyweight, .bodyweight)
    ]

    public static func matching(_ query: String, muscle: MuscleGroup? = nil) -> [CatalogExercise] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.filter { item in
            (muscle == nil || item.muscle == muscle) &&
            (term.isEmpty || [item.english, item.portuguese].contains {
                $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            })
        }
    }
}
