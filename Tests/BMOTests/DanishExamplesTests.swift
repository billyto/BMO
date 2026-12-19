import XCTest
@testable import BMOLib

final class DanishExamplesTests: XCTestCase {

    private let table = DanishExamples(pairs: [
        ("Tør næsen nu.", "Wipe your nose now."),
        ("Jeg har tørre hænder.", "I have dry hands."),
        ("Tom har en hund.", "Tom has a dog."),
        ("Jeg kan lide hunden.", "I like the dog."),
        ("Hunde gør.", "Dogs bark."),
        ("Vi går en tur i parken hver dag.", "We go for a walk in the park every day."),
        ("Det er en god idé.", "That's a good idea."),
        ("Vi ses i morgen.", "See you tomorrow."),
        ("Han har løbet hele vejen.", "He has run the whole way."),
        ("Hvor højt er bjerget?", "How high is the mountain?"),
        ("Vi så Fuji-bjerget i går.", "We saw Mount Fuji yesterday."),
    ])

    func testUsesAFormAndKeepsTheCardsSense() {
        // "tør" is also the verb "wipe"; the card's English picks "dry".
        XCTAssertEqual(
            table.example(danish: "tør", english: "dry", forms: ["tørt", "tørre"]),
            CardExample(danish: "Jeg har tørre hænder.", translation: "I have dry hands.")
        )
    }

    func testPrefersNoNamesThenShortSentences() {
        // "Hunde gør." is only 2 words; "Tom har en hund." has a name.
        XCTAssertEqual(
            table.example(danish: "hund", english: "dog", forms: ["hunden", "hunde", "hundene"])?.danish,
            "Jeg kan lide hunden."
        )
    }

    func testNoSenseMatchGivesNothing() {
        XCTAssertNil(table.example(danish: "tør", english: "dare"))
    }

    func testShortEnglishWordsMatchExactly() {
        // "go" must not match "good".
        XCTAssertEqual(table.example(danish: "gå", english: "go", forms: ["går"])?.danish, "Vi går en tur i parken hver dag.")
        XCTAssertNil(table.example(danish: "god", english: "go"))
    }

    func testMultiWordFormsMatchByTheirLastWord() {
        XCTAssertEqual(table.example(danish: "at løbe", english: "to run", forms: ["har løbet"])?.danish, "Han har løbet hele vejen.")
    }

    func testHyphenatedWordMatchesWhole() {
        // Not "bjerget" alone, which never mentions Fuji.
        XCTAssertEqual(table.example(danish: "Fuji-bjerget", english: "Mount Fuji")?.danish, "Vi så Fuji-bjerget i går.")
    }

    func testPhraseMatchesInOrder() {
        XCTAssertEqual(table.example(danish: "i morgen", english: "tomorrow")?.danish, "Vi ses i morgen.")
        XCTAssertNil(table.example(danish: "morgen i", english: "tomorrow"))
    }

    func testLongPhrasesAndStopWordEnglishGiveNothing() {
        XCTAssertNil(table.example(danish: "vi ses i morgen", english: "see you tomorrow"))
        XCTAssertNil(table.example(danish: "hund", english: "the"))
    }

    func testBundledTableFindsCommonWords() {
        let table = DanishExamples.bundled
        let dog = table.example(danish: "hund", english: "dog", forms: ["hunden", "hunde", "hundene"])
        XCTAssertNotNil(dog)
        XCTAssertTrue(dog?.translation?.lowercased().contains("dog") == true)
        let dry = table.example(danish: "tør", english: "dry", forms: ["tørt", "tørre"])
        XCTAssertTrue(dry?.translation?.lowercased().contains("dry") == true, "\(String(describing: dry))")
    }

    func testExamplesOnlyForCardsWithout() {
        let dog = AnkiCard(danish: "hund", english: "dog", sourceLang: .danish)
        let kept = AnkiCard(danish: "tør", english: "dry", danishExample: CardExample(danish: "Mine.", translation: nil), sourceLang: .danish)
        let found = AnkiExportModel.danishExamples(for: [dog, kept], table: table)
        XCTAssertEqual(found.map(\.0), [dog.id])
    }

    func testExamplesUseTheCardsForms() {
        var card = AnkiCard(danish: "tør", english: "dry", sourceLang: .danish)
        XCTAssertNil(AnkiExportModel.danishExamples(for: [card], table: table).first)
        card.danishInflection = DanishInflection(forms: ["neuter": "tørt", "plural": "tørre"])
        XCTAssertEqual(AnkiExportModel.danishExamples(for: [card], table: table).first?.1.danish, "Jeg har tørre hænder.")
    }
}
