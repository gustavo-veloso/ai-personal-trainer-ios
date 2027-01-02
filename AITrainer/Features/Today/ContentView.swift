import Foundation
import SwiftData
import SwiftUI
import TrainerCore

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @State private var state = ProfileState()
    @State private var workoutState = WorkoutState()
    @State private var selectedTab = 0
    @State private var loaded = false
    @State private var loadFailed = false
    @State private var saveFailed = false

    private var language: AppLanguage { state.preferences.language }
    private var accent: Color { Color(red: 0.04, green: 0.56, blue: 0.47) }
    private var buildLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "Version \(version) (build \(build))"
    }

    var body: some View {
        Group {
            if loaded {
                TabView(selection: $selectedTab) {
                    NavigationStack { today }
                        .tabItem { Label(language.text("Today", "Hoje"), systemImage: "house") }.tag(0)
                    NavigationStack { WorkoutHomeView(state: workoutState, profile: state, save: commitWorkout) }
                        .tabItem { Label(language.text("Workout", "Treino"), systemImage: "figure.strengthtraining.traditional") }.tag(1)
                    NavigationStack { CatalogView(language: language) }
                        .tabItem { Label(language.text("Exercises", "Exercícios"), systemImage: "dumbbell") }.tag(2)
                    NavigationStack {
                        GoalsView(history: state.goals, language: language, activate: activate, archive: archive)
                    }
                    .tabItem { Label(language.text("Goals", "Objetivos"), systemImage: "target") }.tag(3)
                    NavigationStack {
                        ProfileView(state: state) { preferences in
                            var next = state
                            next.preferences = preferences
                            commit(next)
                        }
                    }
                    .tabItem { Label(language.text("Profile", "Perfil"), systemImage: "person.crop.circle") }.tag(4)
                }
                .tint(accent)
            } else if loadFailed {
                ContentUnavailableView {
                    Label("Local data unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Não foi possível abrir os dados. Nenhum dado foi apagado.")
                } actions: {
                    Button("Try again / Tentar novamente", action: load)
                }
            } else {
                ProgressView()
            }
        }
        .task { if !loaded { load() } }
        .alert(language.text("Could not save", "Não foi possível salvar"), isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(language.text("Previous data was kept. Try again.", "Os dados anteriores foram preservados. Tente novamente."))
        }
    }

    private var today: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Upplus.ai").font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("app-title")
                    Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Label(language.text("Your goal", "Seu objetivo"), systemImage: "target")
                        .font(.headline).foregroundStyle(accent)
                    if let goal = state.goals.active {
                        Text(goal.kind.name(language)).font(.title2.bold())
                        Text(MuscleGroup.allCases.filter { goal.priorities.contains($0) }.map { $0.name(language) }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(language.text("Set your first goal in Goals.", "Defina seu primeiro objetivo em Objetivos."))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 8) {
                    Label(language.text("Exercise catalog", "Catálogo de exercícios"), systemImage: "dumbbell")
                        .font(.headline)
                    Text(language.text("Choose an exercise and check its equipment and load basis.",
                                       "Escolha um exercício e consulte o equipamento e a referência de carga."))
                        .foregroundStyle(.secondary)
                    NavigationLink {
                        CatalogView(language: language)
                    } label: {
                        Text(language.text("Browse exercises", "Ver exercícios"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(18)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                Button {
                    selectedTab = 1
                } label: {
                    Label(workoutState.active == nil ? language.text("Prepare a workout", "Preparar treino") :
                          language.text("Resume workout", "Retomar treino"), systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("today-workout")
                Text(buildLabel).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("build-version")
            }
            .padding(20)
        }
    }

    private func load() {
        do {
            if let saved = try ProfilePersistence.load(context) {
                state = saved
            } else {
                let language: AppLanguage = Locale.preferredLanguages.first?.hasPrefix("pt") == true ? .portuguese : .english
                let unit: WeightUnit = Locale.current.region?.identifier == "US" ? .lb : .kg
                state = ProfileState(preferences: UserPreferences(language: language, weightUnit: unit))
            }
            workoutState = try WorkoutPersistence.load(context)
            loadFailed = false
            loaded = true
        } catch { loadFailed = true }
    }

    private func commit(_ next: ProfileState) {
        do {
            try ProfilePersistence.save(next, in: context)
            state = next
        } catch { saveFailed = true }
    }

    private func commitWorkout(_ next: WorkoutState) -> Bool {
        do {
            try WorkoutPersistence.save(next, in: context)
            workoutState = next
            return true
        } catch { saveFailed = true; return false }
    }

    private func activate(_ kind: GoalKind, _ priorities: Set<MuscleGroup>, _ details: String) {
        do {
            var next = state
            try next.goals.activate(GoalRevision(effectiveAt: Date(), kind: kind, priorities: priorities, details: details))
            commit(next)
        } catch { saveFailed = true }
    }

    private func archive() {
        do {
            var next = state
            try next.goals.archiveActive(at: Date())
            commit(next)
        } catch { saveFailed = true }
    }
}
