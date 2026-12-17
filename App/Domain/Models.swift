import Foundation

// Все денежные суммы хранятся целыми числами в минимальных единицах (копейки/тиыны): 15 000 ₸ = 1_500_000.

/// Товар.
struct Product: Codable, Identifiable, Hashable {
    var id: Int64?
    var name: String
    /// Базовая цена продажи за 1 шт.
    var salePrice: Int64
    var note: String = ""
    /// Показывать в быстрой продаже (Dynamic Island) в первую очередь.
    var pinned: Bool = false
    var createdAt: Date = Date()
}

/// Поставка (партия) товара. У одного товара может быть много поставок с разной ценой.
struct Batch: Codable, Identifiable, Hashable {
    var id: Int64?
    var productId: Int64
    var quantity: Int
    /// Закупочная цена за 1 шт.
    var unitCost: Int64
    /// Доставка при закупе — одна сумма на всю поставку.
    var deliveryCost: Int64 = 0
    var arrivedAt: Date = Date()
    var note: String = ""

    /// Закуп + доставка за всю поставку.
    var totalCost: Int64 { Int64(quantity) * unitCost + deliveryCost }

    /// Себестоимость 1 шт с учётом доставки (доставка делится поровну на штуку).
    var landedUnitCost: Double {
        guard quantity > 0 else { return Double(unitCost) }
        return Double(unitCost) + Double(deliveryCost) / Double(quantity)
    }

    /// Себестоимость `units` штук из этой поставки.
    func cost(ofUnits units: Int) -> Int64 {
        guard quantity > 0 else { return Int64(units) * unitCost }
        return Int64(units) * unitCost + (deliveryCost * Int64(units)) / Int64(quantity)
    }
}

/// Заказ (продажа). В одном заказе может быть несколько товаров.
struct SaleOrder: Codable, Identifiable, Hashable {
    var id: Int64?
    var soldAt: Date = Date()
    /// Доставка курьером за мой счёт. Делится поровну между позициями заказа.
    var courierCost: Int64 = 0
    var note: String = ""
    /// Если задано — продажа отменена и не учитывается.
    var cancelledAt: Date? = nil

    var isCancelled: Bool { cancelledAt != nil }
}

enum DiscountKind: Int, CaseIterable, Identifiable {
    case none = 0
    case percent = 1
    case fixedPrice = 2

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .none: return "Без скидки"
        case .percent: return "Скидка %"
        case .fixedPrice: return "Своя цена"
        }
    }
}

/// Позиция заказа: один товар × количество. Скидка — на единицу товара.
struct SaleItem: Codable, Identifiable, Hashable {
    var id: Int64?
    var orderId: Int64
    var productId: Int64
    var quantity: Int
    /// Цена товара на момент продажи (без скидки).
    var basePrice: Int64
    /// Значение `DiscountKind.rawValue`.
    var discountKind: Int = 0
    var discountPercent: Double = 0
    /// Фактическая цена за 1 шт после скидки.
    var unitPrice: Int64
    var returnedQuantity: Int = 0
    var refundAmount: Int64 = 0
    var returnedAt: Date? = nil

    var kind: DiscountKind { DiscountKind(rawValue: discountKind) ?? .none }
    /// Сколько штук реально ушло покупателю (без возвращённых).
    var effectiveQuantity: Int { max(0, quantity - returnedQuantity) }
    /// Сумма продажи без учёта возврата.
    var grossAmount: Int64 { unitPrice * Int64(quantity) }
    /// Сумма продажи за вычетом возврата.
    var netAmount: Int64 { grossAmount - refundAmount }
    var hasDiscount: Bool { unitPrice < basePrice }
}

/// Фото товара (хранится в той же базе SQLite, чтобы резервная копия была одним файлом).
struct ProductPhoto: Codable, Hashable {
    var productId: Int64
    var image: Data
    var thumbnail: Data
}

/// Все данные из базы, из которых строится учёт.
struct LedgerData: Equatable {
    var products: [Product] = []
    var batches: [Batch] = []
    var orders: [SaleOrder] = []
    var items: [SaleItem] = []

    static let empty = LedgerData()
}

enum AppError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
