import Foundation

/// Сколько штук позиции списано с конкретной поставки.
struct BatchAllocation: Hashable {
    var batchId: Int64
    var quantity: Int
}

/// Позиция продажи + рассчитанные данные (FIFO-списание, доля курьера, себестоимость).
struct ItemInfo: Identifiable {
    let item: SaleItem
    let order: SaleOrder
    var allocations: [BatchAllocation] = []
    /// Штук, на которые не хватило поставок (продали больше, чем завезли).
    var unallocated: Int = 0
    /// Доля доставки курьером (сумма заказа делится поровну между позициями).
    var courierShare: Int64 = 0
    /// Себестоимость реально проданных штук (закуп + доля доставки при закупе).
    var cost: Int64 = 0

    var id: Int64 { item.id ?? -1 }
}

/// Поставка + насколько она распродана.
struct BatchSummary: Identifiable {
    let batch: Batch
    var sold: Int = 0
    /// Когда продана последняя штука поставки.
    var soldOutAt: Date? = nil
    /// Выручка с проданных штук этой поставки.
    var revenue: Int64 = 0
    /// Доля доставки курьером, пришедшаяся на эту поставку.
    var courierShare: Int64 = 0

    var id: Int64 { batch.id ?? -1 }
    var remaining: Int { batch.quantity - sold }
    var isSoldOut: Bool { batch.quantity > 0 && remaining <= 0 }

    /// За сколько распродана поставка — от поступления до последней продажи.
    var sellThrough: TimeInterval? {
        guard isSoldOut, let soldOutAt else { return nil }
        return max(0, soldOutAt.timeIntervalSince(batch.arrivedAt))
    }
}

/// Итоги по товару за всё время.
struct ProductSummary: Identifiable {
    let product: Product
    /// От старых к новым.
    var batches: [BatchSummary] = []
    /// От новых к старым, включая отменённые.
    var items: [ItemInfo] = []

    var id: Int64 { product.id ?? -1 }

    var activeItems: [ItemInfo] { items.filter { !$0.order.isCancelled } }
    var purchased: Int { batches.reduce(0) { $0 + $1.batch.quantity } }
    var soldUnits: Int { activeItems.reduce(0) { $0 + $1.item.effectiveQuantity } }
    var stock: Int { purchased - soldUnits }
    var revenue: Int64 { activeItems.reduce(Int64(0)) { $0 + $1.item.netAmount } }
    /// Закуп + доставка при закупе по всем поставкам.
    var invested: Int64 { batches.reduce(Int64(0)) { $0 + $1.batch.totalCost } }
    var courier: Int64 { activeItems.reduce(Int64(0)) { $0 + $1.courierShare } }
    var cogs: Int64 { activeItems.reduce(Int64(0)) { $0 + $1.cost } }
    /// По деньгам: выручка − всё вложенное − курьер.
    var cashNet: Int64 { revenue - invested - courier }
    /// С проданных штук: выручка − их себестоимость − курьер.
    var profitOnSold: Int64 { revenue - cogs - courier }

    var averageCheck: Int64 {
        let active = activeItems
        guard !active.isEmpty else { return 0 }
        return active.reduce(Int64(0)) { $0 + $1.item.grossAmount } / Int64(active.count)
    }

    var latestBatch: Batch? { batches.last?.batch }
}

/// Учёт: собирает из сырых данных остатки, FIFO-списание по поставкам, доли курьера.
struct Ledger {
    let data: LedgerData
    private(set) var summaries: [Int64: ProductSummary] = [:]
    private(set) var itemInfos: [ItemInfo] = []
    private(set) var ordersById: [Int64: SaleOrder] = [:]
    private(set) var itemsByOrder: [Int64: [SaleItem]] = [:]

