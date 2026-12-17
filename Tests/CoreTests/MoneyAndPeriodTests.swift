import XCTest
@testable import TrackMyCashCore

final class MoneyTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(Money.parse("15000"), 1_500_000)
        XCTAssertEqual(Money.parse("15 000"), 1_500_000)
        XCTAssertEqual(Money.parse("15\u{00A0}000"), 1_500_000)
        XCTAssertEqual(Money.parse("149,9"), 14_990)
        XCTAssertEqual(Money.parse("149.95"), 14_995)
        XCTAssertEqual(Money.parse("0"), 0)
        XCTAssertEqual(Money.parse(",5"), 50)
        XCTAssertNil(Money.parse(""))
        XCTAssertNil(Money.parse("abc"))
        XCTAssertNil(Money.parse("1.234"))
        XCTAssertNil(Money.parse("1,2,3"))
    }

    func testFormat() {
        XCTAssertEqual(Money.format(1_500_000, symbol: "₸"), "15\u{00A0}000\u{00A0}₸")
        XCTAssertEqual(Money.format(14_990, symbol: ""), "149,90")
        XCTAssertEqual(Money.format(-50_000, symbol: ""), "−500")
        XCTAssertEqual(Money.format(123_456_789_00, symbol: ""), "123\u{00A0}456\u{00A0}789")
        XCTAssertEqual(Money.inputString(14_990), "149,90")
        XCTAssertEqual(Money.parse(Money.inputString(14_990)), 14_990)
        XCTAssertEqual(Money.inputString(1_500_000), "15000")
    }

    func testShort() {
        XCTAssertEqual(Money.short(4_500_000, symbol: ""), "45К")
        XCTAssertEqual(Money.short(120_000_000, symbol: ""), "1,2М")
        XCTAssertEqual(Money.short(950_000, symbol: ""), "9500")
    }

    func testDiscount() {
        XCTAssertEqual(Money.applyPercent(1_500_000, percent: 10), 1_350_000)
        XCTAssertEqual(Money.applyPercent(1_000, percent: 12.5), 875)
        XCTAssertEqual(Money.parsePercent("12,5"), 12.5)
        XCTAssertNil(Money.parsePercent("120"))
        XCTAssertEqual(Money.percentString(Money.percentOff(base: 1_500_000, price: 1_200_000)), "20")
    }
}

final class PeriodTests: XCTestCase {
    let calendar = TrackerCalendar.calendar

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testWeekStartsOnMonday() {
        // 17 декабря 2026 — четверг.
        let selection = PeriodSelection(kind: .week, anchor: date(2026, 12, 17))
        let range = selection.range(in: calendar)
        XCTAssertEqual(range.start, date(2026, 12, 14, 0))
        XCTAssertEqual(range.end, date(2026, 12, 21, 0))
    }

    func testMonth() {
        let range = PeriodSelection(kind: .month, anchor: date(2026, 12, 17)).range(in: calendar)
        XCTAssertEqual(range.start, date(2026, 12, 1, 0))
        XCTAssertEqual(range.end, date(2027, 1, 1, 0))
    }

    func testCustomAndShift() {
        var selection = PeriodSelection(kind: .custom)
        selection.customStart = date(2026, 12, 1)
        selection.customEnd = date(2026, 12, 10)
        let range = selection.range(in: calendar)
        XCTAssertEqual(range.start, date(2026, 12, 1, 0))
        XCTAssertEqual(range.end, date(2026, 12, 11, 0))
        let next = selection.shifted(by: 1, in: calendar).range(in: calendar)
        XCTAssertEqual(next.start, date(2026, 12, 11, 0))
    }

    func testElapsedDays() {
        let week = PeriodSelection(kind: .week, anchor: date(2026, 12, 17)).range(in: calendar)
        // В четверг прошло 4 дня недели (пн–чт).
        XCTAssertEqual(week.elapsedDays(now: date(2026, 12, 17, 15), calendar: calendar), 4)
        // Прошлая неделя целиком.
        XCTAssertEqual(week.elapsedDays(now: date(2027, 1, 5), calendar: calendar), 7)
    }

    func testDurationFormat() {
        XCTAssertEqual(DurationFormat.string(45 * 60), "45 мин")
        XCTAssertEqual(DurationFormat.string(3 * 3600 + 20 * 60), "3 ч 20 мин")
        XCTAssertEqual(DurationFormat.string(5 * 3600), "5 ч")
        XCTAssertEqual(DurationFormat.string(50 * 3600), "2 дн 2 ч")
        XCTAssertEqual(DurationFormat.string(20), "меньше минуты")
    }

    func testSplit() {
        XCTAssertEqual(Ledger.split(100_000, parts: 2), [50_000, 50_000])
        XCTAssertEqual(Ledger.split(100, parts: 3), [34, 33, 33])
        XCTAssertEqual(Ledger.split(0, parts: 1), [0])
    }
}
