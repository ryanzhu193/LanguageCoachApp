# Adding a New Language Pack

`LanguageCoachApp` is completely JSON-driven — you do not need to write any new SwiftUI screens to add a language.

1. Copy one of the examples in this folder (`fr-FR.pack.example.json` or `ja-JP.pack.example.json`) into `LanguageCoachApp/Resources/LanguagePacks/<locale>.pack.json`.
2. Add a matching seed deck file at `LanguageCoachApp/Resources/LanguagePacks/<locale>.deck.json` using this shape:

```json
{
  "packId": "fr-FR",
  "cards": [
    {
      "id": "fr-001",
      "prompt": "bonjour",
      "romanization": null,
      "translation": "hello",
      "focusPhonemes": ["ɔ̃", "ʒ", "ʁ"],
      "writingTags": ["accents"],
      "hint": "Keep the 'n' nasalized without closing your tongue tip."
    }
  ]
}
```

3. Add both JSON files to the `LanguageCoachApp` target's **Copy Bundle Resources** phase in Xcode (so they are bundled in the app).
4. Validate the pack config against `language-pack.schema.json`.
5. Run the app — `LanguagePackLoader` discovers every `*.pack.json` and matching `*.deck.json` automatically.

## Required Fields

| Field | Type | Notes |
| --- | --- | --- |
| `id` | string | BCP-47 locale (e.g., `de-DE`, `zh-CN`, `fr-FR`, `ja-JP`) |
| `displayName` | string | Label shown in the app language picker |
| `azureLocale` | string? | Optional Azure AI Speech locale; `null`/omitted falls back to Tier 1 only |
| `supportsProsody` | bool | Requests Azure prosody assessment when supported |
| `prosodyMode` | string? | Optional on-device melody check: `tones` (Mandarin) or `stress` (German-style). Omit to turn it off |
| `scriptType` | string | Writing system label (e.g., `latin`, `hanzi`, `kana_kanji`) |
| `usesPencilCanvas` | bool | Enables the iPad PencilKit handwriting canvas |
| `coachSystemPrompt` | string | System prompt for the Tier 3 Gemini coach |
| `targetPhonemes` | string[] | Phoneme/tone tags tracked in `AdaptiveStore` |

## Optional Card Fields for `"prosodyMode": "stress"`

| Field | Example | Notes |
| --- | --- | --- |
| `syllables` | `"Ent-'schul-di-gung"` | `-` splits syllables, `'` goes before the stressed one. Mark two if both are correct |
| `melody` | `"rising"` | `rising` or `falling`. Only set it when one sentence melody is clearly right |

With `"prosodyMode": "tones"` nothing extra is needed: write `romanization` with tone marks and a space between syllables. Phrases longer than 4 syllables are not tone-checked.
