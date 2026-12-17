import SwiftUI

struct ProductListView: View {
    @Environment(AppStore.self) private var store
    @State private var search = ""
    @State private var showAdd = false
    @State private var showSettings = false

    private var products: [ProductSummary] {
        let all = store.ledger.sortedProducts
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter { $0.product.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(products) { summary in
                    NavigationLink(value: ProductRoute(id: summary.id)) {
                        ProductRow(summary: summary)
                    }
                }
            }
            .overlay {
                if store.ledger.summaries.isEmpty {
                    ContentUnavailableView {
                        Label("Пока нет товаров", systemImage: "shippingbox")
                    } description: {
                        Text("Добавь первый товар и его поставку — дальше в карточке товара регистрируются продажи.")
                    } actions: {
                        Button("Добавить товар") { showAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Товары")
            .navigationDestination(for: ProductRoute.self) { route in
                ProductDetailView(productId: route.id)
            }
            .searchable(text: $search, prompt: "Поиск товара")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                ProductFormView(editing: nil)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}

struct ProductRow: View {
    let summary: ProductSummary
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(productId: summary.id)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(summary.product.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if summary.product.pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(store.money(summary.product.salePrice))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                stockLabel
                Text("выручка \(store.money(summary.revenue))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var stockLabel: some View {
        if summary.stock > 0 {
            Text("\(summary.stock) шт")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        } else if summary.stock < 0 {
            Text("\(summary.stock) шт")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
        } else if summary.purchased > 0 {
            Text("Продано")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
        } else {
            Text("Нет поставок")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
