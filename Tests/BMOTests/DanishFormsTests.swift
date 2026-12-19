import XCTest
@testable import BMOLib

final class DanishFormsTests: XCTestCase {

    private let table = DanishForms(words: [
        "hund": ["noun": ["gender": "en", "definite": "hunden", "plural": "hunde", "definitePlural": "hundene"]],
        "løbe": [
            "noun": ["gender": "en", "definite": "løben", "plural": "løber"],
            "verb": ["present": "løber", "past": "løb"],
        ],
        "tør": ["adjective": ["neuter": "tørt", "plural": "tørre"]],
        "hus": ["noun": ["gender": "et", "definite": "huset"]],
    ])

    // MARK: - Lookup rules

    func testNounGetsGenderAndForms() {
        XCTAssertEqual(
            table.inflection(for: "hund", classes: [.noun]),
            DanishInflection(gender: .en, forms: ["definite": "hunden", "plural": "hunde", "definitePlural": "hundene"])
        )
    }

    func testOnlyTheCardsOwnWordClasses() {
        // løbe can be a noun or a verb; a verb card gets only verb forms and no gender.
        XCTAssertEqual(
            table.inflection(for: "løbe", classes: [.verb]),
            DanishInflection(forms: ["present": "løber", "past": "løb"])
        )
    }

    func testFirstClassWinsASharedKey() {
        let both = table.inflection(for: "løbe", classes: [.noun, .verb])
        XCTAssertEqual(both?.gender, .en)
        XCTAssertEqual(both?.forms["plural"], "løber")
        XCTAssertEqual(both?.forms["past"], "løb")
    }

    func testClassWithoutFormsGivesNothing() {
        XCTAssertNil(table.inflection(for: "hund", classes: [.verb]))
        XCTAssertNil(table.inflection(for: "hund", classes: [.adverb]))
        XCTAssertNil(table.inflection(for: "hund", classes: []))
    }

    func testTypedArticleGivesGenderAndWins() {
        // The table says et; what the user typed wins.
        XCTAssertEqual(table.inflection(for: "en hus", classes: [.noun])?.gender, .en)
        XCTAssertEqual(table.inflection(for: "et hus", classes: [.noun])?.forms, ["definite": "huset"])
        // Even with nothing in the table.
        XCTAssertEqual(table.inflection(for: "en kat", classes: [.noun]), DanishInflection(gender: .en))
        // Quoted or copied text still counts as typed.
        XCTAssertEqual(table.inflection(for: "«en hus»", classes: [.noun])?.gender, .en)
    }

    func testInfinitiveMarkerKeepsOnlyVerbForms() {
        XCTAssertEqual(
            table.inflection(for: "at løbe", classes: [.noun, .verb]),
            DanishInflection(forms: ["present": "løber", "past": "løb"])
        )
    }

    func testPhrasesGetNothing() {
        XCTAssertNil(table.inflection(for: "hund og kat", classes: [.noun]))
        XCTAssertNil(table.inflection(for: "store hund", classes: [.noun]))
    }

    func testCapitalisedWordFallsBackToLowercase() {
        XCTAssertEqual(table.inflection(for: "Tør", classes: [.adjective])?.forms["neuter"], "tørt")
    }

    func testUnknownWordGivesNothing() {
        XCTAssertNil(table.inflection(for: "xyzzy", classes: [.noun]))
    }

    func testTypedGender() {
        XCTAssertEqual(DanishForms.typedGender("en hund"), .en)
        XCTAssertEqual(DanishForms.typedGender("Et hus"), .et)
        XCTAssertEqual(DanishForms.typedGender("«en hus»"), .en)
        XCTAssertNil(DanishForms.typedGender("hund"))
        XCTAssertNil(DanishForms.typedGender("at løbe"))
    }

    // MARK: - Merging

    func testAddingNeverReplaces() {
        let current = DanishInflection(gender: .et, forms: ["plural": "mine"])
        let merged = current.adding(DanishInflection(gender: .en, forms: ["plural": "theirs", "definite": "new"]))
        XCTAssertEqual(merged, DanishInflection(gender: .et, forms: ["plural": "mine", "definite": "new"]))
    }

