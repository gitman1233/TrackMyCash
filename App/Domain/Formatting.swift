import Foundation

/// Форматирование дат и длительностей на русском.
enum Fmt {
    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = TrackerCalendar.locale
        formatter.calendar = TrackerCalendar.calendar
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = format
        return formatter
    }

    private static let dayMonthFormatter = makeFormatter("d MMMM")
    private static let dayMonthYearFormatter = makeFormatter("d MMMM yyyy")
    private static let dayShortMonthFormatter = makeFormatter("d MMM")
    private static let dayShortMonthYearFormatter = makeFormatter("d MMM yyyy")
    private static let dayOnlyFormatter = makeFormatter("d")
    private static let monthYearFormatter = makeFormatter("LLLL yyyy")
    private static let dateTimeFormatter = makeFormatter("d MMM yyyy, HH:mm")
    private static let shortDateTimeFormatter = makeFormatter("d MMM, HH:mm")
    private static let fileStampFormatter = makeFormatter("yyyy-MM-dd_HH-mm")
    private static let csvFormatter = makeFormatter("dd.MM.yyyy HH:mm")

    static func dayMonth(_ date: Date) -> String { dayMonthFormatter.string(from: date) }
    static func dayMonthYear(_ date: Date) -> String { dayMonthYearFormatter.string(from: date) }
    static func dateTime(_ date: Date) -> String { dateTimeFormatter.string(from: date) }
    static func shortDateTime(_ date: Date) -> String { shortDateTimeFormatter.string(from: date) }
    static func fileStamp(_ date: Date) -> String { fileStampFormatter.string(from: date) }
    static func csvDate(_ date: Date) -> String { csvFormatter.string(from: date) }

    static func monthYear(_ date: Date) -> String {
        capitalized(monthYearFormatter.string(from: date))
    }

    /// "14–20 декабря 2026", "29 сент. – 5 окт. 2026", "29 дек. 2026 – 4 янв. 2027".
    static func rangeTitle(_ first: Date, _ last: Date, calendar: Calendar) -> String {
        if calendar.isDate(first, inSameDayAs: last) {
            return dayMonthYear(first)
        }
        let a = calendar.dateComponents([.year, .month], from: first)
        let b = calendar.dateComponents([.year, .month], from: last)
        if a.year == b.year && a.month == b.month {
            return dayOnlyFormatter.string(from: first) + "–" + dayMonthYear(last)
        }
        if a.year == b.year {
            return dayShortMonthFormatter.string(from: first) + " – " + dayShortMonthYearFormatter.string(from: last)
        }
        return dayShortMonthYearFormatter.string(from: first) + " – " + dayShortMonthYearFormatter.string(from: last)
    }

    static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
}

/// Длительность распродажи: "45 мин", "3 ч 20 мин", "2 дн 4 ч".
enum DurationFormat {
    static func string(_ interval: TimeInterval) -> String {
        let totalMinutes = Int((max(0, interval) / 60).rounded())
        if totalMinutes < 1 { return "меньше минуты" }
        let days = totalMinutes / 1440
        let hours = (totalMinutes % 1440) / 60
        let minutes = totalMinutes % 60
        if days == 0 {
            if hours == 0 { return "\(minutes) мин" }
            return minutes == 0 ? "\(hours) ч" : "\(hours) ч \(minutes) мин"
        }
        return hours == 0 ? "\(days) дн" : "\(days) дн \(hours) ч"
    }
}
