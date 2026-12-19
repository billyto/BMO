import Foundation

/// An example sentence on a card: Danish, with its English translation.
/// Encodes as Danki's `example` object (`danish`, optional `translation`).
struct CardExample: Codable, Equatable, Sendable {
    var danish: String
    var translation: String?
}

/// Offline table of Tatoeba sentence pairs, built by
/// `scripts/build-danish-examples.py` into `Resources/danish-examples.json`.
/// Picks one example per card; no network.
struct DanishExamples: Sendable {
    struct Sentence: Equatable, Sendable {
        let danish: String
        let english: String
        /// Lowercased words, worked out once.
        let danishWords: [String]
        let englishWords: [String]
    }

    private let sentences: [Sentence]
    /// Danish word → indices into `sentences` of the sentences that use it.
    private let index: [String: [Int]]

    init(pairs: [(danish: String, english: String)]) {
        var sentences: [Sentence] = []
        var index: [String: [Int]] = [:]
        for pair in pairs {
            let sentence = Sentence(
                danish: pair.danish,
                english: pair.english,
                danishWords: Self.words(in: pair.danish),
                englishWords: Self.words(in: pair.english)
            )
            for word in Set(sentence.danishWords) {
                index[word, default: []].append(sentences.count)
            }
            sentences.append(sentence)
        }
        self.sentences = sentences
        self.index = index
    }

    init(data: Data) throws {
        struct Row: Decodable {
            let danish: String
            let english: String
            init(from decoder: Decoder) throws {
                var row = try decoder.unkeyedContainer()
                _ = try row.decode(Int.self) // Tatoeba id, kept in the file for attribution
                danish = try row.decode(String.self)
                english = try row.decode(String.self)
            }
        }
        struct Table: Decodable { let sentences: [Row] }
        let rows = try JSONDecoder().decode(Table.self, from: data).sentences
        self.init(pairs: rows.map { ($0.danish, $0.english) })
    }

    /// The bundled table, read and indexed on first use (about 3 MB).
    /// Empty if the resource is missing or unreadable: cards then just get
    /// no example.
    static let bundled: DanishExamples = {
        guard let url = resourceURL,
              let data = try? Data(contentsOf: url),
              let table = try? DanishExamples(data: data) else {
            return DanishExamples(pairs: [])
        }
        return table
    }()

    static var resourceURL: URL? {
        Bundle.module.url(forResource: "danish-examples", withExtension: "json")
    }

    /// Words in the card's English that don't say which sense is meant.
    private static let englishStopWords: Set<String> = [
        "a", "an", "the", "to", "be", "is", "of", "it", "in", "on", "at", "do", "my", "me",
        "and", "for", "one", "some", "you", "your", "its", "his", "her", "are", "was",
    ]

    /// Frequent Tatoeba character names: a sentence about "Tom" teaches less
    /// than one about "jeg" or "hun".
    private static let names: Set<String> = ["tom", "mary", "john", "maria", "ken", "jim", "alice", "bob"]

    /// One sentence for a card, or nil when none fits:
    /// - It uses the card's Danish: for a single word (or "at"/"en"/"et" +
    ///   word) the whole word (both parts of "Fuji-bjerget") or one of
    ///   `forms` (hund → hunden, hunde…); for a
    ///   phrase of up to 3 words, the whole phrase in order.
    /// - Its English contains a word of the card's English (by prefix, so
    ///   "dog" matches "dogs"; words under 3 letters must match exactly, so
    ///   "go" doesn't match "good"). That keeps the card's sense: "tør" (dry)
    ///   doesn't get "Tør næsen" (wipe your nose).
    /// - Then: no character names, 4 to 8 words, shortest first.
    func example(danish: String, english: String, forms: [String] = []) -> CardExample? {
        let senseWords = Self.words(in: english).filter { $0.count >= 2 && !Self.englishStopWords.contains($0) }
        guard !senseWords.isEmpty else { return nil }

        let candidates: [Int]
        if let query = DanishWordClassService.query(for: danish) {
            // The word itself must appear whole: "Fuji-bjerget" needs both
            // "fuji" and "bjerget", in order. Multi-word forms ("har løbet")
            // are matched by their last word.
            let formWords = Set(forms.compactMap { Self.words(in: $0).last })
            candidates = Array(Set(sentences(containing: Self.words(in: query.word)) + formWords.flatMap { index[$0] ?? [] })).sorted()
        } else {
            let phrase = Self.words(in: danish)
            guard (2...3).contains(phrase.count) else { return nil }
            candidates = sentences(containing: phrase)
        }

        let best = candidates
            .filter { i in
                sentences[i].englishWords.contains { word in senseWords.contains { Self.matches(word, $0) } }
            }
            .min { rank(sentences[$0], $0) < rank(sentences[$1], $1) }
        return best.map { CardExample(danish: sentences[$0].danish, translation: sentences[$0].english) }
    }

    /// Indices of the sentences that contain `run` in order, with nothing between.
    private func sentences(containing run: [String]) -> [Int] {
        guard let first = run.first else { return [] }
        let withFirst = index[first] ?? []
        return run.count == 1 ? withFirst : withFirst.filter { sentences[$0].danishWords.containsRun(run) }
    }

    private func rank(_ sentence: Sentence, _ index: Int) -> (Int, Int, Int, Int) {
        let hasName = sentence.danishWords.contains { Self.names.contains($0) }
        let count = sentence.danishWords.count
        return (hasName ? 1 : 0, (4...8).contains(count) ? 0 : 1, count, index)
    }

    static func matches(_ word: String, _ senseWord: String) -> Bool {
        word == senseWord || (senseWord.count >= 3 && word.hasPrefix(senseWord))
    }

    static func words(in text: String) -> [String] {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}

private extension Array where Element == String {
    /// Whether `run` appears in order, with nothing between.
    func containsRun(_ run: [String]) -> Bool {
        guard !run.isEmpty, run.count <= count else { return false }
        return (0...(count - run.count)).contains { Array(self[$0..<($0 + run.count)]) == run }
    }
}
