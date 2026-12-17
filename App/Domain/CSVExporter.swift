import Foundation

/// Выгрузка продаж в CSV (разделитель «;», открывается в Excel/Numbers).
enum CSVExporter {
    static func salesCSV(ledger: Ledger) -> String {
        var lines = [[
            "Дата", "Заказ", "Товар", "Кол-во", "Базовая цена", "Цена за шт", "Скидка %", "Сумма",
            "Курьер (доля)", "Возврат шт", "Возврат сумма", "Себестоимость", "Статус",
        ].joined(separator: ";")]

        let infos = ledger.itemInfos.sorted { ($0.order.soldAt, $0.id) < ($1.order.soldAt, $1.id) }
        for info in infos {
            let item = info.item
            let discount = item.hasDiscount
                ? Money.percentString(Money.percentOff(base: item.basePrice, price: item.unitPrice))
                : "0"
            let row = [
                Fmt.csvDate(info.order.soldAt),
                String(info.order.id ?? 0),
                quoted(ledger.product(item.productId)?.name ?? "—"),
                String(item.quantity),
                Money.inputString(item.basePrice),
                Money.inputString(item.unitPrice),
                discount,
                Money.inputString(item.grossAmount),
                Money.inputString(info.courierShare),
                String(item.returnedQuantity),
                Money.inputString(item.refundAmount),
                Money.inputString(info.cost),
                info.order.isCancelled ? "отменена" : "проведена",
            ]
            lines.append(row.joined(separator: ";"))
        }
        return "\u{FEFF}" + lines.joined(separator: "\n") + "\n"
    }

    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
