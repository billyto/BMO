import XCTest
@testable import BMOLib

final class DanishVoiceTests: XCTestCase {
    private func voice(_ id: String, _ language: String = "da-DK", quality: VoiceInfo.Quality = .standard, name: String? = nil) -> VoiceInfo {
        VoiceInfo(identifier: id, name: name ?? id, language: language, quality: quality)
    }

    func testBestPrefersPremiumThenEnhanced() {
        let standard = voice("a")
        let enhanced = voice("b", quality: .enhanced)
        let premium = voice("c", quality: .premium)
        XCTAssertEqual(DanishVoice.best(from: [standard, enhanced, premium]), premium)
        XCTAssertEqual(DanishVoice.best(from: [standard, enhanced]), enhanced)
        XCTAssertEqual(DanishVoice.best(from: [standard]), standard)
    }

    func testBestIgnoresOtherLanguages() {
        XCTAssertNil(DanishVoice.best(from: [voice("en", "en-US", quality: .premium)]))
        XCTAssertNil(DanishVoice.best(from: [voice("de", "de-DK", quality: .premium)]))
        XCTAssertEqual(DanishVoice.best(from: [voice("en", "en-US", quality: .premium), voice("da", "da")])?.identifier, "da")
    }

    func testBestTieIsStableWhateverTheOrder() {
        let magnus = voice("com.apple.voice.enhanced.da-DK.Magnus", quality: .enhanced)
        let sara = voice("com.apple.voice.enhanced.da-DK.Sara", quality: .enhanced)
        XCTAssertEqual(DanishVoice.best(from: [magnus, sara]), magnus)
        XCTAssertEqual(DanishVoice.best(from: [sara, magnus]), magnus)
    }

    func testResolveHonoursAnInstalledPick() {
        let magnus = voice("magnus", quality: .enhanced)
        let sara = voice("sara", quality: .premium)
        XCTAssertEqual(DanishVoice.resolve(preferred: "magnus", from: [magnus, sara]), magnus)
    }

    func testResolveFallsBackToBest() {
        let magnus = voice("magnus", quality: .enhanced)
        let sara = voice("sara", quality: .premium)
        XCTAssertEqual(DanishVoice.resolve(preferred: nil, from: [magnus, sara]), sara)
        XCTAssertEqual(DanishVoice.resolve(preferred: "removed", from: [magnus, sara]), sara)
        // A non-Danish pick (e.g. from a hand-edited default) isn't used for Danish.
        XCTAssertEqual(DanishVoice.resolve(preferred: "en", from: [voice("en", "en-US", quality: .premium), magnus]), magnus)
    }

    func testChoicesAreDanishBestFirstWithoutDuplicates() {
        let voices = [
            voice("com.apple.voice.super-compact.da-DK.Sara", name: "Sara"),
            voice("com.apple.voice.compact.da-DK.Sara", name: "Sara"),
            voice("com.apple.voice.enhanced.da-DK.Sara", quality: .enhanced, name: "Sara (Enhanced)"),
            voice("com.apple.voice.enhanced.da-DK.Magnus", quality: .enhanced, name: "Magnus (Enhanced)"),
            voice("en", "en-US", quality: .premium),
        ]
        XCTAssertEqual(DanishVoice.choices(from: voices).map(\.identifier), [
            "com.apple.voice.enhanced.da-DK.Magnus",
            "com.apple.voice.enhanced.da-DK.Sara",
            "com.apple.voice.compact.da-DK.Sara",
        ])
    }

    func testLabelAddsQualityOnce() {
        XCTAssertEqual(voice("x", quality: .enhanced, name: "Sara (Enhanced)").label, "Sara (Enhanced)")
        XCTAssertEqual(voice("x", quality: .enhanced, name: "Sara").label, "Sara (Enhanced)")
        XCTAssertEqual(voice("x", quality: .premium, name: "Magnus").label, "Magnus (Premium)")
        XCTAssertEqual(voice("x", name: "Sara").label, "Sara")
    }
}
