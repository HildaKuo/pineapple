import SwiftData
import SwiftUI

/// Imports workout history and routines from Hevy using the user's API key.
struct HevyImportView: View {
    @Environment(\.modelContext) private var context
    @State private var apiKey = Keychain.read(Self.keychainAccount) ?? ""
    @State private var isImporting = false
    @State private var status: String?
    @State private var errorMessage: String?

    static let keychainAccount = "hevyAPIKey"

    var body: some View {
        Form {
            Section {
                SecureField("API key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Hevy API key")
            } footer: {
                Text("Needs Hevy Pro. Find it at hevy.com > Settings > Developer. The key is stored only in this phone's Keychain.")
            }

            Section {
                Button {
                    Task { await runImport() }
                } label: {
                    if isImporting {
                        HStack {
                            ProgressView()
                            Text("Importing…")
                        }
                    } else {
                        Label("Import Workouts & Routines", systemImage: "square.and.arrow.down")
                    }
                }
                .disabled(isImporting || trimmedKey.isEmpty)
            } footer: {
                Text("Items imported before are skipped, so you can run this again.")
            }

            if let status {
                Section { Text(status) }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }

            if Keychain.read(Self.keychainAccount) != nil {
                Section {
                    Button("Forget API Key", role: .destructive) {
                        Keychain.delete(Self.keychainAccount)
                        apiKey = ""
                    }
                }
            }
        }
        .navigationTitle("Import from Hevy")
    }

    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func runImport() async {
        isImporting = true
        status = nil
        errorMessage = nil
        defer { isImporting = false }

        let key = trimmedKey
        do {
            let client = HevyClient(apiKey: key)
            async let workouts = client.allWorkouts()
            async let routines = client.allRoutines()
            let (fetchedWorkouts, fetchedRoutines) = try await (workouts, routines)
            Keychain.save(key, for: Self.keychainAccount)

            var importer = HevyImporter(context: context)
            let result = try importer.importAll(workouts: fetchedWorkouts, routines: fetchedRoutines)
            status = "Imported \(result.workouts) workouts and \(result.routines) routines. Added \(result.newExercises) new exercises."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
