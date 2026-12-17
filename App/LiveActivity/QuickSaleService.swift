import ActivityKit
import Foundation

/// Быстрая продажа в Dynamic Island: запуск, обновление и скрытие Live Activity.
/// Всё выполняется в процессе приложения (интенты кнопок — LiveActivityIntent),
/// поэтому виджету не нужен доступ к базе.
enum QuickSaleService {
    typealias State = QuickSaleAttributes.ContentState
    typealias LastSale = QuickSaleAttributes.LastSale

    enum LastSaleUpdate {
        case keep
        case clear
        case set(LastSale)
    }

    static var runningActivities: [Activity<QuickSaleAttributes>] {
        Activity<QuickSaleAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
    }

    static var isRunning: Bool { !runningActivities.isEmpty }

    /// Action Button: показать или скрыть островок.
    static func toggle() async throws {
        if isRunning {
            await endAll()
        } else {
            try start()
        }
    }

    static func start() throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw AppError.message("Live Activities выключены. Включи: Настройки → TrackMyCash → Live Activities.")
        }
        let state = try makeState(lastSale: nil)
        _ = try Activity<QuickSaleAttributes>.request(
            attributes: QuickSaleAttributes(),
            content: ActivityContent(state: state, staleDate: nil),
            pushType: nil
        )
    }

    static func endAll() async {
        for activity in Activity<QuickSaleAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Кнопка товара в островке: продать 1 шт по полной цене.
    static func recordSale(productId: Int64) async throws {
        let symbol = AppSettings.currencySymbol
        let last: LastSale
        if let result = try AppDatabase.shared.recordQuickSale(productId: productId) {
            last = LastSale(
                orderId: result.orderId,
                text: "\(result.productName) — \(Money.format(result.amount, symbol: symbol))"
            )
        } else {
            last = LastSale(orderId: nil, text: "Нет в наличии")
        }
        await refresh(.set(last))
    }

    /// Кнопка «Отменить» в островке: удалить только что созданную быструю продажу.
    static func undo(orderId: Int64) async throws {
        try AppDatabase.shared.deleteOrder(id: orderId)
        await refresh(.clear)
    }

    static func refresh(_ update: LastSaleUpdate = .keep) async {
        for activity in runningActivities {
            let lastSale: LastSale?
            switch update {
            case .keep: lastSale = activity.content.state.lastSale
            case .clear: lastSale = nil
            case .set(let value): lastSale = value
            }
            guard let state = try? makeState(lastSale: lastSale) else { continue }
            await activity.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    private static var pendingRefresh: Task<Void, Never>?

    /// Данные в приложении изменились — обновить островок (с небольшой задержкой, чтобы не дёргать часто).
    static func scheduleRefresh() {
        guard isRunning else { return }
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await refresh(.keep)
        }
    }

    static func makeState(lastSale: LastSale?) throws -> State {
        let ledger = Ledger(data: try AppDatabase.shared.fetchData())
        let symbol = AppSettings.currencySymbol
        let calendar = TrackerCalendar.calendar
        let now = Date()
        let today = PeriodSelection(kind: .day, anchor: now).range(in: calendar)
        let stats = StatsEngine.compute(ledger: ledger, range: today, now: now, calendar: calendar)

        let products = ledger.quickSaleCandidates(limit: 4, now: now).map { summary in
            QuickSaleAttributes.QuickProduct(
                id: summary.id,
                name: String(summary.product.name.prefix(22)),
                priceText: Money.format(summary.product.salePrice, symbol: symbol),
                stock: summary.stock
            )
        }

        // Если продажу уже отменили или удалили в приложении — не показываем её.
        var last = lastSale
        if let orderId = last?.orderId, ledger.order(orderId)?.isCancelled != false {
            last = nil
        }

        return State(
            products: products,
            todayRevenueText: Money.format(stats.revenue, symbol: symbol),
            compactText: Money.short(stats.revenue, symbol: ""),
            todayCount: stats.orderCount,
            lastSale: last,
            updatedAt: now
        )
    }
}