    init(data: LedgerData) {
        self.data = data

        var orders: [Int64: SaleOrder] = [:]
        for order in data.orders {
            if let id = order.id { orders[id] = order }
        }

        var byOrder: [Int64: [SaleItem]] = [:]
        for item in data.items {
            byOrder[item.orderId, default: []].append(item)
        }
        for key in Array(byOrder.keys) {
            byOrder[key]?.sort { ($0.id ?? 0) < ($1.id ?? 0) }
        }

        // Доставка курьером делится поровну между позициями заказа.
        var courierShares: [Int64: Int64] = [:]
        for (orderId, items) in byOrder {
            guard let order = orders[orderId] else { continue }
            let shares = Ledger.split(order.courierCost, parts: items.count)
            for (index, item) in items.enumerated() {
                if let id = item.id { courierShares[id] = shares[index] }
            }
        }

        let batchesByProduct = Dictionary(grouping: data.batches, by: \.productId)
        let itemsByProduct = Dictionary(grouping: data.items, by: \.productId)

        var summaries: [Int64: ProductSummary] = [:]
        var allInfos: [ItemInfo] = []

        for product in data.products {
            guard let productId = product.id else { continue }

            var batchSummaries = (batchesByProduct[productId] ?? [])
                .sorted { ($0.arrivedAt, $0.id ?? 0) < ($1.arrivedAt, $1.id ?? 0) }
                .map { BatchSummary(batch: $0) }

            var infos: [ItemInfo] = []
            for item in itemsByProduct[productId] ?? [] {
                guard let order = orders[item.orderId] else { continue }
                var info = ItemInfo(item: item, order: order)
                if let id = item.id { info.courierShare = courierShares[id] ?? 0 }
                infos.append(info)
            }

            // FIFO: продажи по времени списываются с самой старой поставки, где ещё есть остаток.
            let chronological = infos.indices
                .filter { !infos[$0].order.isCancelled }
                .sorted { a, b in
                    (infos[a].order.soldAt, infos[a].item.id ?? 0) < (infos[b].order.soldAt, infos[b].item.id ?? 0)
                }
            var remaining = batchSummaries.map { $0.batch.quantity }

            for index in chronological {
                let item = infos[index].item
                let effective = item.effectiveQuantity
                var need = effective
                var allocations: [BatchAllocation] = []
                var cost: Int64 = 0
                while need > 0, let b = remaining.firstIndex(where: { $0 > 0 }) {
                    let take = min(need, remaining[b])
                    remaining[b] -= take
                    need -= take
                    let batch = batchSummaries[b].batch
                    allocations.append(BatchAllocation(batchId: batch.id ?? -1, quantity: take))
                    cost += batch.cost(ofUnits: take)
                    batchSummaries[b].sold += take
                    batchSummaries[b].revenue += item.netAmount * Int64(take) / Int64(effective)
                    batchSummaries[b].courierShare += infos[index].courierShare * Int64(take) / Int64(effective)
                    if remaining[b] == 0 {
                        batchSummaries[b].soldOutAt = infos[index].order.soldAt
                    }
                }
                infos[index].allocations = allocations
                infos[index].unallocated = need
                infos[index].cost = cost
            }

            infos.sort { ($0.order.soldAt, $0.item.id ?? 0) > ($1.order.soldAt, $1.item.id ?? 0) }

            var summary = ProductSummary(product: product)
            summary.batches = batchSummaries
            summary.items = infos
            summaries[productId] = summary
            allInfos.append(contentsOf: infos)
        }

        self.summaries = summaries
        self.itemInfos = allInfos
        self.ordersById = orders
        self.itemsByOrder = byOrder
    }

    /// Делит сумму на `parts` равных частей; остаток копеек отдаётся первым частям.
    static func split(_ amount: Int64, parts: Int) -> [Int64] {
        guard parts > 0 else { return [] }
        let count = Int64(parts)
        let base = amount / count
        let remainder = amount - base * count
        return (0..<parts).map { Int64($0) < remainder ? base + 1 : base }
    }

    // MARK: - Доступ

    var sortedProducts: [ProductSummary] {
        summaries.values.sorted {
            $0.product.name.localizedCaseInsensitiveCompare($1.product.name) == .orderedAscending
        }
    }

    func product(_ id: Int64) -> Product? { summaries[id]?.product }

    func order(_ id: Int64) -> SaleOrder? { ordersById[id] }

    func items(inOrder id: Int64) -> [SaleItem] { itemsByOrder[id] ?? [] }

    /// Товары для быстрой продажи в островке: сначала закреплённые, потом самые продаваемые за 30 дней.
    func quickSaleCandidates(limit: Int, now: Date = Date()) -> [ProductSummary] {
        let monthAgo = now.addingTimeInterval(-30 * 86_400)
        let inStock = summaries.values.filter { $0.stock > 0 }

        func byName(_ a: ProductSummary, _ b: ProductSummary) -> Bool {
            a.product.name.localizedCaseInsensitiveCompare(b.product.name) == .orderedAscending
        }
        func recentUnits(_ summary: ProductSummary) -> Int {
            summary.activeItems
                .filter { $0.order.soldAt >= monthAgo }
                .reduce(0) { $0 + $1.item.effectiveQuantity }
        }

        let pinned = inStock.filter { $0.product.pinned }.sorted(by: byName)
        let others = inStock.filter { !$0.product.pinned }.sorted { a, b in
            let ra = recentUnits(a)
            let rb = recentUnits(b)
            if ra != rb { return ra > rb }
            return byName(a, b)
        }
        return Array((pinned + others).prefix(limit))
    }
}
