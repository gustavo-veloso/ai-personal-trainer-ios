import Foundation
import SwiftData
import SwiftUI
import TrainerCore

@Model
final class LocalWorkoutRecord {
    @Attribute(.unique) var key: String
    var payload: Data
    init(key: String = "workout-v1", payload: Data) { self.key = key; self.payload = payload }
}

@MainActor
enum WorkoutPersistence {
    static func load(_ context: ModelContext) throws -> WorkoutState {
        let records = try context.fetch(FetchDescriptor<LocalWorkoutRecord>())
        guard let record = records.first(where: { $0.key == "workout-v1" }) else { return WorkoutState() }
        let result = try JSONDecoder().decode(WorkoutState.self, from: record.payload)
        try result.validate()
        return result
    }

    static func save(_ state: WorkoutState, in context: ModelContext) throws {
        try state.validate()
        let payload = try JSONEncoder().encode(state)
        let records = try context.fetch(FetchDescriptor<LocalWorkoutRecord>())
        if let record = records.first(where: { $0.key == "workout-v1" }) {
            record.payload = payload
        } else { context.insert(LocalWorkoutRecord(payload: payload)) }
        do { try context.save() } catch { context.rollback(); throw error }
    }
}

struct WorkoutHomeView: View {
    let state: WorkoutState
    let profile: ProfileState
    let save: (WorkoutState) -> Bool
    @State private var adding = false
    @State private var inputError = false
    private var language: AppLanguage { profile.preferences.language }

