import Foundation
import SwiftData
import SwiftUI
import TrainerCore

@Model
final class LocalProfileRecord {
    @Attribute(.unique) var key: String
    var payload: Data
    init(key: String = "profile-v1", payload: Data) {
        self.key = key
        self.payload = payload
    }
}

@MainActor
enum ProfilePersistence {
    static func load(_ context: ModelContext) throws -> ProfileState? {
        let records = try context.fetch(FetchDescriptor<LocalProfileRecord>())
        guard let record = records.first(where: { $0.key == "profile-v1" }) else { return nil }
        let state = try JSONDecoder().decode(ProfileState.self, from: record.payload)
        try state.validate()
        return state
    }

    static func save(_ state: ProfileState, in context: ModelContext) throws {
        try state.validate()
        let payload = try JSONEncoder().encode(state)
        let records = try context.fetch(FetchDescriptor<LocalProfileRecord>())
        if let record = records.first(where: { $0.key == "profile-v1" }) {
            record.payload = payload
        } else {
            context.insert(LocalProfileRecord(payload: payload))
        }
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }
}

struct ProfileView: View {
    let state: ProfileState
    let save: (UserPreferences) -> Void
    @State private var draft: UserPreferences

    init(state: ProfileState, save: @escaping (UserPreferences) -> Void) {
        self.state = state
        self.save = save
        _draft = State(initialValue: state.preferences)
    }

    private var language: AppLanguage { state.preferences.language }
    var body: some View {
        Form {
            Section(language.text("Preferences", "Preferências")) {
                Picker(language.text("Language", "Idioma"), selection: $draft.language) {
                    Text("English").tag(AppLanguage.english)
                    Text("Português").tag(AppLanguage.portuguese)
                }
                .accessibilityIdentifier("profile-language")
                Picker(language.text("Weight unit", "Unidade de carga"), selection: $draft.weightUnit) {
                    Text("kg").tag(WeightUnit.kg)
                    Text("lb").tag(WeightUnit.lb)
                }
                .accessibilityIdentifier("profile-unit")
                Picker(language.text("Experience", "Experiência"), selection: $draft.experience) {
                    Text(language.text("Not set", "Não informada")).tag(TrainingExperience.unspecified)
                    Text(language.text("Beginner", "Iniciante")).tag(TrainingExperience.beginner)
                    Text(language.text("Intermediate", "Intermediário")).tag(TrainingExperience.intermediate)
                    Text(language.text("Advanced", "Avançado")).tag(TrainingExperience.advanced)
                }
                Picker(language.text("Training days per week", "Dias de treino por semana"), selection: $draft.trainingDays) {
                    Text(language.text("Not set", "Não informado")).tag(Int?.none)
                    ForEach(1...7, id: \.self) { day in Text(String(day)).tag(Optional(day)) }
                }
                Button(language.text("Save preferences", "Salvar preferências")) { save(draft) }
                    .disabled(draft == state.preferences)
                    .accessibilityIdentifier("profile-save")
            }
            Section(language.text("Privacy", "Privacidade")) {
                Label(language.text("Stored on this iPhone", "Armazenado neste iPhone"), systemImage: "lock.shield")
                Text(language.text("No account, cloud sync or analytics in this increment.",
                                   "Sem conta, sincronização em nuvem ou análise de uso nesta etapa."))
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            }
        }
        .navigationTitle(language.text("Profile", "Perfil"))
        .onChange(of: state.preferences) { _, value in draft = value }
    }
}

struct GoalsView: View {
    let history: GoalHistory
    let language: AppLanguage
    let activate: (GoalKind, Set<MuscleGroup>, String) -> Void
    let archive: () -> Void
    @State private var editing = false
    @State private var confirmingArchive = false

