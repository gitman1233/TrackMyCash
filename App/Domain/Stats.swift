import Foundation

/// Показатели одного товара за период.
struct ProductPeriodStats: Identifiable {
    let productId: Int64
    let name: String
    var days: Int
    var salesGross: Int64 = 0
    var refunds: Int64 = 0
    var units: Int = 0
    /// Сколько раз товар продавался (позиций в заказах).
    var lines: Int = 0
    var courier: Int64 = 0
    var cogs: Int64 = 0

    var id: Int64 { productId }
    var revenue: Int64 { salesGross - refunds }
    var averagePerDay: Int64 { revenue / Int64(max(days, 1)) }
    var averageCheck: Int64 { lines > 0 ? salesGross / Int64(lines) : 0 }
}

/// Поставка, распроданная в ноль внутри периода.
struct SoldOutEntry: Identifiable {
    let batchId: Int64
    let productId: Int64
    let productName: String
    let quantity: Int
    let arrivedAt: Date
    let soldOutAt: Date

    var id: Int64 { batchId }
    var duration: TimeInterval { max(0, soldOutAt.timeIntervalSince(arrivedAt)) }
}

enum ChartBucket {
    case hour
    case day
    case week
    case month

    var component: Calendar.Component {
        switch self {
        case .hour: return .hour
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }

    static func forRange(_ range: DateRange, calendar: Calendar) -> ChartBucket {
        let days = calendar.dateComponents([.day], from: range.start, to: range.end).day ?? 0
        if days <= 1 { return .hour }
        if days <= 62 { return .day }
        if days <= 366 { return .week }
        return .month
    }
}

struct ChartPoint: Identifiable {
    let date: Date
    var revenue: Int64 = 0
    var expenses: Int64 = 0

    var id: Date { date }
    var net: Int64 { revenue - expenses }
}

/// Итоги за период. Чистый доход считается по деньгам: выручка − всё потраченное за период.
struct PeriodStats {
    var range: DateRange
    var days: Int
    var bucket: ChartBucket = .day
    /// Продажи периода без учёта возвратов.
    var salesGross: Int64 = 0
    /// Возвраты, оформленные в периоде.
    var refunds: Int64 = 0
    /// Закуп товара (поставки, поступившие в периоде).
    var purchase: Int64 = 0
    /// Доставка при закупе.
    var inboundDelivery: Int64 = 0
    /// Доставка курьером за свой счёт.
    var courier: Int64 = 0
    /// Себестоимость проданных в периоде штук.
    var cogs: Int64 = 0
    var orderCount: Int = 0
    var unitsSold: Int = 0
    var products: [ProductPeriodStats] = []
    var soldOut: [SoldOutEntry] = []
    var chart: [ChartPoint] = []

    var revenue: Int64 { salesGross - refunds }
    var expenses: Int64 { purchase + inboundDelivery + courier }
    var netIncome: Int64 { revenue - expenses }
    var profitOnSold: Int64 { revenue - cogs - courier }
    var averagePerDay: Int64 { revenue / Int64(max(days, 1)) }
    var averageCheck: Int64 { orderCount > 0 ? salesGross / Int64(orderCount) : 0 }
}

enum StatsEngine {
    static func compute(ledger: Ledger, range: DateRange, now: Date = Date(), calendar: Calendar) -> PeriodStats {
        let days = range.elapsedDays(now: now, calendar: calendar)
        var stats = PeriodStats(range: range, days: days)
        let bucket = ChartBucket.forRange(range, calendar: calendar)
        stats.bucket = bucket

        // Пустые столбики на каждый день/час/неделю периода.
        func bucketStart(_ date: Date) -> Date {
            calendar.dateInterval(of: bucket.component, for: date)?.start ?? date
        }
        var points: [ChartPoint] = []
        var pointIndex: [Date: Int] = [:]
        var cursor = range.start
        var guardCounter = 0
        while cursor < range.end && guardCounter < 3000 {
            let start = bucketStart(cursor)
            if pointIndex[start] == nil {
                pointIndex[start] = points.count
                points.append(ChartPoint(date: start))
            }
            guard let next = calendar.date(byAdding: bucket.component, value: 1, to: start), next > cursor else { break }
            cursor = next
            guardCounter += 1
        }
        func addRevenue(_ date: Date, _ amount: Int64) {
            if let index = pointIndex[bucketStart(date)] { points[index].revenue += amount }
        }
        func addExpense(_ date: Date, _ amount: Int64) {
            if let index = pointIndex[bucketStart(date)] { points[index].expenses += amount }
        }

        var perProduct: [Int64: ProductPeriodStats] = [:]
        func productStats(_ id: Int64) -> ProductPeriodStats {
            perProduct[id] ?? ProductPeriodStats(productId: id, name: ledger.product(id)?.name ?? "—", days: days)
        }

        var orderIds = Set<Int64>()
        for info in ledger.itemInfos where !info.order.isCancelled {
            let item = info.item
            if range.contains(info.order.soldAt) {
                stats.salesGross += item.grossAmount
                stats.unitsSold += item.effectiveQuantity
                stats.cogs += info.cost
                if let orderId = info.order.id { orderIds.insert(orderId) }
                var p = productStats(item.productId)
                p.salesGross += item.grossAmount
                p.units += item.effectiveQuantity
                p.lines += 1
                p.courier += info.courierShare
                p.cogs += info.cost
                perProduct[item.productId] = p
                addRevenue(info.order.soldAt, item.grossAmount)
            }
            if item.refundAmount != 0, let returnedAt = item.returnedAt, range.contains(returnedAt) {
                stats.refunds += item.refundAmount
                var p = productStats(item.productId)
                p.refunds += item.refundAmount
                perProduct[item.productId] = p
                addRevenue(returnedAt, -item.refundAmount)
            }
        }
        stats.orderCount = orderIds.count

        for order in ledger.data.orders where !order.isCancelled && range.contains(order.soldAt) {
            stats.courier += order.courierCost
            addExpense(order.soldAt, order.courierCost)
        }

        for batch in ledger.data.batches where range.contains(batch.arrivedAt) {
            stats.purchase += Int64(batch.quantity) * batch.unitCost
            stats.inboundDelivery += batch.deliveryCost
            addExpense(batch.arrivedAt, batch.totalCost)
        }

        var soldOut: [SoldOutEntry] = []
        for summary in ledger.summaries.values {
            for batchSummary in summary.batches {
                guard batchSummary.isSoldOut, let soldOutAt = batchSummary.soldOutAt, range.contains(soldOutAt) else { continue }
                soldOut.append(SoldOutEntry(
                    batchId: batchSummary.id,
                    productId: summary.id,
                    productName: summary.product.name,
                    quantity: batchSummary.batch.quantity,
                    arrivedAt: batchSummary.batch.arrivedAt,
                    soldOutAt: soldOutAt
                ))
            }
        }

        stats.soldOut = soldOut.sorted { $0.soldOutAt > $1.soldOutAt }
        stats.products = perProduct.values.sorted { $0.revenue > $1.revenue }
        stats.chart = points
        return stats
    }
}