    var body: some View {
        Group {
            if let session = state.active {
                ActiveWorkoutView(session: session, state: state, language: language, save: save)
            } else {
                List {
                    Section(language.text("Session plan", "Plano da sessão")) {
                        if state.draftPlan.isEmpty {
                            Text(language.text("Add the exercises you want to perform.", "Adicione os exercícios que deseja executar."))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(state.draftPlan) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(name(item)).font(.headline)
                                Text("\(item.sets) × \(item.minReps)–\(item.maxReps) · \(item.rest.seconds)s")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let station = item.stationName {
                                    Text(station).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    apply { $0.remove(item.id) }
                                } label: { Label(language.text("Remove", "Remover"), systemImage: "trash") }
                            }
                        }
                        Button {
                            adding = true
                        } label: {
                            Label(language.text("Add exercise", "Adicionar exercício"), systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("workout-add")
                        Button(language.text("Start workout", "Iniciar treino")) {
                            apply { try $0.start(unit: profile.preferences.weightUnit, goalRevisionID: profile.goals.active?.id, at: Date()) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(state.draftPlan.isEmpty)
                        .accessibilityIdentifier("workout-start")
                    }
                    Section {
                        NavigationLink {
                            WorkoutHistoryScreen(history: state.history, language: language)
                        } label: {
                            Label(language.text("Workout history", "Histórico de treinos"), systemImage: "clock.arrow.circlepath")
                        }
                        .accessibilityIdentifier("workout-history")
                    }
                }
                .navigationTitle(language.text("Workout", "Treino"))
                .sheet(isPresented: $adding) {
                    WorkoutPlanEditor(language: language, excluded: Set(state.draftPlan.map { $0.variant.id })) {
                        exercise, station, sets, low, high, rest in
                        if apply({ try $0.add(exercise: exercise, station: station, sets: sets, minReps: low, maxReps: high, restSeconds: rest) }) {
                            adding = false
                        }
                    }
                }
            }
        }
        .alert(language.text("Check the workout inputs", "Verifique os dados do treino"), isPresented: $inputError) {
            Button("OK", role: .cancel) {}
        }
    }

    @discardableResult private func apply(_ update: (inout WorkoutState) throws -> Void) -> Bool {
        var next = state
        do { try update(&next); return save(next) }
        catch { inputError = true; return false }
    }

    private func name(_ plan: ManualExercisePlan) -> String {
        ExerciseCatalog.all.first { $0.id == plan.variant.id }?.name(language) ?? language.text("Exercise", "Exercício")
    }
}

private struct WorkoutPlanEditor: View {
    let language: AppLanguage
    let excluded: Set<UUID>
    let save: (CatalogExercise, String, Int, Int, Int, Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var exerciseID: UUID?
    @State private var station = ""
    @State private var sets = 3
    @State private var low = 8
    @State private var high = 12
    @State private var rest = 90
    private var exercise: CatalogExercise? { ExerciseCatalog.all.first { $0.id == exerciseID } }

    var body: some View {
        NavigationStack {
            Form {
                Section(language.text("Exercise", "Exercício")) {
                    Picker(language.text("Select exercise", "Selecionar exercício"), selection: $exerciseID) {
                        Text(language.text("Choose", "Escolher")).tag(UUID?.none)
                        ForEach(ExerciseCatalog.all.filter { !excluded.contains($0.id) }) { item in
                            Text(item.name(language)).tag(Optional(item.id))
                        }
                    }
                    .accessibilityIdentifier("plan-exercise")
                    if exercise?.requiresKnownStation == true {
                        TextField(language.text("Gym and station (optional)", "Academia e estação (opcional)"), text: $station)
                        Text(language.text("Use the same unique station name only for the same equipment. Without a station, previous machine loads are not compared.",
                                           "Use o mesmo nome único somente para o mesmo equipamento. Sem estação, as cargas anteriores não são comparadas."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section(language.text("Your targets", "Seus alvos")) {
                    Stepper(language.text("Sets", "Séries") + ": \(sets)", value: $sets, in: 1...6)
                    Stepper(language.text("Minimum reps", "Repetições mínimas") + ": \(low)", value: $low, in: 1...high)
                    Stepper(language.text("Maximum reps", "Repetições máximas") + ": \(high)", value: $high, in: low...200)
                    Stepper(language.text("Rest", "Descanso") + ": \(rest)s", value: $rest, in: 15...600, step: 15)
                    Text(language.text("Editable starting values, not training recommendations.", "Valores iniciais editáveis, não são recomendações de treino."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(language.text("Add exercise", "Adicionar exercício"))
            .onChange(of: exerciseID) { _, _ in station = "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "Cancelar")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Add", "Adicionar")) {
                        if let exercise { save(exercise, station, sets, low, high, rest) }
                    }
                    .disabled(exercise == nil || station.count > 100)
                    .accessibilityIdentifier("plan-add")
                }
            }
        }
    }
}

private struct ActiveWorkoutView: View {
    let session: ManualSession
    let state: WorkoutState
    let language: AppLanguage
    let save: (WorkoutState) -> Bool
    @State private var selected: UUID?
    @State private var inputError = false
    @State private var finishConfirm = false
    @State private var cancelConfirm = false

    private var current: ManualExercisePlan? {
        session.plan.first { $0.id == selected } ?? session.plan.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(language.text("Workout in progress", "Treino em andamento"))
                            .font(.headline)
                        Text(session.workout.startedAt, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(session.workout.sets.count)/\(session.entries.count)")
                        .font(.title3.bold()).monospacedDigit()
                        .accessibilityLabel(language.text("Confirmed sets", "Séries confirmadas"))
                }
                ProgressView(value: Double(session.workout.sets.count), total: Double(max(1, session.entries.count)))
                    .tint(.green)
                if let timer = session.activeRest {
                    RestTimerCard(timer: timer, language: language) {
                        apply { try $0.startNextSet(at: Date()) }
                    }
                }
                Picker(language.text("Exercise", "Exercício"), selection: Binding(
                    get: { current?.id },
                    set: { selected = $0 }
                )) {
                    ForEach(session.plan) { plan in
                        Text(name(plan)).tag(Optional(plan.id))
                    }
                }
                .accessibilityIdentifier("active-exercise")
                if let plan = current {
                    Text(name(plan)).font(.title2.bold())
                    Text("\(plan.minReps)–\(plan.maxReps) " + language.text("reps", "repetições") + " · \(plan.rest.seconds)s")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let station = plan.stationName { Text(station).font(.caption).foregroundStyle(.secondary) }
                    let previous = state.previous(for: plan, before: session.workout.startedAt)
                    if let date = previous.first?.confirmedAt {
                        Text(language.text("Previous: ", "Anterior: ") + date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(language.text("No comparable previous result", "Sem resultado anterior comparável"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text(language.text("Set", "Série")).frame(width: 28)
                        Text(language.text("Load", "Carga") + " (\(session.unit.rawValue))").frame(maxWidth: .infinity)
                        Text("Reps").frame(maxWidth: .infinity)
                        Text("RIR").frame(width: 58)
                        Image(systemName: "checkmark").frame(width: 40)
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    ForEach(session.entries.filter({ $0.planID == plan.id })) { entry in
                        let historic = previous.first { $0.index == entry.index }
                        SetEntryRow(entry: entry, previous: historic, confirmed: session.confirmed(entry.id),
                                    unit: session.unit, bodyweight: plan.variant.loadBasis == .bodyweight || plan.variant.loadBasis == .none,
                                    restActive: session.activeRest != nil, language: language,
                                    update: { updated in apply { try $0.update(updated) } },
                                    confirm: { apply { try $0.confirm(entry.id, at: Date()) } })
                    }
                }
                Button(language.text("Finish workout", "Finalizar treino")) { finishConfirm = true }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .disabled(session.workout.sets.isEmpty)
                    .accessibilityIdentifier("workout-finish")
                if session.workout.sets.isEmpty {
                    Button(language.text("Cancel empty workout", "Cancelar treino vazio"), role: .destructive) {
                        cancelConfirm = true
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(language.text("Workout", "Treino"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .alert(language.text("Check the set", "Verifique a série"), isPresented: $inputError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(language.text("Enter valid repetitions and load. Confirm sets in order and start the next set after rest.",
                               "Informe repetições e carga válidas. Confirme as séries em ordem e inicie a próxima após o descanso."))
        }
        .confirmationDialog(language.text("Cancel empty workout?", "Cancelar treino vazio?"), isPresented: $cancelConfirm) {
            Button(language.text("Cancel workout", "Cancelar treino"), role: .destructive) {
                apply { try $0.cancelEmpty() }
            }
            Button(language.text("Keep workout", "Manter treino"), role: .cancel) {}
        }
        .confirmationDialog(language.text("Finish this workout?", "Finalizar este treino?"), isPresented: $finishConfirm) {
            Button(language.text("Save completed sets", "Salvar séries confirmadas")) {
                apply { try $0.finish(at: Date()) }
            }
            Button(language.text("Cancel", "Cancelar"), role: .cancel) {}
        } message: {
            Text(language.text("Only confirmed sets enter history. Unconfirmed entries are not counted.",
                               "Somente séries confirmadas entram no histórico. As demais não são contabilizadas."))
        }
    }

    private func name(_ plan: ManualExercisePlan) -> String {
        ExerciseCatalog.all.first { $0.id == plan.variant.id }?.name(language) ?? language.text("Exercise", "Exercício")
    }

    private func apply(_ update: (inout WorkoutState) throws -> Void) {
        var next = state
        do { try update(&next); _ = save(next) } catch { inputError = true }
    }
}

private struct SetEntryRow: View {
    let entry: SetEntry
    let previous: ConfirmedSet?
    let confirmed: ConfirmedSet?
    let unit: WeightUnit
    let bodyweight: Bool
    let restActive: Bool
    let language: AppLanguage
    let update: (SetEntry) -> Void
    let confirm: () -> Void

    private func binding(_ key: WritableKeyPath<SetEntry, String>) -> Binding<String> {
        Binding(get: { entry[keyPath: key] }, set: {
            var next = entry
            next[keyPath: key] = $0
            update(next)
        })
    }

    private func loadLabel(_ load: RecordedLoad?) -> String {
        guard let value = load?.amount(in: unit) else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(String(entry.index)).font(.subheadline.bold()).frame(width: 28)
                if bodyweight {
                    Text("—").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                } else {
                    TextField(loadLabel(previous?.load), text: binding(\.loadText))
                        .keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                        .foregroundStyle(.green).frame(maxWidth: .infinity)
                        .accessibilityLabel(language.text("Load", "Carga"))
                        .accessibilityIdentifier("set-load-\(entry.index)")
                        .disabled(confirmed != nil)
                }
                TextField(previous.map { String($0.repetitions) } ?? "—", text: binding(\.repsText))
                    .keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    .foregroundStyle(.green).frame(maxWidth: .infinity)
                    .accessibilityLabel(language.text("Repetitions", "Repetições"))
                    .accessibilityIdentifier("set-reps-\(entry.index)")
                    .disabled(confirmed != nil)
                Menu {
                    ForEach(RepetitionsInReserve.allCases, id: \.self) { rir in
                        Button(rir == .unknown ? language.text("Unknown", "Não informado") : rir.rawValue) {
                            var next = entry; next.rir = rir; update(next)
                        }
                    }
                } label: {
                    Text(entry.rir == .unknown ? (previous?.rir == .unknown ? "—" : previous?.rir.rawValue ?? "—") : entry.rir.rawValue)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(entry.rir == .unknown ? Color.secondary : Color.green)
                        .frame(width: 58, height: 36)
                        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }
                .disabled(confirmed != nil)
                .accessibilityLabel("RIR")
                Button(action: confirm) {
                    Image(systemName: confirmed == nil ? "checkmark.circle" : "checkmark.circle.fill")
                        .font(.title2).foregroundStyle(confirmed == nil ? Color.secondary : Color.green)
                        .frame(width: 40, height: 44)
                }
                .disabled(confirmed != nil || restActive || entry.repsText.isEmpty)
                .accessibilityLabel(language.text("Confirm set", "Confirmar série") + " \(entry.index)")
                .accessibilityIdentifier("set-confirm-\(entry.index)")
            }
            if let previous {
                Text(language.text("Previous", "Anterior") + ": " + loadLabel(previous.load) + " · \(previous.repetitions) · " +
                     (previous.rir == .unknown ? "—" : previous.rir.rawValue))
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.leading, 36)
            }
            TextField(previous?.notes ?? language.text("Comment", "Comentário"), text: binding(\.notes), axis: .vertical)
                .lineLimit(1...2)
                .font(.caption).foregroundStyle(.green)
                .padding(7).background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                .disabled(confirmed != nil)
        }
        .padding(8)
        .background(confirmed == nil ? Color.secondary.opacity(0.06) : Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct RestTimerCard: View {
    let timer: ActiveRest
    let language: AppLanguage
    let next: () -> Void

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1.0)) { context in
            RestTimerSnapshot(timer: timer, date: context.date, language: language, next: next)
        }
    }
}

private struct RestTimerSnapshot: View {
    let timer: ActiveRest
    let date: Date
    let language: AppLanguage
    let next: () -> Void

    private var elapsed: Int? { timer.elapsed(at: date) }
    private var seconds: Int { elapsed ?? 0 }
    private var overtime: Int { max(0, seconds - timer.target.seconds) }
    private var remaining: Int { max(0, timer.target.seconds - seconds) }
    private var color: Color { overtime > 0 ? .red : .green }
    private var countdown: String { overtime > 0 ? "+" + formatTime(overtime) : formatTime(remaining) }
    private var detail: String {
        let elapsedLabel = language.text("Elapsed", "Decorrido")
        let targetLabel = language.text("Target", "Alvo")
        return "\(elapsedLabel): \(formatTime(seconds)) · \(targetLabel): \(formatTime(timer.target.seconds))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(language.text("Rest", "Descanso")).font(.headline)
                Spacer()
                Text(countdown)
                    .font(.title.bold())
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .accessibilityIdentifier("rest-countdown")
            }
            ProgressView(value: Double(remaining), total: Double(timer.target.seconds))
                .tint(color)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            if elapsed == nil {
                Text(language.text("Check device clock", "Verifique o relógio do aparelho")).foregroundStyle(.red)
            }
            Button(language.text("Start next set", "Iniciar próxima série"), action: next)
                .buttonStyle(.borderedProminent)
                .disabled(elapsed == nil)
                .accessibilityIdentifier("rest-next")
        }
        .padding(14)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }

    private func formatTime(_ value: Int) -> String {
        String(format: "%02d:%02d", value / 60, value % 60)
    }
}

private struct WorkoutHistoryScreen: View {
    let history: [ManualSession]
    let language: AppLanguage
    var body: some View {
        List {
            if history.isEmpty { Text(language.text("No completed workouts", "Nenhum treino concluído")).foregroundStyle(.secondary) }
            ForEach(history.reversed()) { session in
                NavigationLink {
                    List {
                        ForEach(session.plan) { plan in
                            Section(ExerciseCatalog.all.first { $0.id == plan.variant.id }?.name(language) ?? language.text("Exercise", "Exercício")) {
                                ForEach(session.workout.sets.filter { $0.variant.id == plan.variant.id }, id: \.id) { set in
                                    VStack(alignment: .leading, spacing: 3) {
                                        let load = (set.load?.amount).map { $0.formatted(.number.precision(.fractionLength(0...2))) } ?? "—"
                                        Text("\(set.index) · \(load) \(set.load?.unit?.rawValue ?? "") · \(set.repetitions) reps · RIR " + (set.rir == .unknown ? "—" : set.rir.rawValue))
                                        if let rest = session.rests.first(where: { $0.id == set.id }) {
                                            Text(language.text("Rest", "Descanso") + " \(rest.measurement.actualSeconds)s / \(rest.measurement.target.seconds)s")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        if let notes = set.notes { Text(notes).font(.caption) }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle(session.workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                } label: {
                    VStack(alignment: .leading) {
                        Text(session.workout.startedAt, format: .dateTime.day().month().year().hour().minute())
                            .font(.headline)
                        Text("\(session.workout.sets.count) " + language.text("confirmed sets", "séries confirmadas"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("history-session")
            }
        }
        .navigationTitle(language.text("History", "Histórico"))
    }
}
