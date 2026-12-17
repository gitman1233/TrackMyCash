import SwiftUI
import UIKit

/// Новый товар (с первой поставкой и фото) или редактирование существующего.
struct ProductFormView: View {
    let editing: Product?

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var priceText = ""
    @State private var pinned = false
    @State private var note = ""
    @State private var addBatch = true
    @State private var quantityText = ""
    @State private var unitCostText = ""
    @State private var deliveryText = ""
    @State private var arrivedAt = Date()
    @State private var pickedImage: UIImage?
    @State private var errorMessage: String?
    @State private var loaded = false

    private var isEditing: Bool { editing != nil }

    var body: some View {
        NavigationStack {
            Form {
                if !isEditing {
                    Section {
                        HStack {
                            Spacer()
                            PhotoPickerMenu(
                                hasPhoto: pickedImage != nil,
                                onPick: { pickedImage = $0 },
                                onRemove: { pickedImage = nil }
                            ) {
                                photoPreview
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Товар") {
                    TextField("Название", text: $name)
                    MoneyField(title: "Цена продажи", text: $priceText)
                    Toggle("Закрепить в быстрой продаже", isOn: $pinned)
                }

                Section("Заметка") {
                    TextField("Необязательно", text: $note, axis: .vertical)
                }

                if !isEditing {
                    Section {
                        Toggle("Добавить поставку сейчас", isOn: $addBatch)
                        if addBatch {
                            QuantityField(title: "Количество", text: $quantityText)
                            MoneyField(title: "Себестоимость 1 шт", text: $unitCostText)
                            MoneyField(title: "Доставка за всю поставку", text: $deliveryText)
                            DatePicker("Поступила", selection: $arrivedAt)
                        }
                    } header: {
                        Text("Поставка")
                    } footer: {
                        BatchCostFooter(quantityText: quantityText, unitCostText: unitCostText, deliveryText: deliveryText)
                    }
                }
            }
            .navigationTitle(isEditing ? "Изменить товар" : "Новый товар")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
    }

    private var photoPreview: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let pickedImage {
                    Image(uiImage: pickedImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Color(uiColor: .tertiarySystemFill)
                        VStack(spacing: 6) {
                            Image(systemName: "camera")
                                .font(.title2)
                            Text("Фото")
                                .font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 110, height: 110)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(.white, .green)
                .offset(x: 6, y: 6)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let product = editing else { return }
        name = product.name
        priceText = Money.inputString(product.salePrice)
        pinned = product.pinned
        note = product.note
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrice = priceText.trimmingCharacters(in: .whitespaces)
        guard let price = trimmedPrice.isEmpty ? 0 : Money.parse(trimmedPrice), price >= 0 else {
            errorMessage = "Проверь цену продажи"
            return
        }

        do {
            if var product = editing {
                product.name = trimmedName
                product.salePrice = price
                product.pinned = pinned
                product.note = note
                try store.database.updateProduct(product)
            } else {
                var batch: Batch?
                if addBatch {
                    guard let quantity = Int(quantityText.filter { !$0.isWhitespace }), quantity > 0 else {
                        errorMessage = "Укажи количество в поставке"
                        return
                    }
                    guard let unitCost = Money.parse(unitCostText), unitCost >= 0 else {
                        errorMessage = "Укажи себестоимость 1 шт"
                        return
                    }
                    let trimmedDelivery = deliveryText.trimmingCharacters(in: .whitespaces)
                    guard let delivery = trimmedDelivery.isEmpty ? 0 : Money.parse(trimmedDelivery), delivery >= 0 else {
                        errorMessage = "Проверь стоимость доставки"
                        return
                    }
                    batch = Batch(productId: 0, quantity: quantity, unitCost: unitCost, deliveryCost: delivery, arrivedAt: arrivedAt)
                }
                let photo = pickedImage.flatMap { ImageProcessing.prepare($0) }
                let product = Product(name: trimmedName, salePrice: price, note: note, pinned: pinned)
                try store.database.createProduct(product, firstBatch: batch, photo: photo)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Подсказка под поставкой: себестоимость 1 шт с учётом доставки и сумма поставки.
struct BatchCostFooter: View {
    let quantityText: String
    let unitCostText: String
    let deliveryText: String
    @Environment(AppStore.self) private var store

    var body: some View {
        if let quantity = Int(quantityText.filter { !$0.isWhitespace }), quantity > 0,
           let unitCost = Money.parse(unitCostText) {
            let delivery = Money.parse(deliveryText) ?? 0
            let batch = Batch(productId: 0, quantity: quantity, unitCost: unitCost, deliveryCost: delivery)
            Text("Себестоимость 1 шт с доставкой: \(store.money(Int64(batch.landedUnitCost.rounded()))). Вся поставка: \(store.money(batch.totalCost)).")
        } else {
            Text("Доставка при закупе делится поровну на каждую штуку.")
        }
    }
}
