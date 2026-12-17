import Foundation
import Observation

enum AppTab: Hashable {
    case products
    case stats
}

struct ProductRoute: Hashable {
    let id: Int64
}

struct SaleFormRequest: Identifiable {
    let id = UUID()
    var productId: Int64?
}

struct OrderRoute: Identifiable {
    let id: Int64
}

/// Навигация и обработка ссылок trackmycash://sale из островка.
@Observable
final class Router {
    var tab: AppTab = .products
    var saleRequest: SaleFormRequest?

    func handle(_ url: URL) {
        guard url.scheme == "trackmycash" else { return }
        guard url.host() == "sale" else { return }
        let rawValue: String? = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "product" })?
            .value
        let productId: Int64? = rawValue.flatMap { Int64($0) }
        tab = .products
        saleRequest = SaleFormRequest(productId: productId)
    }
}
