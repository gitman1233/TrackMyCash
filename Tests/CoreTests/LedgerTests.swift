import XCTest
@testable import TrackMyCashCore

/// Сценарий:
/// - Товар A, цена 15 000. Поставка 1: 2 шт × 5 000 + доставка 1 000 (t0).
///   Поставка 2: 3 шт × 6 000, без доставки (t0 + 1 день).
/// - Товар B, цена 2 000. Поставка: 5 шт × 1 000 (за день до t0).
/// - Заказ 1 (t0 + 1 ч): A×1 и B×1, курьер 1 000 → по 500 на позицию.
/// - Заказ 2 (t0 + 3 ч): A×2 → последняя штука поставки 1 и первая штука поставки 2.
final class LedgerTests: XCTestCase {
    let calendar = TrackerCalendar.calendar
    var t0: Date!

    override func setUp() {
        super.setUp()
        t0 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 10))!
    }

    func hours(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }

    func makeData(order2ReturnedOne: Bool = false, cancelOrder1: Bool = false) -> LedgerData {
        let a = Product(id: 1, name: "A", salePrice: 1_500_000)
        let b = Product(id: 2, name: "B", salePrice: 200_000)
        let batches = [
            Batch(id: 1, productId: 1, quantity: 2, unitCost: 500_000, deliveryCost: 100_000, arrivedAt: t0),
            Batch(id: 2, productId: 1, quantity: 3, unitCost: 600_000, deliveryCost: 0, arrivedAt: hours(24)),
            Batch(id: 3, productId: 2, quantity: 5, unitCost: 100_000, deliveryCost: 0, arrivedAt: hours(-24)),
        ]
        let orders = [
            SaleOrder(id: 1, soldAt: hours(1), courierCost: 100_000, cancelledAt: cancelOrder1 ? hours(2) : nil),
            SaleOrder(id: 2, soldAt: hours(3)),
        ]
        var item3 = SaleItem(id: 3, orderId: 2, productId: 1, quantity: 2, basePrice: 1_500_000, unitPrice: 1_500_000)
        if order2ReturnedOne {
            item3.returnedQuantity = 1
            item3.refundAmount = 1_500_000
            item3.returnedAt = hours(5)
        }
        let items = [
            SaleItem(id: 1, orderId: 1, productId: 1, quantity: 1, basePrice: 1_500_000, unitPrice: 1_500_000),
            SaleItem(id: 2, orderId: 1, productId: 2, quantity: 1, basePrice: 200_000, unitPrice: 200_000),
            item3,
        ]
        return LedgerData(products: [a, b], batches: batches, orders: orders, items: items)
    }

    func testFifoAndSellThrough() {
        let ledger = Ledger(data: makeData())
        let a = ledger.summaries[1]!

        XCTAssertEqual(a.purchased, 5)
        XCTAssertEqual(a.soldUnits, 3)
        XCTAssertEqual(a.stock, 2)

        // Поставка 1 закончилась на заказе 2 — через 3 часа после поступления.
        let batch1 = a.batches[0]
        XCTAssertTrue(batch1.isSoldOut)
        XCTAssertEqual(batch1.soldOutAt, hours(3))
        XCTAssertEqual(batch1.sellThrough, 3 * 3600)
        XCTAssertEqual(a.batches[1].sold, 1)
        XCTAssertFalse(a.batches[1].isSoldOut)

        // Себестоимость заказа 2: 1 шт из поставки 1 (5 000 + 500 доставки) + 1 шт из поставки 2 (6 000).
        let order2Item = a.items.first { $0.item.id == 3 }!
        XCTAssertEqual(order2Item.cost, 550_000 + 600_000)
        XCTAssertEqual(order2Item.allocations, [
            BatchAllocation(batchId: 1, quantity: 1),
            BatchAllocation(batchId: 2, quantity: 1),
        ])

        // Курьер 1 000 делится поровну между двумя позициями заказа 1.
        let order1ItemA = a.items.first { $0.item.id == 1 }!
        XCTAssertEqual(order1ItemA.courierShare, 50_000)
        XCTAssertEqual(ledger.summaries[2]!.courier, 50_000)
    }

    func testPeriodStatsCashNet() {
        let ledger = Ledger(data: makeData())
        // День t0: поставка 1 поступила, оба заказа прошли; поставка 2 — уже на следующий день.
        let range = PeriodSelection(kind: .day, anchor: t0).range(in: calendar)
        let stats = StatsEngine.compute(ledger: ledger, range: range, now: hours(30), calendar: calendar)

        XCTAssertEqual(stats.salesGross, 1_500_000 + 200_000 + 3_000_000)
        XCTAssertEqual(stats.revenue, 4_700_000)
        XCTAssertEqual(stats.purchase, 1_000_000)
        XCTAssertEqual(stats.inboundDelivery, 100_000)
        XCTAssertEqual(stats.courier, 100_000)
        // Чистый доход по деньгам: 47 000 − 10 000 − 1 000 − 1 000.
        XCTAssertEqual(stats.netIncome, 3_500_000)
        XCTAssertEqual(stats.orderCount, 2)
        XCTAssertEqual(stats.unitsSold, 4)
        XCTAssertEqual(stats.averageCheck, 2_350_000)
        XCTAssertEqual(stats.soldOut.map(\.batchId), [1])

        let productA = stats.products.first { $0.productId == 1 }!
        XCTAssertEqual(productA.revenue, 4_500_000)
        XCTAssertEqual(productA.lines, 2)
        XCTAssertEqual(productA.averageCheck, 2_250_000)
        XCTAssertEqual(productA.averagePerDay, 4_500_000)

        // Сумма по графику совпадает с итогами.
        XCTAssertEqual(stats.chart.reduce(Int64(0)) { $0 + $1.revenue }, stats.revenue)
        XCTAssertEqual(stats.chart.reduce(Int64(0)) { $0 + $1.expenses }, stats.expenses)
    }

    func testReturnRestoresStockAndReducesRevenue() {
        let ledger = Ledger(data: makeData(order2ReturnedOne: true))
        let a = ledger.summaries[1]!
        XCTAssertEqual(a.stock, 3)
        XCTAssertEqual(a.batches[1].sold, 0)
        XCTAssertEqual(a.revenue, 1_500_000 + 3_000_000 - 1_500_000)

        let range = PeriodSelection(kind: .day, anchor: t0).range(in: calendar)
        let stats = StatsEngine.compute(ledger: ledger, range: range, now: hours(30), calendar: calendar)
        XCTAssertEqual(stats.refunds, 1_500_000)
        XCTAssertEqual(stats.revenue, 4_700_000 - 1_500_000)
    }

    func testCancelledOrderIsIgnored() {
        let ledger = Ledger(data: makeData(cancelOrder1: true))
        let a = ledger.summaries[1]!
        XCTAssertEqual(a.soldUnits, 2)
        XCTAssertEqual(a.batches[0].soldOutAt, hours(3))
        XCTAssertEqual(a.batches[1].sold, 0)

        let range = PeriodSelection(kind: .day, anchor: t0).range(in: calendar)
        let stats = StatsEngine.compute(ledger: ledger, range: range, now: hours(30), calendar: calendar)
        XCTAssertEqual(stats.courier, 0)
        XCTAssertEqual(stats.orderCount, 1)
        XCTAssertEqual(stats.revenue, 3_000_000)
    }

    func testQuickSaleCandidates() {
        var data = makeData()
        data.products[1].pinned = true
        let ledger = Ledger(data: data)
        let candidates = ledger.quickSaleCandidates(limit: 4, now: hours(10))
        XCTAssertEqual(candidates.map(\.id), [2, 1])
    }

    func testCSV() {
        let csv = CSVExporter.salesCSV(ledger: Ledger(data: makeData()))
        let rows = csv.split(separator: "\n")
        XCTAssertEqual(rows.count, 4)
        XCTAssertTrue(rows[1].contains("\"A\""))
    }
}
