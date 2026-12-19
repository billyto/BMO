import Foundation

/// A translation bookmarked for export to Anki. Always Danish-front /
/// English-back regardless of which direction it was translated in — the app
/// is a Danish-learning aid, and Anki checks duplicates on the first field,
/// so Danish has to be first.
struct AnkiCard: Codable, Identifiable, Equatable {
    /// Doubles as the Anki note GUID in the export file, so re-importing the
    /// same card updates the existing note instead of adding a duplicate.
    let id: UUID
    let danish: String
    let english: String
    /// Saved at mark time when the surface already has it; otherwise filled in
    /// at export time (cards marked from History never have one).
    var ipa: String?
    /// Every class the Danish word can be, from Wiktionary. Saved at mark time
    /// when the surface already has it, otherwise filled in (and saved) at
    /// export time, so each card hits Wiktionary at most once. Only non-empty
    /// answers are stored: nil means "not looked up yet". Optional, so cards
    /// saved before this field existed still decode.
    var danishWordClasses: [WordClass]?
    /// Noun gender and inflected forms for Danki, from the bundled Wiktionary
    /// table (`DanishForms`). Worked out again at every Danki export, for the
    /// card's word classes at that time; nil when the table has nothing for
    /// the word. Optional, so older cards still decode.
    var danishInflection: DanishInflection?
    /// A Danish example sentence with its English translation, for Danki,
    /// from the bundled Tatoeba table (`DanishExamples`). Picked once at
    /// Danki export time and then kept: never replaced. Optional, so older
    /// cards still decode.
    var danishExample: CardExample?
    /// The language the user translated from. Context only — doesn't affect
    /// the card layout.
    let sourceLang: Language
    let createdAt: Date
    /// Last time IPA, word classes, inflection or an example were filled in after the card was made.
    /// Nil when it hasn't changed since `createdAt`. Optional, so cards saved
    /// before this field existed still decode. Danki uses it (via
    /// `lastModified`) to tell an updated card from one it already has.
    var updatedAt: Date?
    /// Nil while pending; set once the card has been written to an export file.
    var exportedAt: Date?

    var isExported: Bool { exportedAt != nil }

    var lastModified: Date { updatedAt ?? createdAt }

    /// Duplicate-detection key — see `key(for:)`.
    var key: String { Self.key(for: danish) }

    init(
        id: UUID = UUID(),
        danish: String,
        english: String,
        ipa: String? = nil,
        danishWordClasses: [WordClass]? = nil,
        danishInflection: DanishInflection? = nil,
        danishExample: CardExample? = nil,
        sourceLang: Language,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        exportedAt: Date? = nil
    ) {
        self.id = id
        self.danish = danish
        self.english = english
        self.ipa = ipa
        self.danishWordClasses = danishWordClasses?.isEmpty == true ? nil : danishWordClasses
        self.danishInflection = danishInflection?.isEmpty == true ? nil : danishInflection
        self.danishExample = danishExample
        self.sourceLang = sourceLang
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.exportedAt = exportedAt
    }

    /// Builds a card from a translation in either direction. Nil when neither
    /// side is Danish (e.g. a Services translation from a non-DA/EN source)
    /// or when either side is blank.
    init?(
        source: String,
        translated: String,
        from: Language,
        to: Language,
        ipa: String? = nil,
        danishWordClasses: [WordClass]? = nil,
        createdAt: Date = Date()
    ) {
        guard let danish = danishText(source: source, translated: translated, from: from, to: to) else {
            return nil
        }
        let english = from == .danish ? translated : source
        let trimmedDanish = danish.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEnglish = english.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDanish.isEmpty, !trimmedEnglish.isEmpty else { return nil }

        self.init(
            danish: trimmedDanish,
            english: trimmedEnglish,
            ipa: ipa,
            danishWordClasses: danishWordClasses,
            sourceLang: from,
            createdAt: createdAt
        )
    }

