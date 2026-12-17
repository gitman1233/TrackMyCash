import SwiftUI
import UIKit

struct BatchEditorRequest: Identifiable {
    let id = UUID()
    let productId: Int64
    let batch: Batch?
}

/// Карточка товара: фото, итоги, поставки, продажи.
struct ProductDetailView: View {
    let productId: Int64

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var showEdit = false
    @State private var showDeleteConfirm = false
    @State private var batchEditor: BatchEditorRequest?
    @State private var saleRequest: SaleFormRequest?
    @State private var openedOrder: OrderRoute?
    @State private var photo: UIImage?
    @State private var errorMessage: String?

    var body: some View {
        if let summary = store.ledger.summaries[productId] {
            content(summary)
        } else {
            ContentUnavailableView("Товар удалён", systemImage: "trash")
        }
    }

    private func content(_ summary: ProductSummary) -> some View {
        List {
            Section {
                header(summary)
                Button {
                    saleRequest = SaleFormRequest(productId: productId)
                } label: {
                    Label("Зарегистрировать продажу", systemImage: "cart.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(summary.stock <= 0)
                if summary.stock <= 0 {
                    Text(summary.purchased > 0 ? "Всё продано — добавь новую поставку." : "Сначала добавь поставку.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Итоги за всё время") {
                ValueRow(title: "Остаток", value: "\(summary.stock) из \(summary.purchased) шт")
                ValueRow(title: "Продано", value: "\(summary.soldUnits) шт")
                ValueRow(title: "Выручка", value: store.money(summary.revenue))
                ValueRow(title: "Вложено (закуп + доставка)", value: store.money(summary.invested))
                ValueRow(title: "Доставка курьером", value: store.money(summary.courier))
                ValueRow(
                    title: "Чистыми (по деньгам)",
                    value: store.money(summary.cashNet),
                    tint: summary.cashNet >= 0 ? .green : .red
                )
                ValueRow(
                    title: "Прибыль с проданного",
                    value: store.money(summary.profitOnSold),
                    tint: summary.profitOnSold >= 0 ? .green : .red
                )
                if let batch = summary.latestBatch {
                    ValueRow(title: "Себестоимость 1 шт", value: store.money(Int64(batch.landedUnitCost.rounded())))
                }
                ValueRow(title: "Средний чек", value: store.money(summary.averageCheck))
            }

            Section {
                ForEach(Array(summary.batches.reversed())) { batchSummary in
                    Button {
                        batchEditor = BatchEditorRequest(productId: productId, batch: batchSummary.batch)
                    } label: {
                        BatchRow(summary: batchSummary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    batchEditor = BatchEditorRequest(productId: productId, batch: nil)
                } label: {
                    Label("Добавить поставку", systemImage: "plus.circle")
                }
            } header: {
                Text("Поставки")
            } footer: {
                Text("Продажи списываются с поставок по очереди: сначала со старой (FIFO).")
            }

            Section("Продажи") {
                if summary.items.isEmpty {
                    Text("Продаж пока нет")
                        .foregroundStyle(.secondary)
                }
                ForEach(summary.items) { info in
                    Button {
                        if let orderId = info.order.id { openedOrder = OrderRoute(id: orderId) }
                    } label: {
                        SaleRow(info: info)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(summary.product.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showEdit = true
                    } label: {
                        Label("Изменить товар", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Удалить товар", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            ProductFormView(editing: summary.product)
        }
        .sheet(item: $batchEditor) { request in
            BatchFormView(productId: request.productId, editing: request.batch)
        }
        .sheet(item: $saleRequest) { request in
            SaleFormView(initialProductId: request.productId, editingOrderId: nil)
        }
        .sheet(item: $openedOrder) { route in
            SaleDetailView(orderId: route.id)
        }
        .confirmationDialog("Удалить товар?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Удалить товар, поставки и продажи", role: .destructive) { deleteProduct() }
        } message: {
            Text("Все поставки и продажи этого товара тоже удалятся. Отменить нельзя.")
        }
        .errorAlert($errorMessage)
        .task(id: store.thumbnails[productId] != nil) {
            loadPhoto()
        }
    }

    private func header(_ summary: ProductSummary) -> some View {
        HStack(spacing: 14) {
            PhotoPickerMenu(
                hasPhoto: store.thumbnails[productId] != nil,
                onPick: { setPhoto($0) },
                onRemove: { removePhoto() }
            ) {
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let photo {
                            Image(uiImage: photo)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ProductThumb(productId: productId, size: 88)
                        }
                    }
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Image(systemName: "camera.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, .green)
                        .offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.product.name)
                    .font(.title3.weight(.semibold))
                Text(store.money(summary.product.salePrice))
                    .font(.headline)
                    .foregroundStyle(.green)
                if summary.product.pinned {
                    Label("В быстрой продаже", systemImage: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if !summary.product.note.isEmpty {
                    Text(summary.product.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func loadPhoto() {
        guard let data = (try? store.database.photo(productId: productId)) ?? nil else {
            photo = nil
            return
        }
        photo = UIImage(data: data)
    }

    private func setPhoto(_ image: UIImage) {
        guard let prepared = ImageProcessing.prepare(image) else { return }
        do {
            try store.database.setPhoto(productId: productId, image: prepared.image, thumbnail: prepared.thumbnail)
            photo = UIImage(data: prepared.image)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removePhoto() {
        do {
            try store.database.removePhoto(productId: productId)
            photo = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteProduct() {
        do {
            try store.database.deleteProduct(id: productId)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct BatchRow: View {
    let summary: BatchSummary
    @Environment(AppStore.self) private var store

    var body: some View {
        let batch = summary.batch
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Fmt.dateTime(batch.arrivedAt))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(batch.quantity) шт × \(store.money(batch.unitCost))")
                    .font(.subheadline)
                    .monospacedDigit()
            }
            Text("Доставка \(store.money(batch.deliveryCost)) · себестоимость 1 шт \(store.money(Int64(batch.landedUnitCost.rounded())))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let duration = summary.sellThrough {
                Label("Распродано в ноль за \(DurationFormat.string(duration))", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Text("Продано \(summary.sold) из \(batch.quantity) · осталось \(summary.remaining)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

struct SaleRow: View {
    let info: ItemInfo
    @Environment(AppStore.self) private var store

    var body: some View {
        let item = info.item
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(Fmt.shortDateTime(info.order.soldAt))
                    .font(.subheadline)
                Spacer()
                Text(store.money(item.netAmount))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .strikethrough(info.order.isCancelled)
            }
            HStack(spacing: 6) {
                Text("\(item.quantity) × \(store.money(item.unitPrice))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if item.hasDiscount {
                    Text("−\(Money.percentString(Money.percentOff(base: item.basePrice, price: item.unitPrice)))%")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                if info.courierShare > 0 {
                    Label(store.money(info.courierShare), systemImage: "box.truck")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if item.returnedQuantity > 0 {
                    Text("возврат \(item.returnedQuantity) шт")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                }
                if info.order.isCancelled {
                    Text("отменена")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
        }
        .opacity(info.order.isCancelled ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}
