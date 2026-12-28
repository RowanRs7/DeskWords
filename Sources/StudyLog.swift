import Foundation

/// Local Gregorian dates. Only a deliberate "next" records the word being left.
final class StudyLog {
    let storage: UserDefaults
    private var days: [String: [String]]
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    init(_ storage: UserDefaults) {
        self.storage = storage
        days = storage.dictionary(forKey: "studyByDate") as? [String:[String]] ?? [:]
    }

    private func key(_ date: Date) -> String {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }

    func offset(_ n: Int, from date: Date) -> Date {
        calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: date))!
    }

    func record(_ word: String, on date: Date = Date()) {
        let day = key(date)
        if days[day]?.contains(word) == true { return }
        days[day, default: []].append(word)
        storage.set(days, forKey: "studyByDate")
    }

    func entries(_ date: Date) -> [String] { days[key(date)] ?? [] }
    func count(_ date: Date) -> Int { entries(date).count }
    var totalDays: Int { days.count }

    func streak(_ today: Date) -> Int {
        // Today's streak can still be continued until local midnight.
        var date = count(today) > 0 ? today : offset(-1, from: today)
        var length = 0
        while count(date) > 0 {
            length += 1
            date = offset(-1, from: date)
        }
        return length
    }

    func week(_ page: Int, today: Date) -> [(label: String, count: Int)] {
        (0..<7).map { i in
            let date = offset(i - 6 - 7*page, from: today)
            let label = page == 0 && i == 6 ? "今天" : String(key(date).suffix(5)).replacingOccurrences(of:"-", with:"/")
            return (label, count(date))
        }
    }

    func canGoBack(_ page: Int, today: Date) -> Bool {
        guard let first = days.keys.min() else { return false }
        return first < key(offset(-6 - page*7, from: today))
    }
}
