import XCTest
@testable import BMOLib

final class AnkiCardListTests: XCTestCase {

    private func card(_ danish: String, _ english: String = "x") -> AnkiCard {
        AnkiCard(danish: danish, english: english, sourceLang: .danish)
    }

    // MARK: - Toggle

    func testToggleAddsNewestFirst() {
        var list = AnkiCardList()

        list.toggle(card("Hej"))
        list.toggle(card("Tak"))

        XCTAssertEqual(list.cards.map(\.danish), ["Tak", "Hej"])
    }

    func testToggleRemovesPendingMatch() {
        var list = AnkiCardList()
        list.toggle(card("Hej"))

        list.toggle(card("Hej"))

        XCTAssertTrue(list.isEmpty)
    }

    func testToggleMatchesAcrossCaseAndWhitespace() {
        var list = AnkiCardList()
        list.toggle(card("Hej verden"))

        // Same phrase bookmarked from another surface with different
        // casing/spacing.
        list.toggle(card(" hej Verden "))

        XCTAssertTrue(list.isEmpty)
    }

    func testToggleLeavesExportedMatchAlone() {
        let original = card("Hej")
        var list = AnkiCardList()
        list.toggle(original)
        list.markExported(ids: [original.id])

        list.toggle(card("Hej"))

        XCTAssertEqual(list.cards.count, 1)
        XCTAssertEqual(list.cards.first?.id, original.id)
        XCTAssertTrue(list.cards.first?.isExported == true)
    }

    // MARK: - Mark state

    func testMarkState() {
        let exported = card("Tak")
        var list = AnkiCardList()
        list.toggle(card("Hej"))
        list.toggle(exported)
        list.markExported(ids: [exported.id])

        XCTAssertEqual(list.markState(forDanish: "hej"), .pending)
        XCTAssertEqual(list.markState(forDanish: "Tak"), .exported)
        XCTAssertEqual(list.markState(forDanish: "Farvel"), .unmarked)
    }

    // MARK: - Export bookkeeping

    func testMarkExportedOnlyTouchesGivenIDs() {
        let first = card("Hej")
        let second = card("Tak")
        var list = AnkiCardList(cards: [first, second])
        let date = Date(timeIntervalSince1970: 1_700_000_000)

        list.markExported(ids: [first.id], at: date)

        XCTAssertEqual(list.exported.map(\.id), [first.id])
        XCTAssertEqual(list.pending.map(\.id), [second.id])
        XCTAssertEqual(list.exported.first?.exportedAt, date)
    }

    func testMarkExportedIgnoresUnknownIDs() {
        var list = AnkiCardList(cards: [card("Hej")])

        list.markExported(ids: [UUID()])

        XCTAssertEqual(list.pending.count, 1)
    }

    func testClearExportedKeepsPending() {
        let exported = card("Hej")
        let pending = card("Tak")
        var list = AnkiCardList(cards: [exported, pending])
        list.markExported(ids: [exported.id])

        list.clearExported()

        XCTAssertEqual(list.cards.map(\.id), [pending.id])
    }

    func testMarkPendingKeepsIDForReExport() {
        let target = card("Hej")
        var list = AnkiCardList(cards: [target, card("Tak")])
        list.markExported(ids: [target.id])

        list.markPending(id: target.id)

        XCTAssertEqual(list.markState(forDanish: "Hej"), .pending)
        XCTAssertEqual(list.pending.map(\.id), list.cards.map(\.id))
        XCTAssertEqual(list.cards.first?.id, target.id)
    }

    func testDelete() {
        let doomed = card("Hej")
        let kept = card("Tak")
        var list = AnkiCardList(cards: [doomed, kept])

        list.delete(id: doomed.id)

        XCTAssertEqual(list.cards.map(\.id), [kept.id])
    }

    func testSetIPA() {
        let target = card("Hej")
        var list = AnkiCardList(cards: [target, card("Tak")])

        list.setIPA("hˈɑj", forCardID: target.id)

        XCTAssertEqual(list.cards.first?.ipa, "hˈɑj")
        XCTAssertNil(list.cards.last?.ipa)
    }

