import ActivityKit
import Foundation

/// Данные Live Activity «Быстрая продажа». Приложение присылает сюда уже готовые строки,
/// поэтому виджету не нужен доступ к базе данных.
struct QuickSaleAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var products: [QuickProduct]
        var todayRevenueText: String
        var compactText: String
        var todayCount: Int
        var lastSale: LastSale?
        var updatedAt: Date
    }

    struct QuickProduct: Codable, Hashable, Identifiable {
        var id: Int64
        var name: String
        var priceText: String
        var stock: Int
    }

    struct LastSale: Codable, Hashable {
        /// nil — продажа не прошла (например, товара нет в наличии).
        var orderId: Int64?
        var text: String
    }
}
