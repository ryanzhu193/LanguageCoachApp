import Foundation

/// Discovers and loads JSON language packs (`*.pack.json`) and seed decks (`*.deck.json`).
public struct LanguagePackBundle: Identifiable, Sendable {
    public var id: String { pack.id }
    public let pack: LanguagePack
    public let cards: [DeckCard]

    public init(pack: LanguagePack, cards: [DeckCard]) {
        self.pack = pack
        self.cards = cards
    }
}

public enum LanguagePackLoader {
    /// Loads every `*.pack.json` found in the app bundle (checking both `LanguagePacks` subdirectory and bundle root).
    public static func loadBundledPacks(from bundle: Bundle = .main) -> [LanguagePackBundle] {
        let packURLs = discoverJSONFiles(suffix: ".pack.json", in: bundle)
        let deckURLs = discoverJSONFiles(suffix: ".deck.json", in: bundle)

        let decoder = JSONDecoder()
        var decksByPackId: [String: [DeckCard]] = [:]

        for url in deckURLs {
            guard let data = try? Data(contentsOf: url),
                  let deck = try? decoder.decode(SeedDeck.self, from: data) else {
                continue
            }
            decksByPackId[deck.packId] = deck.cards
        }

        var bundles: [LanguagePackBundle] = []
        var seenIds: Set<String> = []

        for url in packURLs {
            guard let data = try? Data(contentsOf: url),
                  let pack = try? decoder.decode(LanguagePack.self, from: data),
                  !seenIds.contains(pack.id) else {
                continue
            }
            seenIds.insert(pack.id)
            let cards = decksByPackId[pack.id] ?? []
            bundles.append(LanguagePackBundle(pack: pack, cards: cards))
        }

        return bundles.sorted { $0.pack.displayName < $1.pack.displayName }
    }

    private static func discoverJSONFiles(suffix: String, in bundle: Bundle) -> [URL] {
        var found: [URL] = []

        if let subURLs = bundle.urls(forResourcesWithExtension: "json", subdirectory: "LanguagePacks") {
            found.append(contentsOf: subURLs.filter { $0.lastPathComponent.hasSuffix(suffix) })
        }

        if let rootURLs = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) {
            found.append(contentsOf: rootURLs.filter { $0.lastPathComponent.hasSuffix(suffix) })
        }

        // Deduplicate by filename while preserving order.
        var uniqueByName: [String: URL] = [:]
        for url in found where uniqueByName[url.lastPathComponent] == nil {
            uniqueByName[url.lastPathComponent] = url
        }
        return Array(uniqueByName.values).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
