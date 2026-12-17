import AppIntents
import Foundation

// Интенты кнопок в островке. Файл входит и в приложение, и в виджет:
// виджету нужен тип, чтобы нарисовать кнопку, а выполняет интент приложение
// (LiveActivityIntent всегда запускается в процессе приложения).
// Поэтому в сборке виджета perform() пустой.

public struct RecordQuickSaleIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Продать 1 шт."
    public static let description = IntentDescription("Регистрирует продажу одной штуки товара по полной цене.")

    @Parameter(title: "Товар")
    public var productId: Int

    public init() {}

    public init(productId: Int64) {
        self.productId = Int(productId)
    }

    public func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await QuickSaleService.recordSale(productId: Int64(productId))
        #endif
        return .result()
    }
}

public struct UndoQuickSaleIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Отменить быструю продажу"
    public static let description = IntentDescription("Удаляет последнюю быструю продажу.")

    @Parameter(title: "Заказ")
    public var orderId: Int

    public init() {}

    public init(orderId: Int64) {
        self.orderId = Int(orderId)
    }

    public func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await QuickSaleService.undo(orderId: Int64(orderId))
        #endif
        return .result()
    }
}

public struct CloseQuickSaleIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Скрыть быструю продажу"
    public static let description = IntentDescription("Убирает быструю продажу из Dynamic Island.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await QuickSaleService.endAll()
        #endif
        return .result()
    }
}
