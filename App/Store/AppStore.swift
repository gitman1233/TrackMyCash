import Foundation
import GRDB
import Observation
import UIKit

enum AppSettings {
    private static let currencyKey = "currencySymbol"

    static var currencySymbol: String {
        get { UserDefaults.standard.string(forKey: currencyKey) ?? defaultCurrencySymbol }
        set { UserDefaults.standard.set(newValue, forKey: currencyKey) }
    }

    static var defaultCurrencySymbol: String {
        Locale.current.currencySymbol ?? "₸"
    }
}

/// Состояние приложения: следит за базой и пересчитывает учёт при любом изменении.
@Observable
final class AppStore {
    private(set) var ledger = Ledger(data: .empty)
    private(set) var thumbnails: [Int64: UIImage] = [:]

    private var symbolValue: String

    /// Символ валюты; сохраняется в настройках.
    var currencySymbol: String {
        get { symbolValue }
        set {
            symbolValue = newValue
            AppSettings.currencySymbol = newValue
        }
    }

    let database: AppDatabase

    @ObservationIgnored private var dataObservation: AnyDatabaseCancellable?
    @ObservationIgnored private var photoObservation: AnyDatabaseCancellable?

    init(database: AppDatabase = .shared) {
        self.database = database
        self.symbolValue = AppSettings.currencySymbol
        startObserving()
    }

    func startObserving() {
        dataObservation = ValueObservation
            .tracking { db in try AppDatabase.fetchData(db) }
            .removeDuplicates()
            .start(
                in: database.writer,
                scheduling: .immediate,
                onError: { error in
                    print("Ошибка наблюдения за базой: \(error)")
                },
                onChange: { [weak self] data in
                    guard let self else { return }
                    self.ledger = Ledger(data: data)
                    QuickSaleService.scheduleRefresh()
                }
            )

        photoObservation = ValueObservation
            .tracking { db in try AppDatabase.fetchThumbnails(db) }
            .removeDuplicates()
            .start(
                in: database.writer,
                scheduling: .immediate,
                onError: { error in
                    print("Ошибка наблюдения за фото: \(error)")
                },
                onChange: { [weak self] thumbnails in
                    guard let self else { return }
                    var images: [Int64: UIImage] = [:]
                    for (id, data) in thumbnails {
                        if let image = UIImage(data: data) { images[id] = image }
                    }
                    self.thumbnails = images
                }
            )
    }

    /// После восстановления из копии — перечитать всё заново.
    func reloadAll() {
        dataObservation?.cancel()
        photoObservation?.cancel()
        startObserving()
    }

    func money(_ minor: Int64) -> String {
        Money.format(minor, symbol: currencySymbol)
    }
}
