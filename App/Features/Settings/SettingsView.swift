import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var shareItem: ShareItem?
    @State private var showImporter = false
    @State private var pendingRestore: URL?
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var islandRunning = QuickSaleService.isRunning

    private let symbols = ["₸", "₽", "$", "€", "сом", "сум", "₴", "₼", "Br", "₾"]

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section("Валюта") {
                    HStack {
                        Text("Символ")
                        Spacer()
                        TextField("₸", text: $store.currencySymbol)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(symbols, id: \.self) { symbol in
                                Button(symbol) {
                                    store.currencySymbol = symbol
                                }
                                .buttonStyle(.bordered)
                                .tint(store.currencySymbol == symbol ? .green : .gray)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        toggleIsland()
                    } label: {
                        Label(
                            islandRunning ? "Скрыть быструю продажу" : "Показать быструю продажу",
                            systemImage: "cart.badge.plus"
                        )
                    }
                } header: {
                    Text("Dynamic Island")
                } footer: {
                    Text("""
                    Кнопка действия (iPhone 15 Pro и новее): Настройки → Кнопка действия → Быстрая команда → TrackMyCash → «Быстрая продажа». \
                    Без кнопки действия: приложение «Команды» или Настройки → Универсальный доступ → Касание → Касание задней панели. \
                    Если островок не появляется — проверь Настройки → TrackMyCash → Live Activities.
                    """)
                }

                Section {
                    Button {
                        exportDatabase()
                    } label: {
                        Label("Сохранить резервную копию", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("Восстановить из копии", systemImage: "arrow.counterclockwise")
                    }
                    Button {
                        exportCSV()
                    } label: {
                        Label("Выгрузить продажи в CSV", systemImage: "tablecells")
                    }
                } header: {
                    Text("Данные")
                } footer: {
                    Text("Копию сохраняй в «Файлы» или iCloud Drive. Восстановление заменит все текущие данные содержимым копии. Не удаляй приложение — вместе с ним удаляется база; для обновления ставь новую версию поверх через AltStore.")
                }

                Section {
                    ValueRow(title: "Версия", value: appVersion)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(url: item.url)
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { result in
                switch result {
                case .success(let url):
                    pendingRestore = url
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog(
                "Заменить все данные копией?",
                isPresented: Binding(
                    get: { pendingRestore != nil },
                    set: { if !$0 { pendingRestore = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Заменить", role: .destructive) {
                    if let url = pendingRestore { restore(from: url) }
                    pendingRestore = nil
                }
            } message: {
                Text("Текущие товары и продажи будут заменены данными из файла.")
            }
            .alert(
                message ?? "",
                isPresented: Binding(
                    get: { message != nil },
                    set: { if !$0 { message = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            }
            .errorAlert($errorMessage)
        }
    }

    private func toggleIsland() {
        Task {
            do {
                try await QuickSaleService.toggle()
            } catch {
                await MainActor.run { errorMessage = error.localizedDescription }
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            await MainActor.run { islandRunning = QuickSaleService.isRunning }
        }
    }

    private func exportDatabase() {
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("TrackMyCash-\(Fmt.fileStamp(Date())).sqlite")
            try store.database.exportCopy(to: url)
            shareItem = ShareItem(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportCSV() {
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("TrackMyCash-продажи-\(Fmt.fileStamp(Date())).csv")
            try CSVExporter.salesCSV(ledger: store.ledger).write(to: url, atomically: true, encoding: .utf8)
            shareItem = ShareItem(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restore(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("restore-\(UUID().uuidString).sqlite")
            try FileManager.default.copyItem(at: url, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            try store.database.restore(from: copy)
            store.reloadAll()
            message = "Данные восстановлены"
        } catch {
            errorMessage = "Не удалось восстановить: \(error.localizedDescription)"
        }
    }
}
