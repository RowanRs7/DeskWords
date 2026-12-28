import Foundation
import SQLite3

@main
struct DeckTests {
    static func main() throws {
        try checkWordLoading()
        try checkCalendar()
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
        try checkBackupRetry(words, day: day)
    }

    private static func checkWordLoading() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let rows = [["book", "/bʊk/", "n. 书 v. 预订"], ["booklist", "bʊklɪst", "书目"]]
        try JSONEncoder().encode(rows).write(to: url)
        let words = try Word.load(from: url)
        precondition(words[0].ipa == "bʊk" && words[0].part == "n." && words[0].meaning == "书 v. 预订")
        precondition(words[1].part.isEmpty && words.map(\.definition) == rows.map { $0[2] })

        for invalid in [[], [rows[0], ["missing fields"]], [["", "ipa", "释义"]],
                        [["word", "//", "释义"]], [["word", "ipa", ""]]] {
            try JSONEncoder().encode(invalid).write(to: url)
            do {
                _ = try Word.load(from: url)
                preconditionFailure("Accepted invalid dictionary: \(invalid)")
            } catch CocoaError.fileReadCorruptFile {}
        }
        print("PASS: word parsing, multiple senses, optional part of speech and invalid rows")
    }

    private static func checkCalendar() throws {
        try withDatabase { url, settings in
            let log = try StudyLog(StudyStore(url: url, legacy: settings))
            let calendar = Calendar(identifier: .gregorian)
            let midnight = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
            let before = midnight.addingTimeInterval(-1)
            try log.record("book", on: before)
            try log.record("book", on: midnight)
            try log.record("book", on: midnight.addingTimeInterval(1))
            precondition(log.count(before) == 1 && log.count(midnight) == 1 && log.streak(midnight) == 2)
            let week = log.week(0, today: midnight)
            precondition(week.map(\.count) == [0, 0, 0, 0, 0, 1, 1] && week[5].label == "12/31")
            try log.record("first", on: log.offset(-6, from: midnight))
            precondition(!log.canGoBack(0, today: midnight))
            try log.record("older", on: log.offset(-7, from: midnight))
            precondition(log.canGoBack(0, today: midnight) && !log.canGoBack(1, today: midnight))
            precondition(log.week(1, today: midnight).map(\.count) == [0, 0, 0, 0, 0, 0, 1])
        }
        print("PASS: local New Year midnight, daily deduplication and seven-day page boundaries")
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

    private static func checkBackupRetry(_ words: [Word], day: Date) throws {
        try withDatabase { url, settings in
            let files = FileManager.default
            let directory = url.deletingLastPathComponent().appendingPathComponent("backups")
            let deck = try Deck(words: words, preferences: settings, databaseURL: url)
            // Block directory creation for the first card without changing filesystem permissions.
            try Data().write(to: directory)
            FileHandle.standardError.write(Data("TEST: 预期下一次自动备份失败，验证重试机制\n".utf8))
            try deck.next(on: day)
            let reopened = try Deck(words: words, preferences: settings, databaseURL: url)
            precondition(reopened.index == 1 && reopened.log.count(day) == 1)
            try files.removeItem(at: directory)

            try deck.toggleMark(words[3])
            precondition(deck.startReview() && deck.index == 3)
            try deck.next(on: day)
            precondition(!deck.isReviewing && deck.index == 1)
            try deck.next(on: day)
            let snapshots = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            precondition(snapshots.count == 1)
            let restored = try Deck(words: words, preferences: settings, databaseURL: snapshots[0])
            let studied = try restored.studiedIndices(on: day)
            precondition(restored.index == 1 && restored.saved == [words[3].english] && studied == [0, 3])
            precondition(deck.index == 2 && deck.log.count(day) == 3)
        }
        print("PASS: backup failure preserves progress, review retries backup and later cards preserve the snapshot")
    }
}
