import Foundation
import SQLite3

/// One connection owned by the deck. All calls run serially on the app's main thread.
final class StudyStore {
    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let db: OpaquePointer
    private let backups: URL
    private var lastBackupDay: String?

    static func defaultURL() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        return support.appendingPathComponent("桌词/zhuoci.sqlite")
    }

    init(url: URL, legacy: UserDefaults) throws {
        backups = url.deletingLastPathComponent().appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        var connection: OpaquePointer?
        guard sqlite3_open(url.path, &connection) == SQLITE_OK, let connection else {
            let reason = String(cString: sqlite3_errmsg(connection))
            sqlite3_close(connection)
            throw Failure(message: "\(url.path)\n\(reason)")
        }
        db = connection
        sqlite3_busy_timeout(db, 1000)
        try transaction {
            var version: Int32 = -1
            try execute("PRAGMA user_version") { version = sqlite3_column_int($0, 0) }
            switch version {
            case 0:
                try createSchema()
                try importLegacy(legacy)
                try execute("PRAGMA user_version = 1")
            case 1: break
            default: throw Failure(message: "无法识别数据库版本 \(version)，请使用新版桌词。")
            }
        }
    }

    deinit { sqlite3_close(db) }

    private func createSchema() throws {
        // The integer key preserves first-seen order, including imports without timestamps.
        try execute("""
            CREATE TABLE study_entries (
                id INTEGER PRIMARY KEY,
                day TEXT NOT NULL,
                word TEXT NOT NULL,
                recorded_at REAL,
                UNIQUE (day, word)
            )
            """)
        try execute("CREATE TABLE bookmarks (word TEXT PRIMARY KEY NOT NULL)")
        try execute("CREATE TABLE progress (id INTEGER PRIMARY KEY CHECK (id = 1), word TEXT NOT NULL)")
    }

    private func importLegacy(_ settings: UserDefaults) throws {
        func value<T>(_ key: String, as type: T.Type) throws -> T? {
            guard let raw = settings.object(forKey: key) else { return nil }
            guard let value = raw as? T else {
                throw Failure(message: "旧版学习数据格式异常（\(key)），未完成迁移。原数据已保留。")
            }
            return value
        }

        if let word = try value("word", as: String.self) { try saveProgress(word) }
        for word in try value("saved", as: [String].self) ?? [] {
            try setBookmark(word, saved: true)
        }
        let days = try value("studyByDate", as: [String: [String]].self) ?? [:]
        for (day, words) in days {
            for word in words {
                try execute("INSERT INTO study_entries(day, word) VALUES (?, ?) ON CONFLICT(day, word) DO NOTHING",
                            [day, word])
            }
        }
    }

    func currentWord() throws -> String? {
        var word: String?
        try execute("SELECT word FROM progress WHERE id = 1") { word = try text($0) }
        return word
    }

    func saveProgress(_ word: String) throws {
        try execute("INSERT INTO progress(id, word) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET word = excluded.word", [word])
    }

    func bookmarks() throws -> Set<String> {
        var words = Set<String>()
        try execute("SELECT word FROM bookmarks") { words.insert(try text($0)) }
        return words
    }

    func setBookmark(_ word: String, saved: Bool) throws {
        let sql = saved ? "INSERT INTO bookmarks(word) VALUES (?) ON CONFLICT(word) DO NOTHING"
                        : "DELETE FROM bookmarks WHERE word = ?"
        try execute(sql, [word])
    }

    func dailyCounts() throws -> [String: Int] {
        var counts: [String: Int] = [:]
        try execute("SELECT day, COUNT(*) FROM study_entries GROUP BY day") { row in
            counts[try text(row)] = Int(sqlite3_column_int64(row, 1))
        }
        return counts
    }

    func entries(on day: String) throws -> [String] {
        var words: [String] = []
        try execute("SELECT word FROM study_entries WHERE day = ? ORDER BY id", [day]) {
            words.append(try text($0))
        }
        return words
    }

    /// Commit the word being left and the resume position together. Reviews leave progress alone.
    func record(_ word: String, day: String, date: Date, nextWord: String?) throws -> Bool {
        var inserted = false
        try transaction {
            try execute("""
                INSERT INTO study_entries(day, word, recorded_at) VALUES (?, ?, ?)
                ON CONFLICT(day, word) DO NOTHING
                """, [day, word, String(date.timeIntervalSince1970)])
            inserted = sqlite3_changes(db) == 1
            if let nextWord { try saveProgress(nextWord) }
        }
        if day != lastBackupDay {
            do {
                try backup(on: day)
                lastBackupDay = day
            } catch {
                // The study transaction already committed. Retry the backup on the next card.
                NSLog("桌词自动备份失败：%@", error.localizedDescription)
            }
        }
        return inserted
    }

    private func backup(on day: String) throws {
        let files = FileManager.default
        let destination = backups.appendingPathComponent("auto-\(day).sqlite")
        guard !files.fileExists(atPath: destination.path) else { return }
        try files.createDirectory(at: backups, withIntermediateDirectories: true)
        let temporary = backups.appendingPathComponent(".\(UUID().uuidString).tmp")
        defer { try? files.removeItem(at: temporary) }
        try execute("VACUUM INTO ?", [temporary.path])
        try files.moveItem(at: temporary, to: destination)

        let snapshots = try files.contentsOfDirectory(atPath: backups.path).filter {
            $0.range(of: #"^auto-[0-9]{4}-[0-9]{2}-[0-9]{2}\.sqlite$"#, options: .regularExpression) != nil
        }.sorted()
        for name in snapshots.dropLast(7) {
            let file = backups.appendingPathComponent(name)
            if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                try files.removeItem(at: file)
            }
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private var failure: Failure { Failure(message: String(cString: sqlite3_errmsg(db))) }

    private func text(_ row: OpaquePointer) throws -> String {
        guard let value = sqlite3_column_text(row, 0) else { throw failure }
        return String(cString: value)
    }

    private func execute(_ sql: String, _ values: [String] = [],
                         row: (OpaquePointer) throws -> Void = { _ in }) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(i + 1), value, -1, transient) == SQLITE_OK else {
                throw failure
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try row(statement)
            case SQLITE_DONE: return
            default: throw failure
            }
        }
    }
}
