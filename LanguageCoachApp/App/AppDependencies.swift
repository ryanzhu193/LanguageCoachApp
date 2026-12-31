import Foundation
import Observation

/// Lightweight dependency container wiring protocols, services, and persisted settings.
@MainActor
@Observable
public final class AppDependencies {
    public let packs: [LanguagePackBundle]
    public var selectedPackId: String {
        didSet {
            UserDefaults.standard.set(selectedPackId, forKey: "selected_language_pack_id")
        }
    }

    public var coachThreshold: Double {
        didSet {
            UserDefaults.standard.set(coachThreshold, forKey: "coach_threshold")
        }
    }

    public var geminiModelName: String {
        didSet {
            UserDefaults.standard.set(geminiModelName, forKey: "gemini_model_name")
        }
    }

    public let keychain: KeychainStore
    public let quotaTracker: QuotaTracker
    public let adaptiveStore: AdaptiveStore
    public let recorder: AudioRecorderService
    public let appleSpeechEngine: AppleSpeechEngine
    public let azureSpeechEngine: AzureSpeechEngine
    public let geminiCoachProvider: GeminiCoachProvider
    public let ladder: PronunciationLadderService
    public let prosodyCoach: ProsodyCoach

    /// Bumped whenever the user saves/clears keys so SwiftUI views refresh status indicators.
    public var credentialsVersion: Int = 0

    public init(
        bundle: Bundle = .main,
        keychain: KeychainStore = .shared,
        quotaTracker: QuotaTracker = QuotaTracker(),
        adaptiveStore: AdaptiveStore? = nil
    ) {
        let loadedPacks = LanguagePackLoader.loadBundledPacks(from: bundle)
        self.packs = loadedPacks

        let savedPackId = UserDefaults.standard.string(forKey: "selected_language_pack_id")
        if let savedPackId, loadedPacks.contains(where: { $0.pack.id == savedPackId }) {
            self.selectedPackId = savedPackId
        } else {
            self.selectedPackId = loadedPacks.first?.pack.id ?? "de-DE"
        }

        let storedThreshold = UserDefaults.standard.double(forKey: "coach_threshold")
        self.coachThreshold = storedThreshold > 0 ? storedThreshold : 75.0

        self.geminiModelName = UserDefaults.standard.string(forKey: "gemini_model_name") ?? "gemini-2.5-flash"

        self.keychain = keychain
        self.quotaTracker = quotaTracker
        self.adaptiveStore = adaptiveStore ?? AdaptiveStore()
        self.recorder = AudioRecorderService()

        let tier1 = AppleSpeechEngine()
        let tier2 = AzureSpeechEngine(keychain: keychain, quotaTracker: quotaTracker)
        let coach = GeminiCoachProvider(keychain: keychain)

        self.prosodyCoach = ProsodyCoach()
        self.appleSpeechEngine = tier1
        self.azureSpeechEngine = tier2
        self.geminiCoachProvider = coach
        self.ladder = PronunciationLadderService(
            tier1Engine: tier1,
            tier2Engine: tier2,
            coachProvider: coach
        )
    }

    public var activeBundle: LanguagePackBundle? {
        packs.first { $0.pack.id == selectedPackId } ?? packs.first
    }

    public var isAzureConfigured: Bool {
        _ = credentialsVersion
        return azureSpeechEngine.isAvailable
    }

    public var isGeminiConfigured: Bool {
        _ = credentialsVersion
        return geminiCoachProvider.isConfigured
    }

    public func notifyCredentialsChanged() {
        credentialsVersion &+= 1
    }
}
