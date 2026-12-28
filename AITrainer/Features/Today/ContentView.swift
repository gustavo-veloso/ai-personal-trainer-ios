import Foundation
import SwiftUI

struct ContentView: View {
    private var buildLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return String(
            format: NSLocalizedString("build.format", comment: "App version and build number"),
            locale: Locale.current,
            version, build
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("app.title")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("app-title")

            Text(buildLabel)
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("build-version")
        }
        .multilineTextAlignment(.center)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