    /// One card per Danish phrase: "Hej " marked from the popover and "hej"
    /// marked from History count as the same card.
    static func key(for danish: String) -> String {
        danish.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// The user's bookmarked cards, newest first. A plain value type so the
/// mark/export rules are unit-testable without the AppSettings singleton
/// (which reads and writes UserDefaults.standard).
struct AnkiCardList: Equatable {
    enum MarkState: Equatable {
        case unmarked
        case pending
        case exported
    }

    private(set) var cards: [AnkiCard]

    init(cards: [AnkiCard] = []) {
        self.cards = cards
    }

    var isEmpty: Bool { cards.isEmpty }
    var pending: [AnkiCard] { cards.filter { !$0.isExported } }
    var exported: [AnkiCard] { cards.filter(\.isExported) }

    func card(forDanish danish: String) -> AnkiCard? {
        let key = AnkiCard.key(for: danish)
        return cards.first { $0.key == key }
    }

    func markState(forDanish danish: String) -> MarkState {
        guard let card = self.card(forDanish: danish) else { return .unmarked }
        return card.isExported ? .exported : .pending
    }

    /// Adds `card` if its Danish phrase isn't in the list yet; removes the
    /// match if it's still pending. An exported match is left alone —
    /// un-marking and re-marking it would mint a new GUID, and the next export
    /// would create a duplicate note in Anki. Exported cards can still be
    /// removed from the list view via `delete(id:)`.
    mutating func toggle(_ card: AnkiCard) {
        guard let existing = self.card(forDanish: card.danish) else {
            cards.insert(card, at: 0)
            return
        }
        guard !existing.isExported else { return }
        cards.removeAll { $0.id == existing.id }
    }

    mutating func delete(id: UUID) {
        cards.removeAll { $0.id == id }
    }

    mutating func markExported(ids: Set<UUID>, at date: Date = Date()) {
        for index in cards.indices where ids.contains(cards[index].id) {
            cards[index].exportedAt = date
        }
    }

    /// Puts an exported card back in the pending set so the next export
    /// includes it again. Keeps the card's id — it's the note GUID, so Anki
    /// updates the existing note (or re-creates it if deleted) rather than
    /// adding a duplicate.
    mutating func markPending(id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].exportedAt = nil
    }

    mutating func clearExported() {
        cards.removeAll(where: \.isExported)
    }

    /// Used by export to save IPA looked up at export time back onto the card.
    /// Bumps the card's `updatedAt` to `date`, so Danki picks up the change.
    mutating func setIPA(_ ipa: String, forCardID id: UUID, at date: Date = Date()) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].ipa = ipa
        cards[index].updatedAt = date
    }

    /// Same, for Danish word classes looked up at export time. Empty is
    /// ignored so the card is retried next export rather than marked "none".
    mutating func setDanishWordClasses(_ classes: [WordClass], forCardID id: UUID, at date: Date = Date()) {
        guard !classes.isEmpty, let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].danishWordClasses = classes
        cards[index].updatedAt = date
    }

    /// Saves the gender and forms worked out at export time, replacing the
    /// earlier ones: the table is their only source, so a change means the
    /// card's word classes (or the table) changed, e.g. forms worked out from
    /// the English fallback class before Wiktionary gave the Danish one.
    /// Bumps `updatedAt` only on a change, so an export that finds the same
    /// forms doesn't make Danki re-apply the card.
    mutating func setDanishInflection(_ inflection: DanishInflection?, forCardID id: UUID, at date: Date = Date()) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        let new = inflection?.isEmpty == true ? nil : inflection
        guard new != cards[index].danishInflection else { return }
        cards[index].danishInflection = new
        cards[index].updatedAt = date
    }

    /// Saves an example picked at export time, only on a card that has none:
    /// an example already on the card is never replaced (so a future edit in
    /// Sig would stick). Bumps `updatedAt`, so Danki picks it up.
    mutating func setDanishExample(_ example: CardExample, forCardID id: UUID, at date: Date = Date()) {
        guard let index = cards.firstIndex(where: { $0.id == id }), cards[index].danishExample == nil else { return }
        cards[index].danishExample = example
        cards[index].updatedAt = date
    }
}