    var body: some View {
        List {
            Section(language.text("Current goal", "Objetivo atual")) {
                if let active = history.active {
                    goalDetails(active)
                    Button(language.text("Archive goal", "Arquivar objetivo"), role: .destructive) {
                        confirmingArchive = true
                    }
                } else {
                    Text(language.text("No active goal", "Nenhum objetivo ativo"))
                        .foregroundStyle(.secondary)
                }
                Button(language.text("Set a new goal", "Definir novo objetivo")) {
                    editing = true
                }
                .accessibilityIdentifier("goal-new")
            }
            Section(language.text("Goal history", "Histórico de objetivos")) {
                let past = history.revisions.filter { $0.archivedAt != nil }.reversed()
                if past.isEmpty {
                    Text(language.text("No previous goals", "Nenhum objetivo anterior"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(past)) { goal in goalDetails(goal) }
                }
            }
        }
        .navigationTitle(language.text("Goals", "Objetivos"))
        .sheet(isPresented: $editing) {
            GoalEditor(language: language, previous: history.active) { kind, muscles, details in
                activate(kind, muscles, details)
                editing = false
            }
        }
        .confirmationDialog(language.text("Archive the current goal?", "Arquivar o objetivo atual?"), isPresented: $confirmingArchive) {
            Button(language.text("Archive", "Arquivar"), role: .destructive, action: archive)
            Button(language.text("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(language.text("Past goals remain in history.", "Os objetivos anteriores permanecem no histórico."))
        }
    }

    private func goalDetails(_ goal: GoalRevision) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(goal.kind.name(language)).font(.headline)
            Text(goal.effectiveAt, format: .dateTime.day().month().year())
                .font(.caption).foregroundStyle(.secondary)
            if !goal.priorities.isEmpty {
                Text(MuscleGroup.allCases.filter { goal.priorities.contains($0) }.map { $0.name(language) }.joined(separator: " · "))
                    .font(.subheadline)
            }
            if !goal.details.isEmpty { Text(goal.details).font(.subheadline) }
            if let date = goal.archivedAt {
                Text(language.text("Archived", "Arquivado") + " · " + date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier(goal.archivedAt == nil ? "goal-active" : "goal-past")
    }
}

struct GoalEditor: View {
    let language: AppLanguage
    let save: (GoalKind, Set<MuscleGroup>, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: GoalKind
    @State private var priorities: Set<MuscleGroup>
    @State private var details: String

    init(language: AppLanguage, previous: GoalRevision?, save: @escaping (GoalKind, Set<MuscleGroup>, String) -> Void) {
        self.language = language
        self.save = save
        _kind = State(initialValue: previous?.kind ?? .other)
        _priorities = State(initialValue: previous?.priorities ?? [])
        _details = State(initialValue: previous?.details ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(language.text("Objective", "Objetivo")) {
                    Picker(language.text("Goal type", "Tipo de objetivo"), selection: $kind) {
                        ForEach(GoalKind.allCases) { item in Text(item.name(language)).tag(item) }
                    }
                    TextField(language.text("Optional details", "Detalhes opcionais"), text: $details, axis: .vertical)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("goal-details")
                    Text(language.text("A new revision starts when you save. Previous goals remain in history.",
                                       "Uma nova revisão começa ao salvar. Os objetivos anteriores permanecem no histórico."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(language.text("Muscle priorities", "Prioridades musculares")) {
                    ForEach(MuscleGroup.allCases) { muscle in
                        Toggle(muscle.name(language), isOn: Binding(
                            get: { priorities.contains(muscle) },
                            set: { selected in
                                if selected { priorities.insert(muscle) } else { priorities.remove(muscle) }
                            }
                        ))
                    }
                }
            }
            .navigationTitle(language.text("New goal", "Novo objetivo"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "Cancelar")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Save goal", "Salvar objetivo")) { save(kind, priorities, details) }
                        .disabled(details.count > 500)
                        .accessibilityIdentifier("goal-save")
                }
            }
        }
    }
}

struct CatalogView: View {
    let language: AppLanguage
    @State private var query = ""
    @State private var muscle: MuscleGroup?
    var body: some View {
        List {
            Picker(language.text("Muscle group", "Grupo muscular"), selection: $muscle) {
                Text(language.text("All", "Todos")).tag(MuscleGroup?.none)
                ForEach(MuscleGroup.allCases) { group in Text(group.name(language)).tag(Optional(group)) }
            }
            let results = ExerciseCatalog.matching(query, muscle: muscle)
            if results.isEmpty {
                Text(language.text("No matching exercises", "Nenhum exercício encontrado"))
            }
            ForEach(results) { exercise in
                NavigationLink {
                    CatalogDetail(exercise: exercise, language: language)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exercise.name(language)).font(.headline)
                        Text(exercise.muscle.name(language) + " · " + exercise.equipment.name(language))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("catalog-" + exercise.id.uuidString)
            }
        }
        .searchable(text: $query, prompt: language.text("Find an exercise", "Buscar exercício"))
        .navigationTitle(language.text("Exercises", "Exercícios"))
    }
}

struct CatalogDetail: View {
    let exercise: CatalogExercise
    let language: AppLanguage
    var body: some View {
        Form {
            LabeledContent(language.text("Muscle group", "Grupo muscular"), value: exercise.muscle.name(language))
            LabeledContent(language.text("Equipment", "Equipamento"), value: exercise.equipment.name(language))
            LabeledContent(language.text("Load basis", "Referência de carga"), value: basisName)
            Text(language.text("Catalog version", "Versão do catálogo") + " " + String(ExerciseCatalog.version))
                .foregroundStyle(.secondary)
        }
        .navigationTitle(exercise.name(language))
    }

    private var basisName: String {
        switch exercise.loadBasis {
        case .perDumbbell: return language.text("Per dumbbell", "Por halter")
        case .totalBarbell: return language.text("Total bar load", "Carga total da barra")
        case .machineStack: return language.text("Machine scale", "Escala da máquina")
        case .bodyweight: return language.text("Body weight", "Peso corporal")
        case .addedWeight: return language.text("Added weight", "Carga adicional")
        case .assistedWeight: return language.text("Assistance", "Assistência")
        case .none: return language.text("No external load", "Sem carga externa")
        }
    }
}
