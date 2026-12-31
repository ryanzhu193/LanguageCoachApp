# LanguageCoachApp

A native SwiftUI iOS/iPadOS language-learning app designed to stay strictly **$0-tier safe** and compile on GitHub Actions `macos-latest` runners for free sideloading via **Xcode**, **AltStore**, or **SideStore**.

## Key Features

1. **Extensible JSON Language Packs**
   - Zero hardcoded per-language screens.
   - Starter packs and seed decks included for **German (`de-DE`)** and **Mandarin (`zh-CN`)**.
   - Schema and example configs for adding future languages (`fr-FR`, `ja-JP`) live in [`Docs/LanguagePackSchema/`](Docs/LanguagePackSchema/).

2. **3-Tier Pronunciation Ladder (Quota-Protected)**
   - **Tier 1 (Default / Unlimited):** On-device Apple Speech (`SFSpeechRecognizer`) check — burns zero cloud quotas.
   - **Tier 2 (On-Demand Diagnostic):** Microsoft Azure AI Speech Short Audio REST assessment (16kHz, 16-bit mono PCM WAV, max 30s) when you tap **Score Pronunciation**. Tracks monthly usage in minutes against a **5-hour/month (300 min)** free-tier display cap and falls back safely to Tier 1 if unconfigured or quota-limited.
   - **Tier 3 (Targeted Fix-It Coach):** Gemini API free-tier text coach (`gemini-2.5-flash` default) called **only** when a word or phoneme scores below your configurable threshold (default `< 75`). Returns concise structured feedback: observed issue, physical adjustment, and one minimal pair.

3. **Tone, Stress & Melody Check (On-Device, Free)**
   - Every speaking check also measures your pitch and timing on the phone itself: no key, no quota, no upload.
   - **Mandarin:** names the tone it heard for each syllable (up to 4) and draws your pitch over the target.
   - **German:** word stress, pace, and whether a sentence rises or falls at the end, compared with Apple's German voice.
   - Results say *Good / Close / Try again / Not sure* instead of a score, because this is an estimate. German stress is the least certain part.
   - **Hear It** plays the phrase. For a better model voice, download an *Enhanced* one in iOS Settings (search for "Spoken Content" → Voices).

4. **Adaptive Learning, Spelling & Handwriting**
   - Local JSON persistence (`AdaptiveStore`) tracking `phoneme_stats`, `writing_errors` (with tags like `capitalization`, `umlauts`, `pinyin_spelling`, `tone_mark`, `character_recall`), SM-2 SRS review scheduling, and `session_logs`.
   - Inline character-level diff view for typing/dictation drills.
   - iPad **PencilKit** handwriting canvas enabled automatically whenever a pack sets `"usesPencilCanvas": true` (such as Mandarin Hanzi).

5. **Backup & Transfer Between Devices**
   - **Settings → Save or Send Backup** makes one file with your learning progress. Save it to iCloud Drive or AirDrop it.
   - **Settings → Restore from Backup** on the other device merges it with the progress already there. Restoring the same file twice is harmless.
   - Progress does not sync by itself: make a fresh backup when you switch devices. API keys are never in the file.

6. **Security First**
   - Zero hardcoded API keys or secrets in this repository.
   - Keys are entered on-device inside the **Settings** tab and stored in the **iOS Keychain**.

## Quick Start for Non-Coders

### 1. Build an Installable `.ipa` on GitHub (No Mac Needed)
1. Fork or open this repository on GitHub.
2. Go to the **Actions** tab → click **Build iOS/iPadOS App (macOS)**.
3. Click **Run workflow** → **Run workflow** (it also runs automatically on pushes/PRs to `main`).
4. When the run finishes with a green checkmark, scroll to **Artifacts** and download **`LanguageCoachApp-unsigned-ipa`**.
5. Unzip it to get `LanguageCoachApp-unsigned.ipa` and install/re-sign it on your iPhone or iPad using **AltStore**, **SideStore**, or **Xcode** (with your free Apple ID).

> **Note:** An unsigned/ad-hoc `.ipa` must be re-signed by AltStore, SideStore, or Xcode before iOS will install it. Free Apple ID sideloads refresh every 7 days.

### 2. Add Your Free API Keys Inside the App (Optional)
You can start practicing immediately with **Tier 1 (Apple Speech)** — no keys required.

To unlock Tier 2 and Tier 3:
1. Open the app and tap the **Settings** tab.
2. *(Optional — Tier 2)* Paste your **Azure AI Speech** Subscription Key and Region (e.g., `eastus` or `westeurope`). The app tracks your minutes against the 5-hour/month free-tier cap.
3. *(Optional — Tier 3)* Paste your **Gemini API Key** (free tier from Google AI Studio).
4. Tap **Save Keys to Keychain**. Keys stay on your device only.

### 3. See the App Without Installing It (Optional)
Put `[screenshots]` in a commit message on a `claude/` or `feat/` branch. GitHub runs the app in a simulated iPhone and iPad, photographs each screen, and saves the pictures in `Docs/Screenshots` on that branch.

Pictures with `sample` in the name show **invented scores and coaching**, because a simulator has no learner speaking and no API keys. That sample mode only exists in Debug builds, so it is never in the app you install.

## Project Structure

```text
LanguageCoachApp/
├── App/              # SwiftUI @main entry point, tabs, dependency container
├── Models/           # LanguagePack, DeckCard, Pronunciation, Coach, Adaptive models
├── Protocols/        # PronunciationEngine & CoachProvider contracts (cross-platform friendly)
├── Services/         # Apple Speech, Azure REST, Gemini coach, Keychain, Quota, WAV, SRS, Diff, AdaptiveStore
├── Views/            # Practice, Writing (Diff + PencilKit), Progress, Settings, Components
└── Resources/        # Assets.xcassets and bundled LanguagePacks/*.json
LanguageCoachAppUITests/ # Walks through the app to take screenshots
LanguageCoachAppTests/ # Unit tests for packs, diffing, SRS, WAV, quota, and ladder fallbacks
Docs/LanguagePackSchema/ # JSON schema and future pack examples (fr-FR, ja-JP)
```

## Architecture Contracts

- `PronunciationEngine` — unified async contract implemented by `AppleSpeechEngine` (Tier 1) and `AzureSpeechEngine` (Tier 2).
- `CoachProvider` — unified async contract implemented by `GeminiCoachProvider` (Tier 3).

These protocol boundaries keep the core scoring/coaching logic portable to future web or Android clients.