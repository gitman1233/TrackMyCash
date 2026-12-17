import SwiftUI

@main
struct TrackMyCashApp: App {
    @State private var store = AppStore()
    @State private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .environment(\.locale, TrackerCalendar.locale)
                .tint(.green)
                .onOpenURL { url in
                    router.handle(url)
                }
        }
    }
}

struct RootView: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            ProductListView()
                .tabItem { Label("Товары", systemImage: "shippingbox") }
                .tag(AppTab.products)
            StatsView()
                .tabItem { Label("Статистика", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.stats)
        }
        .sheet(item: $router.saleRequest) { request in
            SaleFormView(initialProductId: request.productId, editingOrderId: nil)
        }
    }
}
