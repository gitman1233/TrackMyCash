import Charts
import SwiftUI

enum ChartMetric: String, CaseIterable, Identifiable {
    case revenue
    case expenses
    case net

    var id: String { rawValue }

    var title: String {
        switch self {
        case .revenue: return "Выручка"
        case .expenses: return "Расходы"
        case .net: return "Чистый"
        }
    }

    func value(of point: ChartPoint) -> Int64 {
        switch self {
        case .revenue: return point.revenue
        case .expenses: return point.expenses
        case .net: return point.net
        }
    }
}

struct StatsView: View {
    @Environment(AppStore.self) private var store
    @State private var selection = PeriodSelection()
    @State private var metric: ChartMetric = .revenue

    private let calendar = TrackerCalendar.calendar

    var body: some View {
        let range = selection.range(in: calendar)
        let stats = StatsEngine.compute(ledger: store.ledger, range: range, now: Date(), calendar: calendar)

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    periodControls
                    kpis(stats)
                    chartCard(stats)
                    expensesCard(stats)
                    productsCard(stats)
                    soldOutCard(stats)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Статистика")
            .navigationDestination(for: ProductRoute.self) { route in
                ProductDetailView(productId: route.id)
            }
        }
    }

    // MARK: - Период

    private var kindBinding: Binding<PeriodKind> {
        Binding(
            get: { selection.kind },
            set: { newKind in
                if newKind == .custom && selection.kind != .custom {
                    let current = selection.range(in: calendar)
                    selection.customStart = current.start
                    selection.customEnd = calendar.date(byAdding: .day, value: -1, to: current.end) ?? current.start
                }
                selection.kind = newKind
            }
        )
    }

    private var periodControls: some View {
        VStack(spacing: 10) {
            Picker("Период", selection: kindBinding) {
                ForEach(PeriodKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)

            if selection.kind == .custom {
                HStack {
                    DatePicker("С", selection: $selection.customStart, displayedComponents: .date)
                        .labelsHidden()
                    Text("—")
                    DatePicker("По", selection: $selection.customEnd, displayedComponents: .date)
                        .labelsHidden()
                }
            }

            HStack {
                Button {
                    selection = selection.shifted(by: -1, in: calendar)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 36, height: 30)
                }
                Spacer()
                VStack(spacing: 2) {
                    Text(selection.title(in: calendar))
                        .font(.headline)
                    if selection.kind != .custom && !selection.containsNow(in: calendar) {
                        Button("Вернуться к текущему") {
                            selection.anchor = Date()
                        }
                        .font(.caption)
                    }
                }
                Spacer()
                Button {
                    selection = selection.shifted(by: 1, in: calendar)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 36, height: 30)
                }
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Показатели

    private func kpis(_ stats: PeriodStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatCard(
                title: "Выручка",
                value: store.money(stats.revenue),
                subtitle: "\(stats.orderCount) заказов · \(stats.unitsSold) шт"
            )
            StatCard(
                title: "Чистый доход",
                value: store.money(stats.netIncome),
                subtitle: "выручка − все расходы",
                tint: stats.netIncome >= 0 ? .green : .red
            )
            StatCard(
                title: "В среднем за день",
                value: store.money(stats.averagePerDay),
                subtitle: "за \(stats.days) дн."
            )
            StatCard(
                title: "Средний чек",
                value: store.money(stats.averageCheck),
                subtitle: "на один заказ"
            )
        }
    }

    private func chartCard(_ stats: PeriodStats) -> some View {
        Card(title: "График") {
            Picker("Показатель", selection: $metric) {
                ForEach(ChartMetric.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)

            Chart(stats.chart) { point in
                let value = metric.value(of: point)
                BarMark(
                    x: .value("Дата", point.date, unit: stats.bucket.component),
                    y: .value("Сумма", Double(value) / Double(Money.scale))
                )
                .foregroundStyle(value >= 0 ? Color.green : Color.red)
            }
            .frame(height: 200)
        }
    }

    private func expensesCard(_ stats: PeriodStats) -> some View {
        Card(title: "Расходы") {
            ValueRow(title: "Закуп товара", value: store.money(stats.purchase))
            ValueRow(title: "Доставка при закупе", value: store.money(stats.inboundDelivery))
            ValueRow(title: "Доставка курьером", value: store.money(stats.courier))
            Divider()
            ValueRow(title: "Всего расходов", value: store.money(stats.expenses))
            if stats.refunds > 0 {
                ValueRow(title: "Возвраты покупателям", value: "−" + store.money(stats.refunds), tint: .red)
            }
            Divider()
            ValueRow(title: "Себестоимость проданного", value: store.money(stats.cogs))
            ValueRow(
                title: "Прибыль с проданного",
                value: store.money(stats.profitOnSold),
                tint: stats.profitOnSold >= 0 ? .green : .red
            )
            Text("Чистый доход — по деньгам: выручка минус всё, что потрачено за период. «Прибыль с проданного» — выручка минус себестоимость именно проданных штук и курьер.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func productsCard(_ stats: PeriodStats) -> some View {
        Card(title: "По товарам") {
            if stats.products.isEmpty {
                Text("Нет продаж за период")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(stats.products) { product in
                NavigationLink(value: ProductRoute(id: product.productId)) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(product.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text(store.money(product.revenue))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                        Text("\(product.units) шт · средний чек \(store.money(product.averageCheck)) · в день \(store.money(product.averagePerDay))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if product.id != stats.products.last?.id {
                    Divider()
                }
            }
        }
    }

    private func soldOutCard(_ stats: PeriodStats) -> some View {
        Card(title: "Распродано в ноль") {
            if stats.soldOut.isEmpty {
                Text("За период ни одна поставка не распродана полностью")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(stats.soldOut) { entry in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.productName)
                            .font(.subheadline.weight(.semibold))
                        Text("поставка \(entry.quantity) шт от \(Fmt.shortDateTime(entry.arrivedAt))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(DurationFormat.string(entry.duration))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
        }
    }
}