    func testFillInsBumpUpdatedAt() {
        let card = AnkiCard(danish: "tør", english: "dry", sourceLang: .danish)
        var list = AnkiCardList(cards: [card])
        XCTAssertNil(list.cards.first?.updatedAt)
        XCTAssertEqual(list.cards.first?.lastModified, card.createdAt)

        let ipaTime = Date(timeIntervalSince1970: 1_800_000_000)
        list.setIPA("tœɐ̯ˀ", forCardID: card.id, at: ipaTime)
        XCTAssertEqual(list.cards.first?.updatedAt, ipaTime)

        let classTime = ipaTime.addingTimeInterval(60)
        list.setDanishWordClasses([.adjective], forCardID: card.id, at: classTime)
        XCTAssertEqual(list.cards.first?.lastModified, classTime)

        // An empty answer isn't saved, so it isn't a change either.
        list.setDanishWordClasses([], forCardID: card.id, at: classTime.addingTimeInterval(60))
        XCTAssertEqual(list.cards.first?.updatedAt, classTime)
    }

    func testSetDanishWordClassesSavesAnswer() {
        let card = AnkiCard(danish: "tør", english: "dry", sourceLang: .danish)
        var list = AnkiCardList(cards: [card])

        list.setDanishWordClasses([.adjective, .verb], forCardID: card.id)

        XCTAssertEqual(list.cards.first?.danishWordClasses, [.adjective, .verb])
    }

    func testSetDanishWordClassesIgnoresEmptySoItsRetried() {
        let card = AnkiCard(danish: "tør", english: "dry", sourceLang: .danish)
        var list = AnkiCardList(cards: [card])

        list.setDanishWordClasses([], forCardID: card.id)

        XCTAssertNil(list.cards.first?.danishWordClasses)
    }

    func testSetDanishInflectionSavesAndBumpsUpdatedAt() {
        let card = AnkiCard(danish: "hund", english: "dog", sourceLang: .danish)
        var list = AnkiCardList(cards: [card])
        let time = Date(timeIntervalSince1970: 1_795_000_000)

        list.setDanishInflection(DanishInflection(gender: .en, forms: ["plural": "hunde"]), forCardID: card.id, at: time)

        XCTAssertEqual(list.cards.first?.danishInflection, DanishInflection(gender: .en, forms: ["plural": "hunde"]))
        XCTAssertEqual(list.cards.first?.updatedAt, time)
    }

    func testSetDanishInflectionBumpsOnlyOnChange() {
        let first = Date(timeIntervalSince1970: 1_795_000_000)
        let saved = DanishInflection(gender: .en, forms: ["plural": "hunde"])
        let card = AnkiCard(danish: "hund", english: "dog", danishInflection: saved, sourceLang: .danish, updatedAt: first)
        var list = AnkiCardList(cards: [card])

        // Same answer: no change, so Danki isn't told the card changed.
        list.setDanishInflection(saved, forCardID: card.id, at: first.addingTimeInterval(60))
        XCTAssertEqual(list.cards.first?.updatedAt, first)

        // A different answer replaces the old one.
        let later = first.addingTimeInterval(120)
        list.setDanishInflection(DanishInflection(forms: ["past": "løb"]), forCardID: card.id, at: later)
        XCTAssertEqual(list.cards.first?.danishInflection, DanishInflection(forms: ["past": "løb"]))
        XCTAssertEqual(list.cards.first?.updatedAt, later)

        // Nothing found any more clears it; an empty answer counts as nothing.
        let latest = first.addingTimeInterval(180)
        list.setDanishInflection(DanishInflection(), forCardID: card.id, at: latest)
        XCTAssertNil(list.cards.first?.danishInflection)
        XCTAssertEqual(list.cards.first?.updatedAt, latest)
        list.setDanishInflection(nil, forCardID: card.id, at: latest.addingTimeInterval(60))
        XCTAssertEqual(list.cards.first?.updatedAt, latest)
    }

    func testSetDanishExampleNeverReplaces() {
        let first = Date(timeIntervalSince1970: 1_795_000_000)
        let card = AnkiCard(danish: "hund", english: "dog", sourceLang: .danish)
        var list = AnkiCardList(cards: [card])
        let picked = CardExample(danish: "Jeg kan lide hunden.", translation: "I like the dog.")

        list.setDanishExample(picked, forCardID: card.id, at: first)
        XCTAssertEqual(list.cards.first?.danishExample, picked)
        XCTAssertEqual(list.cards.first?.updatedAt, first)

        list.setDanishExample(CardExample(danish: "Hunde gør.", translation: "Dogs bark."), forCardID: card.id, at: first.addingTimeInterval(60))
        XCTAssertEqual(list.cards.first?.danishExample, picked)
        XCTAssertEqual(list.cards.first?.updatedAt, first)
    }
}
