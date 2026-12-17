import SwiftUI

/// Позиция в форме продажи.
struct SaleLineDraft: Identifiable, Equatable {
    let id = UUID()
    var productId: Int64?
    var quantity: Int = 1
    var basePrice: Int64 = 0
    var discount: DiscountKind = .none
    var percentText = ""
    var priceText = ""
    /// Исходная позиция при редактировании (чтобы сохранить данные о возврате).
    var original: SaleItem? = nil

    /// Итоговая цена за 1 шт с учётом скидки; nil — скидка введена с ошибкой.
    func unitPrice() -> Int64? {
        switch discount {
        case .none:
            return basePrice
        case .percent:
            guard let percent = Money.parsePercent(percentText) else { return nil }
            return Money.applyPercent(basePrice, percent: percent)
        case .fixedPrice:
            guard let price = Money.parse(priceText), price >= 0 else { return nil }
            return price
        }
    }

    func discountPercent() -> Double {
        switch discount {
        case .none: return 0
        case .percent: return Money.parsePercent(percentText) ?? 0
        case .fixedPrice: return Money.percentOff(base: basePrice, price: unitPrice() ?? basePrice)
        }
    }
}

/// Регистрация продажи (заказа). В заказе может быть несколько товаров;
/// доставка курьером за свой счёт делится между позициями поровну.
struct SaleFormView: View {
    let initialProductId: Int64?
    let editingOrderId: Int64?

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var lines: [SaleLineDraft] = []
    @State private var courierText = ""
    @State private var soldAt = Date()
    @State private var note = ""
    @State private var originalQuantities: [Int64: Int] = [:]
    @State private var loaded = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                ForEach($lines) { $line in
                    Section {
                        lineEditor($line)
                    } header: {
                        HStack {
                            Text(lines.count > 1 ? "Позиция \(position(of: line.id))" : "Товар")
                            Spacer()
                            if lines.count > 1 {
                                Button(role: .destructive) {
                                    lines.removeAll { $0.id == line.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        lines.append(SaleLineDraft())
                    } label: {
                        Label("Добавить ещё товар в заказ", systemImage: "plus")
                    }
                }

                Section {
                    MoneyField(title: "Курьер за мой счёт", text: $courierText)
                } header: {
                    Text("Доставка")
                } footer: {
                    Text(courierFooter)
                }

                Section("Когда") {
                    DatePicker("Дата и время", selection: $soldAt)
                    TextField("Заметка (покупатель, адрес…)", text: $note, axis: .vertical)
                }

                Section("Итого") {
                    ValueRow(title: "Выручка", value: store.money(totalRevenue))
                    if let courier = parsedCourier, courier > 0 {
                        ValueRow(title: "Доставка курьером", value: "−" + store.money(courier), tint: .red)
                    }
                }
            }
            .navigationTitle(editingOrderId == nil ? "Продажа" : "Изменить продажу")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                }
            }
            .errorAlert($errorMessage)
            .onAppear(perform: load)
        }
    }

    // MARK: - Позиция

    @ViewBuilder
    private func lineEditor(_ line: Binding<SaleLineDraft>) -> some View {
        let draft = line.wrappedValue
        Picker("Товар", selection: line.productId) {
            Text("Выбери товар").tag(Int64?.none)
            ForEach(pickerProducts(selected: draft.productId)) { summary in
                Text("\(summary.product.name) · \(available(productId: summary.id, excluding: draft.id)) шт")
                    .tag(Int64?.some(summary.id))
            }
        }
        .onChange(of: draft.productId) { _, newValue in
            if let id = newValue, let product = store.ledger.product(id) {
                line.wrappedValue.basePrice = product.salePrice
                line.wrappedValue.original = nil
            }
        }

        if let productId = draft.productId {
            let maxQuantity = max(1, available(productId: productId, excluding: draft.id))
            Stepper(value: line.quantity, in: 1...max(maxQuantity, draft.quantity)) {
                HStack {
                    Text("Количество")
                    Spacer()
                    Text("\(draft.quantity) шт")
                        .monospacedDigit()
                }
            }

            Picker("Скидка", selection: line.discount) {
                ForEach(DiscountKind.allCases) { kind in
                    Text(kind.shortTitle).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            switch draft.discount {
            case .none:
                EmptyView()
            case .percent:
                HStack {
                    Text("Скидка на 1 шт")
                    Spacer(minLength: 12)
                    TextField("0", text: line.percentText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 100)
                    Text("%")
                        .foregroundStyle(.secondary)
                }
            case .fixedPrice:
                MoneyField(title: "Продал за 1 шт", text: line.priceText)
            }

            if let price = draft.unitPrice() {
                ValueRow(
                    title: "Цена за 1 шт",
                    value: price == draft.basePrice
                        ? store.money(price)
                        : "\(store.money(price)) (было \(store.money(draft.basePrice)))"
                )
                ValueRow(title: "Сумма", value: store.money(price * Int64(draft.quantity)))
            } else {
                Text("Укажи скидку от 0 до 100% или цену продажи")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if draft.quantity > available(productId: productId, excluding: draft.id) {
                Text("В наличии только \(available(productId: productId, excluding: draft.id)) шт — добавь поставку в карточке товара.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func position(of id: UUID) -> Int {
        (lines.firstIndex { $0.id == id } ?? 0) + 1
    }

    private func pickerProducts(selected: Int64?) -> [ProductSummary] {
        store.ledger.sortedProducts.filter {
            $0.stock > 0 || $0.id == selected || (originalQuantities[$0.id] ?? 0) > 0
        }
    }

    /// Сколько штук товара можно продать в этой позиции.
    private func available(productId: Int64, excluding lineId: UUID) -> Int {
        let stock = store.ledger.summaries[productId]?.stock ?? 0
        let alreadyInThisOrder = originalQuantities[productId] ?? 0
        let otherLines = lines
            .filter { $0.id != lineId && $0.productId == productId }
            .reduce(0) { $0 + $1.quantity }
        return stock + alreadyInThisOrder - otherLines
    }

    // MARK: - Итоги

    private var parsedCourier: Int64? {
        let trimmed = courierText.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return 0 }
        return Money.parse(trimmed)
    }

    private var totalRevenue: Int64 {
        lines.reduce(Int64(0)) { total, line in
            total + (line.unitPrice() ?? 0) * Int64(line.quantity)
        }
    }

    private var courierFooter: String {
        if let courier = parsedCourier, courier > 0, lines.count > 1 {
            let shares = Ledger.split(courier, parts: lines.count)
            return "Делится поровну между позициями: по \(store.money(shares.first ?? 0))."
        }
        return "Если отправляешь курьером за свой счёт — укажи сумму, она пойдёт в расходы."
    }

    // MARK: - Загрузка и сохранение

    private func load() {
        guard !loaded else { return }
        loaded = true

        if let orderId = editingOrderId, let order = store.ledger.order(orderId) {
            soldAt = order.soldAt
            courierText = order.courierCost > 0 ? Money.inputString(order.courierCost) : ""
            note = order.note
            let items = store.ledger.items(inOrder: orderId)
            lines = items.map { item in
                var draft = SaleLineDraft(
                    productId: item.productId,
                    quantity: item.quantity,
                    basePrice: item.basePrice,
                    discount: item.kind,
                    original: item
                )
                switch item.kind {
                case .percent: draft.percentText = Money.percentString(item.discountPercent)
                case .fixedPrice: draft.priceText = Money.inputString(item.unitPrice)
                case .none: break
                }
                return draft
            }
            if !order.isCancelled {
                var quantities: [Int64: Int] = [:]
                for item in items {
                    quantities[item.productId, default: 0] += item.effectiveQuantity
                }
                originalQuantities = quantities
            }
        } else {
            var draft = SaleLineDraft(productId: initialProductId)
            if let id = initialProductId, let product = store.ledger.product(id) {
                draft.basePrice = product.salePrice
            }
            lines = [draft]
        }
    }

    private func save() {
        guard !lines.isEmpty else {
            errorMessage = "Добавь хотя бы один товар"
            return
        }

        var items: [SaleItem] = []
        for line in lines {
            guard let productId = line.productId else {
                errorMessage = "Выбери товар в каждой позиции"
                return
            }
            guard let price = line.unitPrice() else {
                errorMessage = "Проверь скидку или цену продажи"
                return
            }
            let name = store.ledger.product(productId)?.name ?? "товар"
            let returned = min(line.original?.returnedQuantity ?? 0, line.quantity)
            let inStock = available(productId: productId, excluding: line.id)
            if line.quantity - returned > inStock {
                errorMessage = "Не хватает «\(name)»: в наличии \(max(0, inStock)) шт."
                return
            }

            var item = SaleItem(
                orderId: editingOrderId ?? 0,
                productId: productId,
                quantity: line.quantity,
                basePrice: line.basePrice,
                discountKind: line.discount.rawValue,
                discountPercent: line.discountPercent(),
                unitPrice: price
            )
            if let original = line.original, original.productId == productId, returned > 0 {
                item.returnedQuantity = returned
                item.refundAmount = original.refundAmount
                item.returnedAt = original.returnedAt
            }
            items.append(item)
        }

        guard let courier = parsedCourier, courier >= 0 else {
            errorMessage = "Проверь стоимость доставки курьером"
            return
        }

        var order = editingOrderId.flatMap { store.ledger.order($0) } ?? SaleOrder()
        order.soldAt = soldAt
        order.courierCost = courier
        order.note = note

        do {
            try store.database.saveOrder(order, items: items)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
