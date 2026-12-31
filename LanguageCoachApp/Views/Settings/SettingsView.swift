import SwiftUI

struct SettingsView: View {
    @Environment(AppDependencies.self) private var deps

    @State private var azureKey = ""
    @State private var azureRegion = ""
    @State private var geminiKey = ""
    @State private var statusMessage: String?
    @State private var showResetConfirm = false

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

                Section("Adaptive Data") {
                    Button("Reset Local Learning History", role: .destructive) {
                        showResetConfirm = true
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear(perform: loadKeys)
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
