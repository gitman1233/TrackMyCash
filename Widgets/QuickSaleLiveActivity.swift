import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TrackMyCashWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuickSaleLiveActivity()
    }
}

/// Быстрая продажа: в островке (долгое нажатие раскрывает кнопки) и на экране блокировки.
struct QuickSaleLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: QuickSaleAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Быстрая продажа", systemImage: "cart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.green)
                    Spacer()
                    Text("Сегодня \(context.state.todayRevenueText)")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.7))
                }
                QuickSalePanel(state: context.state)
            }
            .padding(14)
            .activityBackgroundTint(Color.black.opacity(0.85))
            .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Продажа", systemImage: "cart.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.green)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("Сегодня \(context.state.todayRevenueText)")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    QuickSalePanel(state: context.state)
                }
            } compactLeading: {
                Image(systemName: "cart.fill")
                    .foregroundStyle(Color.green)
            } compactTrailing: {
                Text(context.state.compactText)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.green)
            } minimal: {
                Image(systemName: "cart.fill")
                    .foregroundStyle(Color.green)
            }
            .keylineTint(Color.green)
        }
    }
}

struct QuickSalePanel: View {
    let state: QuickSaleAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let last = state.lastSale {
                lastSaleRow(last)
            }

            if state.products.isEmpty {
                Text("Нет товаров в наличии")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.7))
            } else {
                productGrid
            }

            HStack {
                Link(destination: URL(string: "trackmycash://sale")!) {
                    Label("Другой товар / со скидкой", systemImage: "square.and.pencil")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.85))
                }
                Spacer()
                Button(intent: CloseQuickSaleIntent()) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Color.white)
    }

    private func lastSaleRow(_ last: QuickSaleAttributes.LastSale) -> some View {
        HStack(spacing: 6) {
            Image(systemName: last.orderId == nil ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(last.orderId == nil ? Color.orange : Color.green)
            Text(last.text)
                .font(.caption)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let orderId = last.orderId {
                Button(intent: UndoQuickSaleIntent(orderId: orderId)) {
                    Text("Отменить")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.orange)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var productGrid: some View {
        let products = state.products
        let rowStarts = Array(stride(from: 0, to: products.count, by: 2))
        return VStack(spacing: 6) {
            ForEach(rowStarts, id: \.self) { index in
                HStack(spacing: 6) {
                    ProductSaleButton(product: products[index])
                    if index + 1 < products.count {
                        ProductSaleButton(product: products[index + 1])
                    } else {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
        }
    }
}

struct ProductSaleButton: View {
    let product: QuickSaleAttributes.QuickProduct

    var body: some View {
        Button(intent: RecordQuickSaleIntent(productId: product.id)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(product.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text("\(product.priceText) · \(product.stock) шт")
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.green.opacity(0.28), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
