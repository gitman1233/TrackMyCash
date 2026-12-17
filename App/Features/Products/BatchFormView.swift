import SwiftUI

/// Новая поставка или изменение существующей.
struct BatchFormView: View {
    let productId: Int64
    let editing: Batch?

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var quantityText = ""
    @State private var unitCostText = ""
    @State private var deliveryText = ""
    @State private var arrivedAt = Date()
    @State private var note = ""
    @State private var loaded = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    QuantityField(title: "Количество", text: $quantityText)
                    MoneyField(title: "Себестоимость 1 шт", text: $unitCostText)
                    MoneyField(title: "Доставка за всю поставку", text: $deliveryText)
                    DatePicker("Поступила", selection: $arrivedAt)
                } footer: {
                    BatchCostFooter(quantityText: quantityText, unitCostText: unitCostText, deliveryText: deliveryText)
                }

                Section("Заметка") {
                    TextField("Поставщик, номер заказа…", text: $note, axis: .vertical)
                }

                if editing != nil {
                    Section {
                        Button("Удалить поставку", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(editing == nil ? "Новая поставка" : "Поставка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                }
            }
            .confirmationDialog("Удалить поставку?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { delete() }
            } message: {
                Text("Проданные штуки будут списаны с других поставок. Если поставок не хватит, остаток уйдёт в минус.")
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let batch = editing else { return }
        quantityText = String(batch.quantity)
        unitCostText = Money.inputString(batch.unitCost)
        deliveryText = batch.deliveryCost > 0 ? Money.inputString(batch.deliveryCost) : ""
        arrivedAt = batch.arrivedAt
        note = batch.note
    }

    private func save() {
        guard let quantity = Int(quantityText.filter { !$0.isWhitespace }), quantity > 0 else {
            errorMessage = "Укажи количество"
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

        var batch = editing ?? Batch(productId: productId, quantity: quantity, unitCost: unitCost)
        batch.quantity = quantity
        batch.unitCost = unitCost
        batch.deliveryCost = delivery
        batch.arrivedAt = arrivedAt
        batch.note = note

        do {
            try store.database.saveBatch(batch)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() {
        guard let id = editing?.id else { return }
        do {
            try store.database.deleteBatch(id: id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
