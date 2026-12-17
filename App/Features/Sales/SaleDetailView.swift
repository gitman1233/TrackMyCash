import SwiftUI

/// Просмотр продажи: позиции, доля курьера, возвраты, отмена, удаление.
struct SaleDetailView: View {
    let orderId: Int64

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var showEdit = false
    @State private var returnItem: SaleItem?
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if let order = store.ledger.order(orderId) {
                    details(order)
                } else {
                    ContentUnavailableView("Продажа удалена", systemImage: "trash")
                }
            }
            .navigationTitle("Продажа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func details(_ order: SaleOrder) -> some View {
        let items = store.ledger.items(inOrder: orderId)
        let shares = Ledger.split(order.courierCost, parts: items.count)
        let revenue = items.reduce(Int64(0)) { $0 + $1.netAmount }

        return List {
            Section {
                ValueRow(title: "Дата", value: Fmt.dateTime(order.soldAt))
                if order.isCancelled {
                    Label("Продажа отменена — не учитывается в статистике", systemImage: "xmark.octagon")
                        .foregroundStyle(.red)
                }
                if !order.note.isEmpty {
                    Text(order.note)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                Section(store.ledger.product(item.productId)?.name ?? "Товар") {
                    ValueRow(title: "Количество", value: "\(item.quantity) шт")
                    ValueRow(title: "Цена за 1 шт", value: store.money(item.unitPrice))
                    if item.hasDiscount {
                        ValueRow(
                            title: "Скидка",
                            value: "−\(Money.percentString(Money.percentOff(base: item.basePrice, price: item.unitPrice)))% (было \(store.money(item.basePrice)))",
                            tint: .orange
                        )
                    }
                    ValueRow(title: "Сумма", value: store.money(item.grossAmount))
                    if order.courierCost > 0, index < shares.count {
                        ValueRow(title: "Доля доставки курьером", value: store.money(shares[index]))
                    }
                    if item.returnedQuantity > 0 {
                        ValueRow(
                            title: "Возврат",
                            value: "\(item.returnedQuantity) шт, \(store.money(item.refundAmount))",
                            tint: .red
                        )
                        if let returnedAt = item.returnedAt {
                            ValueRow(title: "Дата возврата", value: Fmt.dateTime(returnedAt))
                        }
                    }
                    if !order.isCancelled {
                        Button(item.returnedQuantity > 0 ? "Изменить возврат" : "Оформить возврат") {
                            returnItem = item
                        }
                    }
                }
            }

            Section("Итого") {
                ValueRow(title: "Выручка", value: store.money(revenue))
                ValueRow(title: "Доставка курьером", value: store.money(order.courierCost))
            }

            Section {
                Button {
                    showEdit = true
                } label: {
                    Label("Изменить продажу", systemImage: "pencil")
                }
                Button {
                    toggleCancel(order)
                } label: {
                    Label(
                        order.isCancelled ? "Восстановить продажу" : "Отменить продажу",
                        systemImage: order.isCancelled ? "arrow.uturn.backward" : "xmark.circle"
                    )
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Удалить навсегда", systemImage: "trash")
                }
            } footer: {
                Text("Отменённая продажа остаётся в истории, но не учитывается в остатках и статистике.")
            }
        }
        .sheet(isPresented: $showEdit) {
            SaleFormView(initialProductId: nil, editingOrderId: orderId)
        }
        .sheet(item: $returnItem) { item in
            ReturnFormView(item: item)
        }
        .confirmationDialog("Удалить продажу?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { deleteOrder() }
        } message: {
            Text("Продажа исчезнет из истории и статистики.")
        }
    }

    private func toggleCancel(_ order: SaleOrder) {
        do {
            try store.database.setCancelled(orderId: orderId, cancelled: !order.isCancelled)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteOrder() {
        do {
            try store.database.deleteOrder(id: orderId)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Оформление возврата по позиции.
struct ReturnFormView: View {
    let item: SaleItem

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var quantity = 1
    @State private var refundText = ""
    @State private var refundEdited = false
    @State private var returnedAt = Date()
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $quantity, in: 0...item.quantity) {
                        HStack {
                            Text("Вернули")
                            Spacer()
                            Text("\(quantity) из \(item.quantity) шт")
                                .monospacedDigit()
                        }
                    }
                    if quantity > 0 {
                        MoneyField(title: "Вернул денег", text: $refundText)
                        DatePicker("Дата возврата", selection: $returnedAt)
                    }
                } footer: {
                    Text(quantity == 0
                         ? "0 шт — возврат будет снят."
                         : "Возвращённые штуки снова появятся в остатке, сумма возврата вычтется из выручки в день возврата.")
                }
            }
            .navigationTitle("Возврат")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                }
            }
            .onChange(of: quantity) { _, newValue in
                if !refundEdited {
                    refundText = Money.inputString(item.unitPrice * Int64(newValue))
                }
            }
            .onChange(of: refundText) { _, newValue in
                if newValue != Money.inputString(item.unitPrice * Int64(quantity)) {
                    refundEdited = true
                }
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if item.returnedQuantity > 0 {
            quantity = item.returnedQuantity
            refundText = Money.inputString(item.refundAmount)
            returnedAt = item.returnedAt ?? Date()
            refundEdited = item.refundAmount != item.unitPrice * Int64(item.returnedQuantity)
        } else {
            quantity = min(1, item.quantity)
            refundText = Money.inputString(item.unitPrice * Int64(quantity))
        }
    }

    private func save() {
        guard let itemId = item.id else { return }
        let refund: Int64
        if quantity == 0 {
            refund = 0
        } else {
            guard let parsed = Money.parse(refundText), parsed >= 0 else {
                errorMessage = "Проверь сумму возврата"
                return
            }
            refund = parsed
        }
        do {
            try store.database.registerReturn(itemId: itemId, quantity: quantity, refund: refund, date: returnedAt)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
