import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppDependencies.self) private var deps

    @AppStorage(LiveConversationService.modelSettingKey) private var liveModel = ""
    @AppStorage("live_correction_style") private var correctionStyle = CorrectionStyle.balanced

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
                    Text("Detailed scoring with Azure (optional)")
                } footer: {
                    Text("Your keys stay on this device. Without an Azure key, you still get the free quick check.")
                }

                Section {
                    SecureField("Gemini API Key", text: $geminiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Model Name", text: $bindableDeps.geminiModelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Coaching tips with Gemini (optional)")
                } footer: {
                    Text("Only used when a word or sound scores below the coaching level you set.")
                }

                Section {
                    Picker("Corrections", selection: $correctionStyle) {
                        ForEach(CorrectionStyle.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("Live model (blank = automatic)", text: $liveModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Live conversation")
                } footer: {
                    Text("Uses your Gemini key. Your voice goes to Google while you talk. On the free plan Google may use it to improve its products, and people may review it.")
                }

                Section("Coaching level and usage") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Give tips below")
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

                    Button("Reset usage counter") {
                        deps.quotaTracker.resetCurrentMonth()
                        deps.notifyCredentialsChanged()
                        statusMessage = "Monthly Azure usage counter reset to 0.0 min."
                    }
                }

                Section {
                    Button("Save keys") {
                        saveKeys()
                    }
                    .font(.headline)

                    Button("Remove saved keys", role: .destructive) {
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

                Section {
                    Button("Erase learning history", role: .destructive) {
                        showResetConfirm = true
                    }
                } header: {
                    Text("Learning history")
                } footer: {
                    Text("Most practice sentences in the German course come from [Tatoeba](https://tatoeba.org), shared under [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/).")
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
                "Erase all progress, mistakes and review dates on this device?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Everything", role: .destructive) {
                    deps.adaptiveStore.resetAllData()
                    statusMessage = "Learning history erased."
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
