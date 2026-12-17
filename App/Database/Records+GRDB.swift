import Foundation
import GRDB

// Связь моделей с таблицами SQLite. Названия колонок совпадают с названиями свойств.

extension Product: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "product"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Batch: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "batch"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension SaleOrder: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "saleOrder"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension SaleItem: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "saleItem"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension ProductPhoto: FetchableRecord, PersistableRecord {
    static let databaseTableName = "productPhoto"
}
