import Foundation
import GRDB

struct QuickSaleResult {
    let orderId: Int64
    let productName: String
    let amount: Int64
}

/// База SQLite приложения (файл в Application Support).
final class AppDatabase {
    static let shared: AppDatabase = {
        do {
            return try AppDatabase.openDefault()
        } catch {
            fatalError("Не удалось открыть базу данных: \(error)")
        }
    }()

    let writer: DatabasePool

    init(writer: DatabasePool) throws {
        self.writer = writer
        try AppDatabase.migrator.migrate(writer)
    }

    static func databaseURL() throws -> URL {
        let folder = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Database", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("trackmycash.sqlite")
    }

    static func openDefault() throws -> AppDatabase {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        let pool = try DatabasePool(path: try databaseURL().path, configuration: configuration)
        return try AppDatabase(writer: pool)
    }

    // MARK: - Схема

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE product (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    name TEXT NOT NULL,
                    salePrice INTEGER NOT NULL DEFAULT 0,
                    note TEXT NOT NULL DEFAULT '',
                    pinned BOOLEAN NOT NULL DEFAULT 0,
                    createdAt DATETIME NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE productPhoto (
                    productId INTEGER PRIMARY KEY REFERENCES product(id) ON DELETE CASCADE,
                    image BLOB NOT NULL,
                    thumbnail BLOB NOT NULL
                )
                """)
            try db.execute(sql: """
                CREATE TABLE batch (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    productId INTEGER NOT NULL REFERENCES product(id) ON DELETE CASCADE,
                    quantity INTEGER NOT NULL,
                    unitCost INTEGER NOT NULL,
                    deliveryCost INTEGER NOT NULL DEFAULT 0,
                    arrivedAt DATETIME NOT NULL,
                    note TEXT NOT NULL DEFAULT ''
                )
                """)
            try db.execute(sql: """
                CREATE TABLE saleOrder (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    soldAt DATETIME NOT NULL,
                    courierCost INTEGER NOT NULL DEFAULT 0,
                    note TEXT NOT NULL DEFAULT '',
                    cancelledAt DATETIME
                )
                """)
            try db.execute(sql: """
                CREATE TABLE saleItem (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    orderId INTEGER NOT NULL REFERENCES saleOrder(id) ON DELETE CASCADE,
                    productId INTEGER NOT NULL REFERENCES product(id) ON DELETE CASCADE,
                    quantity INTEGER NOT NULL,
                    basePrice INTEGER NOT NULL,
                    discountKind INTEGER NOT NULL DEFAULT 0,
                    discountPercent DOUBLE NOT NULL DEFAULT 0,
                    unitPrice INTEGER NOT NULL,
                    returnedQuantity INTEGER NOT NULL DEFAULT 0,
                    refundAmount INTEGER NOT NULL DEFAULT 0,
                    returnedAt DATETIME
                )
                """)
            try db.execute(sql: "CREATE INDEX batch_product ON batch(productId)")
            try db.execute(sql: "CREATE INDEX saleItem_order ON saleItem(orderId)")
            try db.execute(sql: "CREATE INDEX saleItem_product ON saleItem(productId)")
            try db.execute(sql: "CREATE INDEX saleOrder_soldAt ON saleOrder(soldAt)")
        }
        return migrator
    }

    // MARK: - Чтение

    static func fetchData(_ db: Database) throws -> LedgerData {
        try LedgerData(
            products: Product.fetchAll(db),
            batches: Batch.fetchAll(db),
            orders: SaleOrder.fetchAll(db),
            items: SaleItem.fetchAll(db)
        )
    }

    static func fetchThumbnails(_ db: Database) throws -> [Int64: Data] {
        var result: [Int64: Data] = [:]
        let rows = try Row.fetchAll(db, sql: "SELECT productId, thumbnail FROM productPhoto")
        for row in rows {
            let id: Int64 = row["productId"]
            let data: Data = row["thumbnail"]
            result[id] = data
        }
        return result
    }

    func fetchData() throws -> LedgerData {
        try writer.read { db -> LedgerData in
            try AppDatabase.fetchData(db)
        }
    }

    func photo(productId: Int64) throws -> Data? {
        try writer.read { db -> Data? in
            try Data.fetchOne(db, sql: "SELECT image FROM productPhoto WHERE productId = ?", arguments: [productId])
        }
    }

    // MARK: - Товары

    @discardableResult
    func createProduct(_ product: Product, firstBatch: Batch?, photo: (image: Data, thumbnail: Data)?) throws -> Int64 {
        try writer.write { db -> Int64 in
            var newProduct = product
            try newProduct.insert(db)
            guard let productId = newProduct.id else { throw AppError.message("Не удалось сохранить товар") }
            if var batch = firstBatch {
                batch.productId = productId
                try batch.insert(db)
            }
            if let photo {
                try ProductPhoto(productId: productId, image: photo.image, thumbnail: photo.thumbnail).insert(db)
            }
            return productId
        }
    }

    func updateProduct(_ product: Product) throws {
        try writer.write { db in
            try product.update(db)
        }
    }

    func deleteProduct(id: Int64) throws {
        try writer.write { db in
            _ = try Product.deleteOne(db, key: id)
            // Заказы, в которых не осталось позиций.
            try db.execute(sql: "DELETE FROM saleOrder WHERE id NOT IN (SELECT orderId FROM saleItem)")
        }
    }

    func setPhoto(productId: Int64, image: Data, thumbnail: Data) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM productPhoto WHERE productId = ?", arguments: [productId])
            try ProductPhoto(productId: productId, image: image, thumbnail: thumbnail).insert(db)
        }
    }

    func removePhoto(productId: Int64) throws {
        try writer.write { db in
            try db.execute(sql: "DELETE FROM productPhoto WHERE productId = ?", arguments: [productId])
        }
    }

    // MARK: - Поставки

    func saveBatch(_ batch: Batch) throws {
        try writer.write { db in
            var copy = batch
            try copy.save(db)
        }
    }

    func deleteBatch(id: Int64) throws {
        try writer.write { db in
            _ = try Batch.deleteOne(db, key: id)
        }
    }

    // MARK: - Продажи

    /// Создаёт или обновляет заказ. Позиции заказа заменяются целиком.
    @discardableResult
    func saveOrder(_ order: SaleOrder, items: [SaleItem]) throws -> Int64 {
        try writer.write { db -> Int64 in
            var savedOrder = order
            try savedOrder.save(db)
            guard let orderId = savedOrder.id else { throw AppError.message("Не удалось сохранить продажу") }
            try db.execute(sql: "DELETE FROM saleItem WHERE orderId = ?", arguments: [orderId])
            for item in items {
                var newItem = item
                newItem.id = nil
                newItem.orderId = orderId
                try newItem.insert(db)
            }
            return orderId
        }
    }

    func setCancelled(orderId: Int64, cancelled: Bool) throws {
        try writer.write { db in
            guard var order = try SaleOrder.fetchOne(db, key: orderId) else { return }
            order.cancelledAt = cancelled ? Date() : nil
            try order.update(db)
        }
    }

    func deleteOrder(id: Int64) throws {
        try writer.write { db in
            _ = try SaleOrder.deleteOne(db, key: id)
        }
    }

    /// Возврат: `quantity` = 0 снимает возврат.
    func registerReturn(itemId: Int64, quantity: Int, refund: Int64, date: Date) throws {
        try writer.write { db in
            guard var item = try SaleItem.fetchOne(db, key: itemId) else { return }
            let returned = min(max(quantity, 0), item.quantity)
            item.returnedQuantity = returned
            item.refundAmount = returned > 0 ? refund : 0
            item.returnedAt = returned > 0 ? date : nil
            try item.update(db)
        }
    }

    /// Быстрая продажа из островка: 1 шт по полной цене, без курьера.
    /// Возвращает nil, если товара нет в наличии.
    func recordQuickSale(productId: Int64, date: Date = Date()) throws -> QuickSaleResult? {
        try writer.write { db -> QuickSaleResult? in
            guard let product = try Product.fetchOne(db, key: productId) else { return nil }
            let purchased = try Int.fetchOne(
                db,
                sql: "SELECT COALESCE(SUM(quantity), 0) FROM batch WHERE productId = ?",
                arguments: [productId]
            ) ?? 0
            let sold = try Int.fetchOne(
                db,
                sql: """
                    SELECT COALESCE(SUM(i.quantity - i.returnedQuantity), 0)
                    FROM saleItem i JOIN saleOrder o ON o.id = i.orderId
                    WHERE i.productId = ? AND o.cancelledAt IS NULL
                    """,
                arguments: [productId]
            ) ?? 0
            guard purchased - sold > 0 else { return nil }

            var order = SaleOrder(soldAt: date, note: "Быстрая продажа")
            try order.insert(db)
            guard let orderId = order.id else { return nil }
            var item = SaleItem(
                orderId: orderId,
                productId: productId,
                quantity: 1,
                basePrice: product.salePrice,
                unitPrice: product.salePrice
            )
            try item.insert(db)
            return QuickSaleResult(orderId: orderId, productName: product.name, amount: product.salePrice)
        }
    }

    // MARK: - Резервная копия

    func exportCopy(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let destination = try DatabaseQueue(path: url.path)
        try writer.backup(to: destination)
        try destination.close()
    }

    /// Заменяет все данные содержимым файла резервной копии.
    func restore(from url: URL) throws {
        let source = try DatabaseQueue(path: url.path)
        let isValid = try source.read { db -> Bool in
            let hasProducts = try db.tableExists("product")
            let hasBatches = try db.tableExists("batch")
            let hasOrders = try db.tableExists("saleOrder")
            let hasItems = try db.tableExists("saleItem")
            return hasProducts && hasBatches && hasOrders && hasItems
        }
        guard isValid else {
            try? source.close()
            throw AppError.message("Файл не похож на резервную копию TrackMyCash")
        }
        try source.backup(to: writer)
        try source.close()
        try AppDatabase.migrator.migrate(writer)
    }
}
