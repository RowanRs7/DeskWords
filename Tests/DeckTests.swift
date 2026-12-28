import Foundation
import SQLite3

@main
struct DeckTests {
    static func main() throws {
        let words = try Word.load(from: URL(fileURLWithPath: "Resources/IELTS/ielts.json"))
        precondition(words.count == 4794 && Set(words.map(\.english)).count == words.count)
        precondition(words.allSatisfy { !$0.ipa.contains("/") && !$0.meaning.isEmpty })

        let day = Date(timeIntervalSince1970: 1_700_000_000)
        try withDatabase { url, settings in
            try checkDeck(words, day: day, url: url, settings: settings)
        }
        try checkMigration(words)
        try checkWriteFailures(words, day: day)
        try checkBackups(words, day: day)
    }

    private static func checkDeck(_ words: [Word], day: Date, url: URL, settings: UserDefaults) throws {
        settings.set("missing", forKey: "word")
        settings.set(["missing"], forKey: "saved")
        let deck = try Deck(words: words, preferences: settings, databaseURL: url)
        let tomorrow = deck.log.offset(1, from: day)
        precondition(deck.index == 0 && deck.bookmarkCount == 0 && !deck.startReview())
        try deck.previous()
        precondition(deck.index == words.count - 1 && deck.log.totalDays == 0)
        try deck.next(on: day)
        let entries = try deck.log.entries(day)
        precondition(deck.index == 0 && entries == ["zoology"])
        try deck.show(20)
        try deck.toggleMark(words[3])
        try deck.toggleMark(words[1])
        precondition(deck.libraryIndices(bookmarksOnly: true) == [1, 3])
        precondition(deck.libraryIndices(bookmarksOnly: false, query: " ZOOLOGY ") == [words.count - 1])
        precondition(!deck.startReview(query: "zoology") && deck.index == 20)
        print("PASS: IELTS data, missing entries, full deck navigation and search")

        precondition(deck.startReview() && deck.index == 1 && deck.length == 2)
        try deck.previous()
        precondition(!deck.canGoPrevious && deck.position == 1 && deck.index == 1)
        try deck.toggleMark()
        try deck.toggleMark(words[2])
        try deck.next(on: day)
        precondition(deck.index == 3 && deck.isLastReviewWord && deck.canGoPrevious)
        let restored = try Deck(words: words, preferences: settings, databaseURL: url)
        precondition(restored.index == 20 && !restored.isReviewing && restored.saved.contains("missing"))
        precondition(restored.libraryIndices(bookmarksOnly: true) == [2, 3])
        try deck.previous()
        precondition(deck.index == 1 && !deck.marked && deck.log.count(day) == 2)
        try deck.next(on: day)
        try deck.next(on: day)
        precondition(deck.index == 20 && !deck.isReviewing)
        let studied = try deck.studiedIndices(on: day)
        precondition(studied == [words.count - 1, 1, 3])
        print("PASS: fixed review order, previous, completion, deduplication and restart")

        try deck.toggleMark(words[1])
        precondition(deck.startReview(query: "才干") && deck.isLastReviewWord && deck.index == 1)
        try deck.next(on: tomorrow)
        let nextDay = try deck.log.entries(tomorrow)
        precondition(deck.index == 20 && nextDay == ["ability"])
        precondition(deck.startReview())
        precondition(deck.startReview(query: " ABILITY ") && deck.length == 1)
        precondition(!deck.startReview(query: "zoology") && deck.isReviewing)
        deck.endReview()
        precondition(deck.index == 20 && deck.log.count(tomorrow) == 1)
        precondition(deck.startReview())
        try deck.show(3)
        precondition(deck.index == 3 && !deck.isReviewing && settings.string(forKey: "word") == "missing")
        try deck.next(on: tomorrow)
        precondition(deck.index == 4 && deck.log.count(tomorrow) == 2)
        try deck.log.record("missing", on: tomorrow)
        let known = try deck.studiedIndices(on: tomorrow)
        precondition(deck.log.count(tomorrow) == 3 && known == [1, 3])
        precondition(deck.log.streak(deck.log.offset(2, from: day)) == 2)
        precondition(deck.log.streak(deck.log.offset(3, from: day)) == 0)
        let reopened = try Deck(words: words, preferences: settings, databaseURL: url)
        precondition(reopened.log.totalDays == 2 && reopened.index == 4)
        print("PASS: filtered review, early exit, direct jump, date rollover and streak")
    }