    // MARK: - Bundled table

    func testBundledTableHasCommonWords() {
        let table = DanishForms.bundled
        XCTAssertEqual(table.inflection(for: "hund", classes: [.noun])?.gender, .en)
        XCTAssertEqual(table.inflection(for: "barn", classes: [.noun])?.forms["plural"], "børn")
        XCTAssertEqual(table.inflection(for: "gå", classes: [.verb])?.forms["past"], "gik")
        XCTAssertEqual(table.inflection(for: "stor", classes: [.adjective])?.forms["neuter"], "stort")
        // Gender markers and mis-parsed compounds aren't forms.
        XCTAssertNil(table.inflection(for: "akutbil", classes: [.noun])?.forms["definite"])
        XCTAssertEqual(table.inflection(for: "elcykel", classes: [.noun])?.forms["plural"], "elcykler")
    }

    func testBundledTableUsesOnlyContractKeys() throws {
        let url = try XCTUnwrap(DanishForms.resourceURL)
        struct Table: Decodable { let words: [String: [String: [String: String]]] }
        let words = try JSONDecoder().decode(Table.self, from: Data(contentsOf: url)).words
        let allowed: [String: Set<String>] = [
            "noun": ["gender", "definite", "plural", "definitePlural"],
            "verb": ["present", "past", "perfect"],
            "adjective": ["neuter", "plural"],
        ]
        for (word, classes) in words {
            for (wordClass, forms) in classes {
                let keys = try XCTUnwrap(allowed[wordClass], "\(word): unexpected class \(wordClass)")
                XCTAssertTrue(Set(forms.keys).isSubset(of: keys), "\(word) \(wordClass): \(forms.keys)")
                if let gender = forms["gender"] { XCTAssertNotNil(NounGender(rawValue: gender), word) }
                for (key, form) in forms where key != "gender" {
                    XCTAssertGreaterThanOrEqual(form.count, 3, "\(word) \(key): \(form)")
                }
                if let perfect = forms["perfect"] {
                    XCTAssertTrue(perfect.hasPrefix("har ") || perfect.hasPrefix("er "), "\(word): \(perfect)")
                }
            }
        }
    }

    // MARK: - Filling cards

    func testInflectionsOnlyForCardsWithAny() {
        let dog = AnkiCard(danish: "hund", english: "dog", danishWordClasses: [.noun], sourceLang: .danish)
        let phrase = AnkiCard(danish: "god morgen", english: "good morning", sourceLang: .danish)
        let found = AnkiExportModel.danishInflections(for: [dog, phrase], table: table)
        XCTAssertEqual(found.map(\.0), [dog.id, phrase.id])
        XCTAssertEqual(found[0].1?.gender, .en)
        XCTAssertNil(found[1].1)
    }

    func testFillFallsBackToTheEnglishClass() {
        // No Danish word classes saved (word types off): the English tagger says "run" is a verb.
        let run = AnkiCard(danish: "løbe", english: "run", sourceLang: .danish)
        let found = AnkiExportModel.danishInflections(for: [run], table: table)
        XCTAssertEqual(found.first?.1, DanishInflection(forms: ["present": "løber", "past": "løb"]))
    }

    func testFormsFollowTheCardsCurrentClasses() {
        // First export: English fallback says verb. Later Wiktionary says noun only.
        let run = AnkiCard(danish: "løbe", english: "run", sourceLang: .danish)
        var list = AnkiCardList(cards: [run])
        for (id, inflection) in AnkiExportModel.danishInflections(for: list.cards, table: table) {
            list.setDanishInflection(inflection, forCardID: id)
        }
        XCTAssertEqual(list.cards[0].danishInflection?.forms["past"], "løb")

        list.setDanishWordClasses([.noun], forCardID: run.id)
        for (id, inflection) in AnkiExportModel.danishInflections(for: list.cards, table: table) {
            list.setDanishInflection(inflection, forCardID: id)
        }
        XCTAssertEqual(list.cards[0].danishInflection, DanishInflection(gender: .en, forms: ["definite": "løben", "plural": "løber"]))
    }
}
