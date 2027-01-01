import SwiftData
import SwiftUI

@main
struct AITrainerApp: App {
    private let container = try? ModelContainer(
        for: LocalProfileRecord.self, LocalWorkoutRecord.self,
        configurations: ModelConfiguration(cloudKitDatabase: .none)
    )

    var body: some Scene {
        WindowGroup {
            if let container {
                ContentView().modelContainer(container)
            } else {
                ContentUnavailableView(
                    "Local storage unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Não foi possível abrir o armazenamento local. Nenhum dado foi apagado.")
                )
            }
        }
    }
}
