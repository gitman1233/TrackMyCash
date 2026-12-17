import Foundation

/// Календарь приложения: русская локаль, неделя с понедельника.
enum TrackerCalendar {
    static let locale = Locale(identifier: "ru_RU")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        calendar.timeZone = TimeZone.current
        return calendar
    }
}

/// Полуоткрытый интервал [start, end).
struct DateRange: Equatable {
    var start: Date
    var end: Date

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// Сколько дней периода уже прошло (включая сегодня). Для прошлых периодов — все дни.
    /// Нужно для «средней выручки в день», чтобы текущий месяц не делился на 31.
    func elapsedDays(now: Date, calendar: Calendar) -> Int {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        var effectiveEnd = min(end, tomorrow)
        if effectiveEnd <= start { effectiveEnd = end }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: start),
            to: calendar.startOfDay(for: effectiveEnd)
        ).day ?? 1
        return max(1, days)
    }
}

enum PeriodKind: String, CaseIterable, Identifiable {
    case day
    case week
    case month
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: return "День"
        case .week: return "Неделя"
        case .month: return "Месяц"
        case .custom: return "Период"
        }
    }
}

/// Выбранный период в статистике.
struct PeriodSelection: Equatable {
    var kind: PeriodKind = .week
    /// Любая дата внутри периода (для дня/недели/месяца).
    var anchor: Date = Date()
    /// Свой период: первый и последний день включительно.
    var customStart: Date = Date()
    var customEnd: Date = Date()

    func range(in calendar: Calendar) -> DateRange {
        switch kind {
        case .day:
            let start = calendar.startOfDay(for: anchor)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            return DateRange(start: start, end: end)
        case .week:
            if let interval = calendar.dateInterval(of: .weekOfYear, for: anchor) {
                return DateRange(start: interval.start, end: interval.end)
            }
            let start = calendar.startOfDay(for: anchor)
            return DateRange(start: start, end: start.addingTimeInterval(7 * 86_400))
        case .month:
            if let interval = calendar.dateInterval(of: .month, for: anchor) {
                return DateRange(start: interval.start, end: interval.end)
            }
            let start = calendar.startOfDay(for: anchor)
            return DateRange(start: start, end: start.addingTimeInterval(30 * 86_400))
        case .custom:
            let first = calendar.startOfDay(for: min(customStart, customEnd))
            let last = calendar.startOfDay(for: max(customStart, customEnd))
            let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last.addingTimeInterval(86_400)
            return DateRange(start: first, end: end)
        }
    }

    /// Соседний период: -1 — предыдущий, +1 — следующий.
    func shifted(by step: Int, in calendar: Calendar) -> PeriodSelection {
        var copy = self
        switch kind {
        case .day:
            copy.anchor = calendar.date(byAdding: .day, value: step, to: anchor) ?? anchor
        case .week:
            copy.anchor = calendar.date(byAdding: .day, value: 7 * step, to: anchor) ?? anchor
        case .month:
            copy.anchor = calendar.date(byAdding: .month, value: step, to: anchor) ?? anchor
        case .custom:
            let current = range(in: calendar)
            let days = calendar.dateComponents([.day], from: current.start, to: current.end).day ?? 1
            copy.customStart = calendar.date(byAdding: .day, value: days * step, to: customStart) ?? customStart
            copy.customEnd = calendar.date(byAdding: .day, value: days * step, to: customEnd) ?? customEnd
        }
        return copy
    }

    func title(in calendar: Calendar) -> String {
        let current = range(in: calendar)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: current.end) ?? current.start
        switch kind {
        case .day:
            if calendar.isDateInToday(current.start) { return "Сегодня, " + Fmt.dayMonth(current.start) }
            if calendar.isDateInYesterday(current.start) { return "Вчера, " + Fmt.dayMonth(current.start) }
            return Fmt.dayMonthYear(current.start)
        case .month:
            return Fmt.monthYear(current.start)
        case .week, .custom:
            return Fmt.rangeTitle(current.start, lastDay, calendar: calendar)
        }
    }

    /// Содержит ли период текущий момент.
    func containsNow(in calendar: Calendar, now: Date = Date()) -> Bool {
        range(in: calendar).contains(now)
    }
}
