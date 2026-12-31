import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppDependencies.self) private var deps

    @State private var azureKey = ""
    @State private var azureRegion = ""
    @State private var geminiKey = ""
    @State private var statusMessage: String?
    @State private var showResetConfirm = false
    @State private var showBackupPicker = false
    @State private var showRestoreResult = false
    @State private var restoreResult = ""

    var body: some View {
        @Bindable var bindableDeps = deps

        NavigationStack {
            Form {
                Section {
                    SecureField("Azure Speech Subscription Key", text: $azureKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Azure Region (e.g., eastus, westeurope)", text: $azureRegion)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Tier 2: Azure AI Speech (Optional)")
                } footer: {
                    Text("Stored on-device in the iOS Keychain — never committed to git. If blank, \"Score Pronunciation\" falls back safely to free on-device Tier 1.")
                }

                Section {
                    SecureField("Gemini API Key", text: $geminiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Model Name", text: $bindableDeps.geminiModelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Tier 3: Gemini Fix-It Coach (Optional)")
                } footer: {
                    Text("Called ONLY when a word or phoneme scores below the threshold below. Default model: gemini-2.5-flash (free tier).")
                }

                Section("Coaching Threshold & Quota Guard") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Trigger Tier 3 Coach Below")
                            Spacer()
                            Text("\(Int(deps.coachThreshold))/100")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $bindableDeps.coachThreshold, in: 50...95, step: 5)
                    }

                    QuotaMeterView(
                        usedMinutes: deps.quotaTracker.usedMinutes(),
                        capMinutes: deps.quotaTracker.monthlyCapMinutes
                    )

                    Button("Reset Monthly Usage Counter") {
                        deps.quotaTracker.resetCurrentMonth()
                        deps.notifyCredentialsChanged()
                        statusMessage = "Monthly Azure usage counter reset to 0.0 min."
                    }
                }

                Section {
                    Button("Save Keys to Keychain") {
                        saveKeys()
                    }
                    .font(.headline)

                    Button("Clear Saved API Keys", role: .destructive) {
                        deps.keychain.clearAll()
                        azureKey = ""
                        azureRegion = ""
                        geminiKey = ""
                        deps.notifyCredentialsChanged()
                        statusMessage = "Removed all API keys from the iOS Keychain."
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

                Section {
                    ShareLink(
                        item: ProgressBackupExport(progress: deps.adaptiveStore.snapshot),
                        preview: SharePreview("Language Coach backup")
                    ) {
                        Label("Save or Send Backup", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showBackupPicker = true
                    } label: {
                        Label("Restore from Backup", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Backup & Transfer")
                } footer: {
                    Text("Save the file to iCloud Drive or AirDrop it, then restore it on your other device. Restoring adds to the progress already there. API keys are never included, so enter those on each device.")
                }

                Section("Adaptive Data") {
                    Button("Reset Local Learning History", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear(perform: loadKeys)
            .fileImporter(isPresented: $showBackupPicker, allowedContentTypes: [.json], onCompletion: restoreBackup)
            .alert("Restore from Backup", isPresented: $showRestoreResult) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(restoreResult)
            }
            .confirmationDialog(
                "Reset all local phoneme stats, writing errors, SRS schedules, and session logs?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Everything", role: .destructive) {
                    deps.adaptiveStore.resetAllData()
                    statusMessage = "Cleared local AdaptiveStore history."
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func restoreBackup(_ selection: Result<URL, Error>) {
        Task {
            do {
                let url = try selection.get()
                // Off the main thread: a file in iCloud Drive may still need to download.
                let backup = try await Task.detached { try ProgressBackup.read(from: url) }.value
                let added = try deps.adaptiveStore.restore(backup)
                let date = backup.createdAt.formatted(date: .abbreviated, time: .shortened)
                restoreResult = added == 0
                    ? "Restored the backup from \(date). It had no practice sessions that weren't already here."
                    : "Restored the backup from \(date). Practice sessions added: \(added)."
            } catch {
                restoreResult = error.localizedDescription
            }
            showRestoreResult = true
        }
    }

    private func loadKeys() {
        azureKey = deps.keychain.read(.azureSpeechKey)
        azureRegion = deps.keychain.read(.azureSpeechRegion)
        geminiKey = deps.keychain.read(.geminiAPIKey)
    }

    private func saveKeys() {
        let savedAzure = deps.keychain.save(azureKey, for: .azureSpeechKey)
        let savedRegion = deps.keychain.save(azureRegion, for: .azureSpeechRegion)
        let savedGemini = deps.keychain.save(geminiKey, for: .geminiAPIKey)
        deps.notifyCredentialsChanged()

        if savedAzure && savedRegion && savedGemini {
            statusMessage = "Saved securely in iOS Keychain."
        } else {
            statusMessage = "Could not save one or more keys to Keychain."
        }
    }
}
