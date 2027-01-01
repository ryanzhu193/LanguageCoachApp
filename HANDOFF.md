# LanguageCoachApp — Project Handoff

## Goals
- Build a beginner-friendly, modular native SwiftUI **iOS/iPadOS** language-learning app (`LanguageCoachApp`).
- Drive all languages via JSON (`*.pack.json` + `*.deck.json`) with zero hardcoded per-language screens.
- Build and verify cleanly on **GitHub Actions `macos-latest` runners** so the app can be sideloaded for free without owning a Mac.

## Hard Constraints & Guardrails
- **CI runner:** Do **not** change `.github/workflows/build.yml` runner targets away from `macos-latest` on this public repository.
- **Strictly \$0-tier safe:** Do **not** add paid SDKs, subscriptions, or unnecessary third-party dependencies.
- **Zero secrets in git:** Never commit API keys, tokens, or Azure regions. Users paste keys on-device in **Settings**, stored in the **iOS Keychain**.
- **Branch workflow:** Do not commit directly to `main`; make changes on feature branches via Pull Requests.
- **Cross-platform contracts:** Preserve `PronunciationEngine` and `CoachProvider` protocol boundaries for future web/Android ports.

## 3-Tier Pronunciation Ladder
| Tier | Engine | Cost / Quota | When Used | Fallback Behavior |
| --- | --- | --- | --- | --- |
| **Tier 1** | On-device Apple Speech (`AppleSpeechEngine`) | Unlimited (\$0) | Default casual drills | Uses standard Apple Speech if on-device model is not downloaded |
| **Tier 2** | Azure AI Speech Short Audio REST (`AzureSpeechEngine`) | 5 hr/month (300 min) free-tier cap tracked in `QuotaTracker` | On demand when user taps **Detailed Score** (16kHz, 16-bit mono PCM WAV, <=30s) | Gracefully falls back to Tier 1 if unconfigured, locale unsupported, cap reached, or HTTP 401/403/429/network error |
| **Tier 3** | Gemini API text coach (`GeminiCoachProvider`, default `gemini-2.5-flash`) | Free tier | **Only** when a word or phoneme scores strictly below threshold (default `< 75`) | Skips call to save quota if all items pass; shows notice if unconfigured or rate-limited |

Structured Tier 3 output: `observedIssue`, `physicalAdjustment` (tongue/lip/airflow/tone contour), and `minimalPair`.

## German Course

- One file per unit: `Resources/LanguagePacks/de-DE.unit-NN.json`, decoded by `CourseModels.swift`. A new unit must also be added to `project.pbxproj`.
- `LessonEngine.swift` picks each exercise from the learner's results. Its rules are tested on simulated learners in `CourseTests.swift`, so run those after any change.
- A goal opens the next one once it has been both said and written from memory. Each goal needs about 20 sentences, a scene, a pattern and two typical mistakes with reasons.
- The owner can't judge the German. Check every sentence against Tatoeba and a dictionary before adding it, and never ask them to confirm it.
- Later: generated lessons should use the same unit format, so they can be saved for offline use.
- `Services/Live` talks to Gemini's live voice. `LiveConversationService.models` lists the models it tries, in order. These names change, so check Google's documentation.

## Open Items
- [ ] Choose preferred sideloading tool (**Xcode**, **AltStore**, or **SideStore**) and verify installation of `LanguageCoachApp-unsigned.ipa` on target iPhone/iPad.
- [ ] Verify initial GitHub Actions `macos-latest` CI run passes unit tests and uploads `LanguageCoachApp-unsigned-ipa`.
- [ ] Optionally add a custom `1024x1024` app icon in `LanguageCoachApp/Resources/Assets.xcassets/AppIcon.appiconset/`.
- [ ] Expand German (`de-DE`) and Mandarin (`zh-CN`) seed decks, or drop in `fr-FR` / `ja-JP` packs from `Docs/LanguagePackSchema/`.
- [ ] Optional future polish: PencilKit undo/redo toolbar, audio playback of recorded clip, SRS due-card queue filtering in drill views, and SwiftData migration if desired.

## Handy Prompts for Follow-Ups
- **Build failure:** `"Fix this GitHub Actions build error and explain the cause in one sentence."` + only the first red `error:` block.
- **Feature tweak:** One small request at a time (e.g., UI spacing, PencilKit undo, or prompt wording).