    private static func withDatabase(_ test: (URL, UserDefaults) throws -> Void) throws {
        let suite = "local.zhuoci.store-tests." + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let settings = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            settings.removePersistentDomain(forName: suite)
        }
        try test(directory.appendingPathComponent("zhuoci.sqlite"), settings)
    }

    private static func expectFailure(_ operation: () throws -> Void) {
        do {
            try operation()
            preconditionFailure("Expected SQLite operation to fail")
        } catch {}
    }

    private static func executeSQL(_ sql: String, at url: URL) {
        var connection: OpaquePointer?
        precondition(sqlite3_open(url.path, &connection) == SQLITE_OK)
        defer { sqlite3_close(connection) }
        precondition(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK,
                     String(cString: sqlite3_errmsg(connection)))
    }

    private static func checkMigration(_ words: [Word]) throws {
        try withDatabase { url, settings in
            let day = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 1))!
            let oldEntries = ["ability", "can't", "ability", "abbreviation"]
            settings.set("ability", forKey: "word")
            settings.set(["can't", "ability", "ability"], forKey: "saved")
            settings.set(["2026-01-01": 12], forKey: "studyByDate")
            settings.set(0.32, forKey: "speechRate")
            expectFailure { _ = try Deck(words: words, preferences: settings, databaseURL: url) }

            settings.set(["2025-12-31": ["can't"], "2026-01-01": oldEntries], forKey: "studyByDate")
            let deck = try Deck(words: words, preferences: settings, databaseURL: url)
            let entries = try deck.log.entries(day)
            precondition(entries == ["ability", "can't", "abbreviation"])
            precondition(deck.saved == ["can't", "ability"] && deck.marked && deck.index == 1)
            precondition(deck.log.count(day) == 3 && deck.log.streak(day) == 2)
            try deck.toggleMark()
            try deck.next(on: day)
            precondition(deck.log.count(day) == 3 && deck.index == 2)
            precondition(settings.string(forKey: "word") == "ability" && settings.float(forKey: "speechRate") == 0.32)
            precondition((settings.dictionary(forKey: "studyByDate")?["2026-01-01"] as? [String]) == oldEntries)

            settings.set(["2026-01-01": ["extra"]], forKey: "studyByDate")
            let reopened = try Deck(words: words, preferences: settings, databaseURL: url)
            let reloaded = try reopened.log.entries(day)
            precondition(reloaded == entries && reopened.log.streak(day) == 2)
            precondition(reopened.index == 2 && reopened.saved == ["can't"])
            executeSQL("PRAGMA user_version = 99", at: url)
            expectFailure { _ = try Deck(words: words, preferences: settings, databaseURL: url) }
        }
        print("PASS: migration rollback, retry, order, duplicates, missing words, preserved preferences and schema version")
    }

    private static func checkWriteFailures(_ words: [Word], day: Date) throws {
        try withDatabase { url, settings in
            let deck = try Deck(words: words, preferences: settings, databaseURL: url)
            try deck.show(1)
            try deck.toggleMark()
            executeSQL("""
                CREATE TRIGGER fail_progress BEFORE UPDATE ON progress
                BEGIN SELECT RAISE(ABORT, 'fail resume'); END;
                CREATE TRIGGER fail_bookmark BEFORE DELETE ON bookmarks
                BEGIN SELECT RAISE(ABORT, 'fail bookmark'); END;
                """, at: url)
            expectFailure { try deck.next(on: day) }
            expectFailure { try deck.previous() }
            expectFailure { try deck.toggleMark() }
            precondition(deck.index == 1 && deck.marked && deck.log.totalDays == 0)
            let reopened = try Deck(words: words, preferences: settings, databaseURL: url)
            precondition(reopened.log.totalDays == 0 && reopened.index == 1 && reopened.marked)
            precondition(deck.startReview())
            expectFailure { try deck.show(5) }
            precondition(deck.isReviewing && deck.index == 1)
            try deck.next(on: day)
            precondition(!deck.isReviewing && deck.index == 1 && deck.log.count(day) == 1)
        }
        print("PASS: failed progress and bookmark writes preserve both the UI state and SQLite data")
    }

    private static func checkBackups(_ words: [Word], day: Date) throws {
        try withDatabase { url, settings in
            let files = FileManager.default
            let directory = url.deletingLastPathComponent().appendingPathComponent("backups")
            let deck = try Deck(words: words, preferences: settings, databaseURL: url)
            try deck.toggleMark()
            try deck.next(on: day)
            let manual = directory.appendingPathComponent("manual.sqlite")
            try Data().write(to: manual)
            for offset in 0...8 {
                try deck.next(on: deck.log.offset(offset, from: day))
            }
            let names = try files.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("auto-") }.sorted()
            precondition(names.count == 7 && files.fileExists(atPath: manual.path))
            let copy = directory.appendingPathComponent(names.last!)
            let restored = try Deck(words: words, preferences: settings, databaseURL: copy)
            precondition(restored.log.totalDays == 9 && restored.index == 10 && restored.saved == deck.saved)
            precondition(restored.log.count(day) == 2)
        }
        print("PASS: daily SQLite snapshots, seven-day retention and recovery")
    }
}
