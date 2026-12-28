import Foundation

struct Word {
    let english: String
    let ipa: String
    let part: String
    let meaning: String

    var definition: String { part.isEmpty ? meaning : "\(part) \(meaning)" }

    static func load(from url: URL) throws -> [Word] {
        let rows = try JSONDecoder().decode([[String]].self, from: Data(contentsOf: url))
        guard !rows.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return try rows.map { row in
            guard row.count == 3, !row[0].isEmpty, !row[2].isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let ipa = row[1].trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !ipa.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            // Some entries have no part of speech. Keep later senses in the definition.
            let fields = row[2].split(separator: " ", maxSplits: 1)
            if fields.count == 2, fields[0].hasSuffix(".") {
                return Word(english: row[0], ipa: ipa, part: String(fields[0]), meaning: String(fields[1]))
            }
            return Word(english: row[0], ipa: ipa, part: "", meaning: row[2])
        }
    }
}

final class Deck {
    // Keep the round stable when a word is unmarked during review.
    private struct Review {
        let indices: [Int]
        var position = 0
    }

    let words: [Word]
    private let lookup: [String: Int]
    let log: StudyLog
    let preferences: UserDefaults
    private let store: StudyStore
    private var studyIndex: Int
    private var review: Review?
    private(set) var saved: Set<String>
    var index: Int {
        guard let review else { return studyIndex }
        return review.indices[review.position]
    }
    var word: Word { words[index] }
    var marked: Bool { saved.contains(word.english) }
    var isReviewing: Bool { review != nil }
    var position: Int { (review?.position ?? studyIndex) + 1 }
    var length: Int { review?.indices.count ?? words.count }
    var canGoPrevious: Bool { !isReviewing || position > 1 }
    var isLastReviewWord: Bool { isReviewing && position == length }
    var bookmarkCount: Int { saved.lazy.filter { self.lookup[$0] != nil }.count }

    init(words: [Word], preferences: UserDefaults, databaseURL: URL) throws {
        precondition(!words.isEmpty)
        self.words = words
        let lookup = Dictionary(words.indices.map { (words[$0].english, $0) }, uniquingKeysWith: { first, _ in first })
        self.lookup = lookup
        self.preferences = preferences
        let store = try StudyStore(url: databaseURL, legacy: preferences)
        self.store = store
        log = try StudyLog(store)
        studyIndex = try store.currentWord().flatMap { lookup[$0] } ?? 0
        saved = try store.bookmarks()
    }

    func studiedIndices(on day: Date) throws -> [Int] {
        try log.entries(day).compactMap { lookup[$0] }
    }

    func libraryIndices(bookmarksOnly: Bool, query: String = "") -> [Int] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.indices.filter { index in
            let word = words[index]
            if bookmarksOnly && !saved.contains(word.english) { return false }
            return q.isEmpty || word.english.localizedCaseInsensitiveContains(q) || word.meaning.contains(q)
        }
    }

    @discardableResult
    func startReview(query: String = "") -> Bool {
        let indices = libraryIndices(bookmarksOnly: true, query: query)
        guard !indices.isEmpty else { return false }
        review = Review(indices: indices)
        return true
    }

    func endReview() { review = nil }

    func next(on date: Date = Date()) throws {
        if isReviewing {
            try log.record(word.english, on: date)
            if isLastReviewWord { endReview() }
            else { review?.position += 1 }
        } else {
            let next = (studyIndex + 1) % words.count
            try log.record(word.english, on: date, nextWord: words[next].english)
            studyIndex = next
        }
    }

    func previous() throws {
        guard canGoPrevious else { return }
        if isReviewing { review?.position -= 1 }
        else { try show((studyIndex + words.count - 1) % words.count) }
    }

    func show(_ index: Int) throws {
        guard words.indices.contains(index) else { return }
        try store.saveProgress(words[index].english)
        endReview()
        studyIndex = index
    }

    func toggleMark(_ target: Word? = nil) throws {
        let key = (target ?? word).english
        let adding = !saved.contains(key)
        try store.setBookmark(key, saved: adding)
        if adding { saved.insert(key) }
        else { saved.remove(key) }
    }
}
