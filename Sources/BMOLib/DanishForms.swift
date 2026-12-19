import Foundation

/// A Danish noun's gender, written as its indefinite article like Danki's
/// card format does (`"gender": "en"`).
enum NounGender: String, Codable, Sendable, CaseIterable {
    case en
    case et
}

/// The gender and inflected forms of a card's Danish word, for Danki.
/// `forms` uses the keys in Danki's `docs/card-format.md`: nouns `definite`,
/// `plural`, `definitePlural`; verbs `present`, `past`, `perfect`; adjectives
/// `neuter`, `plural`.
struct DanishInflection: Codable, Equatable, Sendable {
    var gender: NounGender?
    var forms: [String: String]

    init(gender: NounGender? = nil, forms: [String: String] = [:]) {
        self.gender = gender
        self.forms = forms
    }

    var isEmpty: Bool { gender == nil && forms.isEmpty }

    /// `self` plus whatever `other` has that `self` doesn't: a gender or form
    /// already here is never replaced. Used to combine the classes of one
    /// lookup.
    func adding(_ other: DanishInflection) -> DanishInflection {
        DanishInflection(
            gender: gender ?? other.gender,
            forms: forms.merging(other.forms) { existing, _ in existing }
        )
    }
}

/// Offline table of Danish genders and forms, built from Wiktionary by
/// `scripts/build-danish-forms.py` into `Resources/danish-forms.json`.
/// No network: the whole table ships with the app.
struct DanishForms: Sendable {
    /// word → word class → key → form.
    private let words: [String: [String: [String: String]]]

    init(words: [String: [String: [String: String]]]) {
        self.words = words
    }

    init(data: Data) throws {
        struct Table: Decodable { let words: [String: [String: [String: String]]] }
        words = try JSONDecoder().decode(Table.self, from: data).words
    }

    /// The bundled table, read on first use (about 2 MB, so not at launch).
    /// Empty if the resource is missing or unreadable: cards then just get
    /// no forms.
    static let bundled: DanishForms = {
        guard let url = resourceURL,
              let data = try? Data(contentsOf: url),
              let table = try? DanishForms(data: data) else {
            return DanishForms(words: [:])
        }
        return table
    }()

    static var resourceURL: URL? {
        Bundle.module.url(forResource: "danish-forms", withExtension: "json")
    }

    /// Classes the table (and Danki's format) has forms for.
    static let inflectedClasses: [WordClass] = [.noun, .verb, .adjective]

    /// Gender and forms for `danish`, limited to `classes` (the card's own
    /// word classes): a word that can be a noun or a verb gets only the forms
    /// for the classes the card has. When two classes share a key ("plural"
    /// for nouns and adjectives), the first class in `classes` wins.
    ///
    /// Single words only, plus "at løbe" (verb) and "en hund" / "et hus"
    /// (noun), as for word classes. A typed article gives the gender, and
    /// wins over the table.
    func inflection(for danish: String, classes: [WordClass]) -> DanishInflection? {
        guard let query = DanishWordClassService.query(for: danish) else { return nil }
        let entry = words[query.word] ?? words[query.word.lowercased()] ?? [:]
        let typedGender = Self.typedGender(danish)

        var result = DanishInflection(gender: typedGender)
        for wordClass in classes where Self.inflectedClasses.contains(wordClass) {
            // "at løbe" is a verb and "en hund" a noun, whatever else the word can be.
            if let implied = query.implied, implied != wordClass { continue }
            guard var forms = entry[wordClass.rawValue] else { continue }
            let gender = forms.removeValue(forKey: "gender").flatMap(NounGender.init(rawValue:))
            result = result.adding(DanishInflection(gender: wordClass == .noun ? gender : nil, forms: forms))
        }
        return result.isEmpty ? nil : result
    }

    /// "en hund" → en, "et hus" → et; nil without a leading article. Splits
    /// the text the same way as `DanishWordClassService.query(for:)`, so
    /// quoted text like «en hus» still counts as typed.
    static func typedGender(_ danish: String) -> NounGender? {
        let words = DanishWordClassService.words(in: danish)
        guard words.count == 2 else { return nil }
        return NounGender(rawValue: words[0].lowercased())
    }
}
