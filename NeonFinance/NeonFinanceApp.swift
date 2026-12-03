import SwiftUI
import Foundation
import UniformTypeIdentifiers
import AppIntents
import CryptoKit

// MARK: - Data
struct Entry: Identifiable, Codable {
    var id = UUID(); var title: String; var amount: Double; var category: String; var date: Date; var income: Bool
    var sberImported: Bool? = nil; var sberCard: String? = nil
}
struct Goal: Identifiable, Codable {
    var id = UUID(); var title: String; var target: Double; var saved: Double = 0; var symbol: String; var deadline: Date?
}
struct Limit: Identifiable, Codable {
    var id = UUID(); var category: String; var amount: Double
}
struct Snapshot: Codable {
    var entries: [Entry] = []; var goals: [Goal] = []; var limits: [Limit] = []; var currency: String = "RUB"
    var sber: SberState? = nil
}
let expenseCategories = ["Продукты", "Кафе", "Транспорт", "Покупки", "Развлечения", "Дом", "Здоровье", "Подписки", "Другое"]
let incomeCategories = ["Зарплата", "Подработка", "Подарки", "Другое"]
let symbols = ["airplane", "car.fill", "iphone", "house.fill", "desktopcomputer", "gift.fill", "star.fill", "banknote"]
let neon = Color(red: 0.65, green: 1, blue: 0.03)
let violet = Color(red: 0.43, green: 0.21, blue: 1)
let pink = Color(red: 0.94, green: 0.13, blue: 0.85)
let muted = Color(red: 0.63, green: 0.63, blue: 0.69)
let surface = Color(red: 0.075, green: 0.075, blue: 0.095)
let bg = Color(red: 0.027, green: 0.027, blue: 0.045)
struct CategoryTotal: Identifiable { var name: String; var amount: Double; var id: String { name } }
struct MonthTotal: Identifiable { var date: Date; var income: Double; var expense: Double; var id: Date { date } }
let palette: [Color] = [neon, violet, pink, .cyan, .orange, .mint, .indigo, .yellow, .gray]
func catIcon(_ c: String) -> String {
    switch c { case "Продукты": return "cart.fill"; case "Кафе": return "cup.and.saucer.fill"; case "Транспорт": return "car.fill"; case "Покупки": return "bag.fill"; case "Развлечения": return "gamecontroller.fill"; case "Дом": return "house.fill"; case "Здоровье": return "cross.case.fill"; case "Подписки": return "repeat"; case "Зарплата", "Подработка": return "banknote.fill"; case "Подарки": return "gift.fill"; default: return "square.grid.2x2.fill" }
}
func catColor(_ c: String) -> Color { palette[(expenseCategories.firstIndex(of: c) ?? 0) % palette.count] }
func number(_ s: String) -> Double? {
    let clean = s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
    guard let n = Double(clean), n.isFinite, n >= 0.01, n <= 1_000_000_000_000 else { return nil }; return (n * 100).rounded() / 100
}
@MainActor final class Ledger: ObservableObject {
    static let shared = Ledger()
    @Published var data: Snapshot { didSet { persist() } }
    private let url: URL
    @Published var storageError: String?
    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = folder.appendingPathComponent("NeonFinance.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do { data = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url)) }
            catch { data = Snapshot(); storageError = "Не удалось прочитать данные. Проверьте резервную копию." }
        } else { data = Snapshot() }
    }
    func persist() {
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(data).write(to: url, options: [.atomic]) }
        catch { storageError = "Не удалось сохранить данные: \(error.localizedDescription)" }
    }
    func money(_ n: Double) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: "ru_RU"); f.numberStyle = .currency; f.currencyCode = data.currency; f.minimumFractionDigits = 0; f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: abs(n))) ?? "\(abs(n))"
    }
    var balance: Double { data.entries.reduce(0) { $0 + ($1.income ? $1.amount : -$1.amount) } }
    func entries(in month: Date) -> [Entry] { data.entries.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) } }
    func total(_ entries: [Entry], income: Bool) -> Double { entries.filter { $0.income == income }.reduce(0) { $0 + $1.amount } }
    func spent(_ category: String, month: Date = Date()) -> Double { entries(in: month).filter { !$0.income && $0.category == category }.reduce(0) { $0 + $1.amount } }
    var reserved: Double { data.goals.reduce(0) { $0 + $1.saved } }
    func export() -> URL? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("NeonFinance-backup.json")
        do { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; try encoder.encode(data).write(to: file, options: .atomic); return file }
        catch { storageError = error.localizedDescription; return nil }
    }
    func restore(_ file: URL) throws {
        let scoped = file.startAccessingSecurityScopedResource(); defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let candidate = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        guard ["RUB", "USD", "EUR"].contains(candidate.currency), candidate.entries.allSatisfy({ $0.amount.isFinite && $0.amount > 0 }), candidate.goals.allSatisfy({ $0.target.isFinite && $0.target > 0 && $0.saved.isFinite && $0.saved >= 0 }), candidate.limits.allSatisfy({ $0.amount.isFinite && $0.amount > 0 }) else { throw CocoaError(.fileReadCorruptFile) }
        data = candidate
    }
}

// MARK: - Visual system
struct GlowBackground: View {
    var body: some View { ZStack(alignment: .top) { bg; RadialGradient(colors: [violet.opacity(0.20), .clear], center: .topTrailing, startRadius: 0, endRadius: 310); RadialGradient(colors: [pink.opacity(0.06), .clear], center: .bottomLeading, startRadius: 0, endRadius: 270) }.ignoresSafeArea() }
}
struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { VStack(alignment: .leading, spacing: 15) { content }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(surface, in: RoundedRectangle(cornerRadius: 24)).overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.075), lineWidth: 1) } }
}
struct Meter: View {
    var fraction: Double; var colors: [Color] = [violet, pink]
    var body: some View { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.white.opacity(0.075)); Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)).frame(width: g.size.width * min(1, max(0, fraction))) } }.frame(height: 8).animation(.easeInOut(duration: 0.3), value: fraction) }
}
struct SectionHeading: View { var title: String; var subtitle: String? = nil; var body: some View { VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 30, weight: .heavy, design: .default)).tracking(-1); if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(muted) } }.frame(maxWidth: .infinity, alignment: .leading) } }
struct EmptyViewCard: View { var icon: String; var title: String; var detail: String; var body: some View { Panel { VStack(spacing: 10) { Image(systemName: icon).font(.system(size: 28, weight: .medium)).foregroundStyle(neon); Text(title).font(.headline); Text(detail).font(.subheadline).foregroundStyle(muted).multilineTextAlignment(.center) }.frame(maxWidth: .infinity).padding(.vertical, 16) } } }
struct AccentButton: View { var title: String; var action: () -> Void; var body: some View { Button(action: action) { Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(.black).frame(maxWidth: .infinity).padding(.vertical, 16).background(neon, in: RoundedRectangle(cornerRadius: 16)) }.buttonStyle(.plain) } }
struct RoundIcon: View { var symbol: String; var color: Color = neon; var body: some View { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(color).frame(width: 44, height: 44).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14)) } }
struct Screen<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { ZStack { GlowBackground(); ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 18) { content }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 25).frame(maxWidth: 620) }.frame(maxWidth: .infinity) } }
}
struct DeleteIcon: View {
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "trash").font(.system(size: 16, weight: .medium))
                .foregroundStyle(pink).frame(width: 44, height: 44)
                .background(pink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
struct EntryRow: View {
    @EnvironmentObject var ledger: Ledger; var entry: Entry
    var body: some View { HStack(spacing: 12) { RoundIcon(symbol: catIcon(entry.category), color: entry.income ? neon : catColor(entry.category)); VStack(alignment: .leading, spacing: 5) { Text(entry.title).font(.system(size: 15, weight: .semibold)).lineLimit(1); Text("\(entry.category) · \(entry.date.formatted(.dateTime.day().month().locale(Locale(identifier: "ru_RU"))))" + (entry.sberImported == true ? " · Сбер" + (entry.sberCard.map { " •" + $0 } ?? "") : "")).font(.caption).foregroundStyle(muted) }; Spacer(); Text((entry.income ? "+" : "−") + ledger.money(entry.amount)).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(entry.income ? neon : .white).lineLimit(1).minimumScaleFactor(0.65) } }
}
struct MonthPicker: View {
    @Binding var month: Date
    var body: some View { HStack { Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }; Spacer(); Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "ru_RU"))).capitalized).font(.subheadline.weight(.semibold)); Spacer(); Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) } }.foregroundStyle(.white).padding(5).background(surface, in: Capsule()) }
    func shift(_ direction: Int) { month = Calendar.current.date(byAdding: .month, value: direction, to: month) ?? month }
}

enum Tab: String, CaseIterable { case home = "Главная", history = "Операции", goals = "Цели", budget = "Бюджет", stats = "Аналитика"; var icon: String { switch self { case .home: return "square.grid.2x2"; case .history: return "arrow.left.arrow.right"; case .goals: return "target"; case .budget: return "wallet.pass"; case .stats: return "chart.bar.xaxis" } } }
@main @MainActor struct NeonFinanceApp: App { @StateObject private var ledger = Ledger.shared; var body: some Scene { WindowGroup { RootView().environmentObject(ledger).preferredColorScheme(.dark) } } }
struct RootView: View {
    @EnvironmentObject var ledger: Ledger; @State private var tab: Tab = .home; @State private var add = false; @State private var settings = false
    var body: some View { ZStack { switch tab { case .home: HomeView(add: { add = true }, settings: { settings = true }, history: { tab = .history }); case .history: HistoryView(add: { add = true }); case .goals: GoalsView(); case .budget: BudgetView(); case .stats: StatsView() } }.safeAreaInset(edge: .bottom, spacing: 0) { HStack(spacing: 0) { ForEach(Tab.allCases, id: \.self) { item in Button { withAnimation(.easeInOut(duration: 0.18)) { tab = item } } label: { VStack(spacing: 5) { Image(systemName: item.icon).font(.system(size: 21, weight: tab == item ? .semibold : .regular)).frame(height: 26); Text(item.rawValue).font(.system(size: 10, weight: tab == item ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.75) }.foregroundStyle(tab == item ? neon : muted).frame(maxWidth: .infinity).padding(.vertical, 9).background { if tab == item { RoundedRectangle(cornerRadius: 15).fill(neon.opacity(0.09)) } } }.buttonStyle(.plain).accessibilityAddTraits(tab == item ? .isSelected : []) } }.padding(6).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)).overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.09)) }.padding(.horizontal, 12).padding(.bottom, 3) }.sheet(isPresented: $add) { EntryEditor() }.sheet(isPresented: $settings) { SettingsView() }.alert("Хранилище", isPresented: Binding(get: { ledger.storageError != nil }, set: { if !$0 { ledger.storageError = nil } })) { Button("OK") { ledger.storageError = nil } } message: { Text(ledger.storageError ?? "") } }
}
struct HomeView: View {
    @EnvironmentObject var ledger: Ledger; var add: () -> Void; var settings: () -> Void; var history: () -> Void
    @State private var edit: Entry?; @State private var remove: Entry?
    var body: some View { Screen { HStack { VStack(alignment: .leading, spacing: 5) { HStack(spacing: 6) { Circle().fill(neon).frame(width: 7, height: 7); Text("NEON / FINANCE").font(.system(size: 11, weight: .heavy, design: .monospaced)).tracking(2).foregroundStyle(neon) }; Text("Мои финансы").font(.system(size: 31, weight: .heavy)).tracking(-1.3) }; Spacer(); Button(action: settings) { RoundIcon(symbol: "gearshape", color: .white) }.accessibilityLabel("Настройки") }
        VStack(alignment: .leading, spacing: 12) { HStack { Text("ОБЩИЙ БАЛАНС").font(.system(size: 11, weight: .heavy)).tracking(1.7); Spacer(); Image(systemName: "waveform.path.ecg").font(.title2) }; Text((ledger.balance < 0 ? "−" : "") + ledger.money(ledger.balance)).font(.system(size: 44, weight: .black)).tracking(-2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4); HStack { Text("Доступно: " + (ledger.balance - ledger.reserved < 0 ? "−" : "") + ledger.money(ledger.balance - ledger.reserved)).font(.subheadline.weight(.semibold)); Spacer(); Text("LIVE").font(.system(size: 10, weight: .black)).tracking(1).padding(.horizontal, 10).padding(.vertical, 6).foregroundStyle(neon).background(.black, in: Capsule()) } }.foregroundStyle(.black).padding(22).background(LinearGradient(colors: [neon, Color(red: 0.45, green: 0.9, blue: 0.0)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26)).shadow(color: neon.opacity(0.20), radius: 25, y: 8)
        HStack(spacing: 10) { metric("Доходы", ledger.total(ledger.entries(in: Date()), income: true), "arrow.down.left", neon); metric("Расходы", ledger.total(ledger.entries(in: Date()), income: false), "arrow.up.right", pink) }
        AccentButton(title: "+  Добавить операцию", action: add)
        Panel { HStack { Text("Расходы за месяц").font(.headline); Spacer(); Text(Date().formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "ru_RU")))).font(.caption).foregroundStyle(muted) }; let sums = expenseCategories.map { CategoryTotal(name: $0, amount: ledger.spent($0)) }.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }; if sums.isEmpty { Text("Здесь появятся категории ваших расходов.").foregroundStyle(muted).font(.subheadline) } else { let total = sums.reduce(0) { $0 + $1.amount }; ForEach(Array(sums.prefix(3))) { item in VStack(spacing: 8) { HStack { Text(item.name).foregroundStyle(muted); Spacer(); Text(ledger.money(item.amount)).fontWeight(.bold) }.font(.subheadline); Meter(fraction: item.amount / total, colors: [catColor(item.name), catColor(item.name).opacity(0.7)]) } } } }
        HStack { Text("Последние операции").font(.title3.bold()); Spacer(); Button("Все", action: history).font(.subheadline.bold()).foregroundStyle(neon) }
        if ledger.data.entries.isEmpty { EmptyViewCard(icon: "tray", title: "Пока пусто", detail: "Добавьте первый доход или расход.") } else { Panel { ForEach(Array(ledger.data.entries.sorted { $0.date > $1.date }.prefix(4))) { entry in HStack(spacing: 8) { Button { edit = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain); DeleteIcon(label: "Удалить операцию") { remove = entry } } } } }
    }.sheet(item: $edit) { EntryEditor(existing: $0) }
      .alert("Удалить операцию?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { entry in
          Button("Удалить", role: .destructive) { ledger.data.entries.removeAll { $0.id == entry.id }; remove = nil }
          Button("Отмена", role: .cancel) { remove = nil }
      } message: { entry in Text(entry.title + " · " + (entry.income ? "+" : "−") + ledger.money(entry.amount) + ". Баланс будет пересчитан.") }
    }
    func metric(_ title: String, _ amount: Double, _ icon: String, _ color: Color) -> some View { Panel { HStack { Image(systemName: icon).foregroundStyle(color); Spacer() }; Text(title).font(.caption).foregroundStyle(muted); Text(ledger.money(amount)).font(.system(size: 22, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit() } }
}
struct HistoryView: View {
    @EnvironmentObject var ledger: Ledger; var add: () -> Void; @State private var month = Date(); @State private var filter = 0; @State private var query = ""; @State private var edit: Entry?; @State private var remove: Entry?
    var filtered: [Entry] { ledger.entries(in: month).filter { (filter == 0 || (filter == 1 && !$0.income) || (filter == 2 && $0.income)) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.category.localizedCaseInsensitiveContains(query)) }.sorted { $0.date > $1.date } }
    var body: some View { Screen { HStack { SectionHeading(title: "Операции", subtitle: "Все движения денег"); Button(action: add) { RoundIcon(symbol: "plus") } }; MonthPicker(month: $month); HStack { Image(systemName: "magnifyingglass").foregroundStyle(muted); TextField("Поиск по операциям", text: $query) }.padding(14).background(surface, in: RoundedRectangle(cornerRadius: 16)); HStack(spacing: 7) { ForEach(0..<3, id: \.self) { i in let label = ["Все", "Расходы", "Доходы"][i]; Button { filter = i } label: { Text(label).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11).background { if filter == i { Capsule().fill(LinearGradient(colors: [violet, pink], startPoint: .leading, endPoint: .trailing)) } else { Capsule().fill(surface) } } }.buttonStyle(.plain) } }; if filtered.isEmpty { EmptyViewCard(icon: "list.bullet", title: "Нет операций", detail: "Попробуйте изменить период или фильтр.") } else { Panel { ForEach(filtered) { entry in HStack(spacing: 8) { Button { edit = entry } label: { EntryRow(entry: entry) }.buttonStyle(.plain).contextMenu { Button("Изменить", systemImage: "pencil") { edit = entry }; Button("Удалить", systemImage: "trash", role: .destructive) { remove = entry } }; DeleteIcon(label: "Удалить операцию") { remove = entry } }; if entry.id != filtered.last?.id { Divider().overlay(.white.opacity(0.04)) } } } } }.sheet(item: $edit) { EntryEditor(existing: $0) }.alert("Удалить операцию?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { entry in Button("Удалить", role: .destructive) { ledger.data.entries.removeAll { $0.id == entry.id }; remove = nil }; Button("Отмена", role: .cancel) { remove = nil } } message: { _ in Text("Баланс и статистика будут пересчитаны.") } }
}
struct GoalsView: View {
    @EnvironmentObject var ledger: Ledger; @State private var add = false; @State private var edit: Goal?; @State private var funding: Goal?; @State private var remove: Goal?
    var body: some View { Screen { HStack { SectionHeading(title: "Цели", subtitle: "Копите на то, что важно"); Button { add = true } label: { RoundIcon(symbol: "plus") } }; Panel { Text("ОТЛОЖЕНО НА ЦЕЛИ").font(.caption.weight(.heavy)).tracking(1.2).foregroundStyle(muted); Text(ledger.money(ledger.reserved)).font(.system(size: 36, weight: .black)).foregroundStyle(neon).lineLimit(1).minimumScaleFactor(0.5); let target = ledger.data.goals.reduce(0) { $0 + $1.target }; Meter(fraction: target > 0 ? ledger.reserved / target : 0, colors: [neon, .green]); Text("Из " + ledger.money(target)).font(.subheadline).foregroundStyle(muted) }; if ledger.data.goals.isEmpty { EmptyViewCard(icon: "target", title: "Первая цель", detail: "Создайте цель и постепенно откладывайте на неё деньги."); AccentButton(title: "Создать цель") { add = true } }; ForEach(ledger.data.goals) { goal in Panel { HStack { RoundIcon(symbol: goal.symbol, color: violet); VStack(alignment: .leading, spacing: 4) { Text(goal.title).font(.headline); if let date = goal.deadline { Text("До " + date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(muted) } }; Spacer(); Menu { Button("Изменить", systemImage: "pencil") { edit = goal }; Button("Управлять накоплениями", systemImage: "minus.circle") { funding = goal }; Button("Удалить", systemImage: "trash", role: .destructive) { remove = goal } } label: { Image(systemName: "ellipsis").font(.title3).padding(10).foregroundStyle(muted) }; DeleteIcon(label: "Удалить цель") { remove = goal } }; HStack(alignment: .firstTextBaseline) { Text(ledger.money(goal.saved)).font(.title2.bold()); Spacer(); Text("из " + ledger.money(goal.target)).font(.subheadline).foregroundStyle(muted) }; Meter(fraction: goal.saved / goal.target); HStack { Text(goal.saved >= goal.target ? "Цель достигнута!" : "\(Int(min(100, goal.saved / goal.target * 100)))% накоплено").font(.caption.weight(.semibold)).foregroundStyle(goal.saved >= goal.target ? neon : muted); Spacer(); Button { funding = goal } label: { Label("Пополнить", systemImage: "plus.circle.fill").font(.subheadline.bold()).foregroundStyle(neon) } } } } }.sheet(isPresented: $add) { GoalEditor() }.sheet(item: $edit) { GoalEditor(existing: $0) }.sheet(item: $funding) { GoalFunding(goal: $0) }.alert("Удалить цель?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { goal in Button("Удалить", role: .destructive) { ledger.data.goals.removeAll { $0.id == goal.id }; remove = nil }; Button("Отмена", role: .cancel) { remove = nil } } message: { _ in Text("Деньги, отложенные на цель, снова станут доступны.") } }
}
struct BudgetView: View {
    @EnvironmentObject var ledger: Ledger; @State private var add = false; @State private var edit: Limit?; @State private var remove: Limit?
    var body: some View { Screen { HStack { SectionHeading(title: "Бюджет", subtitle: "Лимиты на текущий месяц"); Button { add = true } label: { RoundIcon(symbol: "plus") } }; let limit = ledger.data.limits.reduce(0) { $0 + $1.amount }; let used = ledger.data.limits.reduce(0) { $0 + ledger.spent($1.category) }; Panel { Text("ИСПОЛЬЗОВАНО ИЗ ЛИМИТОВ").font(.caption.bold()).tracking(1.1).foregroundStyle(muted); Text(ledger.money(used)).font(.system(size: 35, weight: .black)).foregroundStyle(used > limit ? pink : neon); Text("Из " + ledger.money(limit)).foregroundStyle(muted).font(.subheadline); Meter(fraction: limit > 0 ? used / limit : 0, colors: used > limit ? [pink, .red] : [violet, pink]) }; if ledger.data.limits.isEmpty { EmptyViewCard(icon: "wallet.pass", title: "Создайте бюджет", detail: "Ограничьте траты на продукты, развлечения и другие категории."); AccentButton(title: "Добавить лимит") { add = true } }; ForEach(ledger.data.limits) { item in let used = ledger.spent(item.category); Panel { HStack { RoundIcon(symbol: catIcon(item.category), color: catColor(item.category)); VStack(alignment: .leading, spacing: 4) { Text(item.category).font(.headline); Text("Лимит: " + ledger.money(item.amount)).font(.caption).foregroundStyle(muted) }; Spacer(); Menu { Button("Изменить", systemImage: "pencil") { edit = item }; Button("Удалить", systemImage: "trash", role: .destructive) { remove = item } } label: { Image(systemName: "ellipsis").padding(10).foregroundStyle(muted) }; DeleteIcon(label: "Удалить лимит") { remove = item } }; HStack { Text(ledger.money(used)).font(.title3.bold()); Spacer(); Text(used > item.amount ? "Перерасход" : "Осталось " + ledger.money(item.amount - used)).font(.caption.weight(.semibold)).foregroundStyle(used > item.amount ? pink : neon) }; Meter(fraction: used / item.amount, colors: used > item.amount ? [pink, .red] : [catColor(item.category), violet]) } } }.sheet(isPresented: $add) { LimitEditor() }.sheet(item: $edit) { LimitEditor(existing: $0) }.alert("Удалить лимит?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { item in Button("Удалить", role: .destructive) { ledger.data.limits.removeAll { $0.id == item.id }; remove = nil }; Button("Отмена", role: .cancel) { remove = nil } } message: { _ in Text("История операций сохранится.") } }
}
struct StatsView: View {
    @EnvironmentObject var ledger: Ledger; @State private var month = Date()
    var body: some View { Screen { SectionHeading(title: "Аналитика", subtitle: "Понимайте, куда уходят деньги"); MonthPicker(month: $month); let entries = ledger.entries(in: month); let income = ledger.total(entries, income: true); let spend = ledger.total(entries, income: false); let sum = income - spend; Panel { Text("ИТОГ ПЕРИОДА").font(.caption.bold()).tracking(1.4).foregroundStyle(muted); Text((sum < 0 ? "−" : "+") + ledger.money(sum)).font(.system(size: 38, weight: .black)).foregroundStyle(sum < 0 ? pink : neon).lineLimit(1).minimumScaleFactor(0.5); HStack { Text("Доходы"); Spacer(); Text(ledger.money(income)).bold() }.font(.subheadline); Meter(fraction: max(income, spend) > 0 ? income / max(income, spend) : 0, colors: [neon, .green]); HStack { Text("Расходы"); Spacer(); Text(ledger.money(spend)).bold() }.font(.subheadline); Meter(fraction: max(income, spend) > 0 ? spend / max(income, spend) : 0) }; Panel { Text("Динамика за 6 месяцев").font(.headline); TrendView(month: month); HStack { Circle().fill(neon).frame(width: 8, height: 8); Text("Доходы"); Circle().fill(pink).frame(width: 8, height: 8); Text("Расходы") }.font(.caption).foregroundStyle(muted) }; Panel { Text("Структура расходов").font(.headline); let sums = expenseCategories.map { CategoryTotal(name: $0, amount: ledger.spent($0, month: month)) }.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }; if sums.isEmpty { Text("За этот месяц расходов пока нет.").font(.subheadline).foregroundStyle(muted) } else { GeometryReader { geo in HStack(spacing: 0) { ForEach(sums) { item in Rectangle().fill(catColor(item.name)).frame(width: geo.size.width * item.amount / spend) } }.clipShape(Capsule()) }.frame(height: 12); ForEach(sums) { item in HStack { Circle().fill(catColor(item.name)).frame(width: 9, height: 9); Text(item.name).font(.subheadline); Spacer(); Text("\(Int((item.amount / spend * 100).rounded()))%").font(.caption).foregroundStyle(muted); Text(ledger.money(item.amount)).font(.subheadline.bold()) } } } } } }
}
struct TrendView: View {
    @EnvironmentObject var ledger: Ledger; var month: Date
    var body: some View { let dates = (-5...0).compactMap { Calendar.current.date(byAdding: .month, value: $0, to: month) }; let values = dates.map { date in MonthTotal(date: date, income: ledger.total(ledger.entries(in: date), income: true), expense: ledger.total(ledger.entries(in: date), income: false)) }; let maxValue = max(1, values.map { max($0.income, $0.expense) }.max() ?? 1); HStack(alignment: .bottom, spacing: 7) { ForEach(values) { item in VStack(spacing: 8) { HStack(alignment: .bottom, spacing: 4) { RoundedRectangle(cornerRadius: 4).fill(neon).frame(height: max(2, 112 * item.income / maxValue)); RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [violet, pink], startPoint: .bottom, endPoint: .top)).frame(height: max(2, 112 * item.expense / maxValue)) }.frame(height: 115, alignment: .bottom); Text(item.date.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "ru_RU")))).font(.system(size: 10)).foregroundStyle(muted).lineLimit(1) }.frame(maxWidth: .infinity) } } }
}

// MARK: - Editors
struct EditorShell<Content: View>: View {
    @Environment(\.dismiss) var dismiss; var title: String; @ViewBuilder var content: Content
    var body: some View { NavigationStack { Screen { content }.navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() }.foregroundStyle(neon) } } }.preferredColorScheme(.dark) }
}
struct Field: View { var title: String; var placeholder: String; @Binding var value: String; var numeric = false; var body: some View { VStack(alignment: .leading, spacing: 7) { Text(title).font(.caption.weight(.semibold)).foregroundStyle(muted); TextField(placeholder, text: $value).keyboardType(numeric ? .decimalPad : .default).font(.title3.weight(.semibold)).padding(15).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 13)) } } }
struct EntryEditor: View {
    @EnvironmentObject var ledger: Ledger; @Environment(\.dismiss) var dismiss; var existing: Entry? = nil; @State private var title = ""; @State private var amount = ""; @State private var category = expenseCategories[0]; @State private var date = Date(); @State private var income = false
    var body: some View { EditorShell(title: existing == nil ? "Новая операция" : "Изменить операцию") { HStack { ForEach([false, true], id: \.self) { type in Button { if income != type { income = type; category = (type ? incomeCategories : expenseCategories)[0] } } label: { Text(type ? "Доход" : "Расход").font(.headline).frame(maxWidth: .infinity).padding(13).foregroundStyle(income == type ? .black : .white).background(income == type ? neon : surface, in: Capsule()) }.buttonStyle(.plain) } }; Panel { Field(title: "Сумма", placeholder: "0", value: $amount, numeric: true); Field(title: "Название (необязательно)", placeholder: "Например, кофе", value: $title); Picker("Категория", selection: $category) { ForEach(income ? incomeCategories : expenseCategories, id: \.self) { Text($0) } }.tint(neon); DatePicker("Дата", selection: $date, displayedComponents: .date).tint(neon) }; AccentButton(title: "Сохранить") { guard let amount = number(amount) else { return }; let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines); let entry = Entry(id: existing?.id ?? UUID(), title: cleaned.isEmpty ? category : cleaned, amount: amount, category: category, date: date, income: income, sberImported: existing?.sberImported, sberCard: existing?.sberCard); if let index = ledger.data.entries.firstIndex(where: { $0.id == entry.id }) { ledger.data.entries[index] = entry } else { ledger.data.entries.append(entry) }; dismiss() }.opacity(number(amount) == nil ? 0.4 : 1).disabled(number(amount) == nil) }.onAppear { if let existing { title = existing.title; amount = String(existing.amount); category = existing.category; date = existing.date; income = existing.income } } }
}
struct GoalEditor: View {
    @EnvironmentObject var ledger: Ledger; @Environment(\.dismiss) var dismiss; var existing: Goal? = nil; @State private var title = ""; @State private var target = ""; @State private var symbol = symbols[0]; @State private var withDate = false; @State private var deadline = Date()
    var valid: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && number(target) != nil }
    var body: some View { EditorShell(title: existing == nil ? "Новая цель" : "Изменить цель") { Panel { Field(title: "Название", placeholder: "Путешествие", value: $title); Field(title: "Сколько нужно накопить", placeholder: "0", value: $target, numeric: true); Text("Иконка").font(.caption).foregroundStyle(muted); LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) { ForEach(symbols, id: \.self) { item in Button { symbol = item } label: { Image(systemName: item).font(.title2).foregroundStyle(symbol == item ? .black : muted).frame(maxWidth: .infinity).frame(height: 49).background(symbol == item ? neon : .white.opacity(0.06), in: RoundedRectangle(cornerRadius: 13)) }.buttonStyle(.plain) } }; Toggle("Указать срок", isOn: $withDate).tint(violet); if withDate { DatePicker("До", selection: $deadline, displayedComponents: .date).tint(neon) } }; AccentButton(title: "Сохранить цель") { guard let target = number(target), valid else { return }; let goal = Goal(id: existing?.id ?? UUID(), title: title.trimmingCharacters(in: .whitespacesAndNewlines), target: target, saved: existing?.saved ?? 0, symbol: symbol, deadline: withDate ? deadline : nil); if let index = ledger.data.goals.firstIndex(where: { $0.id == goal.id }) { ledger.data.goals[index] = goal } else { ledger.data.goals.append(goal) }; dismiss() }.opacity(valid ? 1 : 0.4).disabled(!valid) }.onAppear { if let existing { title = existing.title; target = String(existing.target); symbol = existing.symbol; withDate = existing.deadline != nil; deadline = existing.deadline ?? Date() } } }
}
struct GoalFunding: View {
    @EnvironmentObject var ledger: Ledger; @Environment(\.dismiss) var dismiss; var goal: Goal; @State private var amount = ""; @State private var withdraw = false
    var available: Double { max(0, ledger.balance - ledger.reserved) }; var valid: Bool { guard let n = number(amount) else { return false }; return n <= (withdraw ? goal.saved : available) }
    var body: some View { EditorShell(title: goal.title) { Panel { Text("Накоплено: " + ledger.money(goal.saved)).font(.title2.bold()).foregroundStyle(neon); Picker("Действие", selection: $withdraw) { Text("Пополнить").tag(false); Text("Снять").tag(true) }.pickerStyle(.segmented); Field(title: "Сумма", placeholder: "0", value: $amount, numeric: true); Text(withdraw ? "Можно снять: " + ledger.money(goal.saved) : "Свободный баланс: " + ledger.money(available)).font(.caption).foregroundStyle(muted); Text("Перевод в цель резервирует деньги, но не считается расходом.").font(.caption).foregroundStyle(muted) }; AccentButton(title: withdraw ? "Снять" : "Пополнить") { guard let n = number(amount), valid, let index = ledger.data.goals.firstIndex(where: { $0.id == goal.id }) else { return }; ledger.data.goals[index].saved += withdraw ? -n : n; dismiss() }.opacity(valid ? 1 : 0.4).disabled(!valid) } }
}
struct LimitEditor: View {
    @EnvironmentObject var ledger: Ledger; @Environment(\.dismiss) var dismiss; var existing: Limit? = nil; @State private var category = ""; @State private var amount = ""
    var categories: [String] { expenseCategories.filter { c in c == existing?.category || !ledger.data.limits.contains(where: { $0.category == c }) } }; var valid: Bool { categories.contains(category) && number(amount) != nil }
    var body: some View { EditorShell(title: existing == nil ? "Новый лимит" : "Изменить лимит") { Panel { if categories.isEmpty { Text("Все категории уже имеют лимиты.").foregroundStyle(muted) } else { Picker("Категория", selection: $category) { ForEach(categories, id: \.self) { Text($0) } }.tint(neon) }; Field(title: "Лимит в месяц", placeholder: "0", value: $amount, numeric: true); Text("Лимит автоматически применяется к каждому месяцу.").font(.caption).foregroundStyle(muted) }; AccentButton(title: "Сохранить") { guard let amount = number(amount), valid else { return }; let item = Limit(id: existing?.id ?? UUID(), category: category, amount: amount); if let index = ledger.data.limits.firstIndex(where: { $0.id == item.id }) { ledger.data.limits[index] = item } else { ledger.data.limits.append(item) }; dismiss() }.opacity(valid ? 1 : 0.4).disabled(!valid) }.onAppear { category = existing?.category ?? categories.first ?? ""; if let existing { amount = String(existing.amount) } } }
}
struct SettingsView: View {
    @EnvironmentObject var ledger: Ledger; @State private var backup: URL?; @State private var importing = false; @State private var reset = false; @State private var confirmImport = false; @State private var importError: String?; @State private var pendingURL: URL?
    var body: some View { EditorShell(title: "Настройки") { SberSettingsPanel(); Panel { Text("Валюта").font(.headline); Picker("Валюта", selection: $ledger.data.currency) { Text("Рубли (₽)").tag("RUB"); Text("Доллары ($)").tag("USD"); Text("Евро (€)").tag("EUR") }.tint(neon).disabled(!ledger.data.entries.isEmpty || !ledger.data.goals.isEmpty || !ledger.data.limits.isEmpty); Text("Валюту можно выбрать до ввода данных. Конвертация не выполняется.").font(.caption).foregroundStyle(muted) }; Panel { Text("Ваши данные").font(.headline); Button { backup = ledger.export() } label: { Label("Подготовить резервную копию", systemImage: "square.and.arrow.up").foregroundStyle(neon) }; if let backup { ShareLink(item: backup) { Label("Поделиться файлом JSON", systemImage: "square.and.arrow.up.on.square").foregroundStyle(neon) } }; Button { importing = true } label: { Label("Восстановить из копии", systemImage: "square.and.arrow.down").foregroundStyle(neon) }; Divider(); Button(role: .destructive) { reset = true } label: { Label("Очистить все данные", systemImage: "trash") }; Text("Данные сохраняются на iPhone. Импорт Сбербанка выполняется локально через «Команды». Прямого подключения к банковскому счёту нет.").font(.caption).foregroundStyle(muted) }; Panel { Text("NEON / FINANCE").font(.system(.headline, design: .monospaced)).foregroundStyle(neon); Text("Версия 1.4 · Локальный учёт финансов").font(.caption).foregroundStyle(muted) } }.fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in switch result { case .success(let url): pendingURL = url; confirmImport = true; case .failure(let e): importError = e.localizedDescription } }.confirmationDialog("Заменить текущие данные резервной копией?", isPresented: $confirmImport, titleVisibility: .visible) { Button("Восстановить", role: .destructive) { if let url = pendingURL { do { try ledger.restore(url); backup = nil } catch { importError = error.localizedDescription } }; pendingURL = nil } }.confirmationDialog("Удалить все операции, цели и бюджеты?", isPresented: $reset, titleVisibility: .visible) { Button("Удалить всё", role: .destructive) { ledger.data = Snapshot(); backup = nil } }.alert("Ошибка импорта", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) { Button("OK") { importError = nil } } message: { Text(importError ?? "") } }
}


// MARK: - Sber SMS import
struct SberCard: Codable {
    var balance: Double
    var date: Date
}
struct SberState: Codable {
    var enabled = false
    var recent: [String: Date] = [:]
    var cards: [String: SberCard] = [:]
    var lastImport: Date? = nil
}
struct SberOperation {
    var amount: Double
    var income: Bool
    var title: String
    var category: String
    var card: String?
    var balance: Double?
}
enum SberSMS {
    static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { index in
            guard let r = Range(m.range(at: index), in: text) else { return "" }
            return String(text[r])
        }
    }
    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "\u{202f}", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static let digits = #"(?:\d{1,3}(?: \d{3})+|\d+)(?:[.,]\d{1,2})?"#
    static let currency = #"\s*(?:₽|руб(?:лей|ля|ль)?\.?|р\.?|RUB|R)(?![\p{L}])"#
    static func category(_ text: String, income: Bool) -> String {
        if income { return match(#"зарплат|аванс|заработн"#, text) == nil ? "Другое" : "Зарплата" }
        let rules: [(String, String)] = [
            (#"пят[её]рочка|магнит|перекр[её]сток|лента|вкусвилл|дикси|ашан|окей|самокат|lavka|perekrestok|magnit|grocery|supermarket"#, "Продукты"),
            (#"кофе|coffee|cafe|кафе|ресторан|бургер|burger|kfc|ростикс|dodo|додо|pizza"#, "Кафе"),
            (#"такси|taxi|метро|metro|бензин|азс|fuel|parking|парковк|транспорт|ржд|rzd"#, "Транспорт"),
            (#"аптек|pharma|клиник|здоровье"#, "Здоровье"),
            (#"ozon|wildberries|вайлдберриз|озон|market|маркет"#, "Покупки"),
            (#"steam|кинопоиск|кинотеатр|cinema|game"#, "Развлечения"),
            (#"подписка|subscription|apple\.com/bill|spotify"#, "Подписки"),
            (#"жкх|электроэнерг|коммуналь"#, "Дом")
        ]
        return rules.first { match($0.0, text) != nil }?.1 ?? "Другое"
    }
    static func parse(_ raw: String) -> SberOperation? {
        guard raw.count <= 2000 else { return nil }
        let text = normalize(raw)
        guard !text.isEmpty,
              match(#"\b(?:код|пароль|otp|pin|cvv|cvc)\b|не сообщайте|не называйте|подтвердите|для подтверждения|отказ|отклон[её]н|не выполнен|не соверш[её]н|не прош[её]л|не удалось|недостаточно|не хватает|ожидает подтверждения|отмен[её]н|заблокирован|запрос на перевод|перевод между своими|между вашими счетами"#, text) == nil else { return nil }
        // Split off balance before looking for the transaction amount.
        let balancePattern = #"(?:баланс|остаток|доступно)\s*:?\s*(-?"# + digits + ")" + currency
        let balanceText = match(balancePattern, text)?[1]
        let balance = balanceText.flatMap { Double($0.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")) }.flatMap { $0.isFinite && abs($0) <= 1_000_000_000_000 ? $0 : nil }
        let balanceRegex = try? NSRegularExpression(pattern: #"(?i)\b(?:баланс|остаток|доступно)\s*:?"#)
        let balanceRange = balanceRegex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).flatMap { Range($0.range, in: text) }
        let operationText = balanceRange.map { String(text[..<$0.lowerBound]) } ?? text
        let card = match(#"(?:карта|сч[её]т|mir|мир|visa|mastercard|maestro|ecmc|mcard|[••*]{1,})\s*[*•-]*\s*(\d{4})(?!\d)"#, text)?[1]
        // Prefer explicit direction markers; plain Sber transfer means outgoing.
        let incoming = #"(?<![\p{L}])(?:зачисление|пополнение|поступление|возврат|входящий перевод|перевод от|получен перевод|получили перевод|вам перевели|вам поступил перевод|зачислено|поступило)(?![\p{L}])"#
        let outgoing = #"(?<![\p{L}])(?:покупка|оплата|списание|снятие наличных|выдача наличных|исходящий перевод|перевод получателю|отправлен перевод|вы перевели|списано)(?![\p{L}])"#
        let transfer = #"(?<![\p{L}])перевод(?: по СБП)?(?![\p{L}])"#
        let action = "(?:" + incoming + "|" + outgoing + "|" + transfer + ")"
        let signedAmount = #"([+−–-]?\s*"# + digits + ")"
        guard let actionText = match(action, operationText)?.first,
              let parts = match(action + #"\s*:?\s*(?:на сумму\s*)?"# + signedAmount + currency + #"(.*)$"#, operationText)
                ?? match(action + #"[^₽]{0,80}?\s"# + signedAmount + currency + #"(.*)$"#, operationText)
        else { return nil }
        let amountText = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let positiveSign = amountText.hasPrefix("+")
        let negativeSign = amountText.hasPrefix("-") || amountText.hasPrefix("−") || amountText.hasPrefix("–")
        let explicitIncome = match(incoming, operationText) != nil
        let explicitExpense = match(outgoing, operationText) != nil
        let isTransfer = match(transfer, operationText) != nil
        let fromSender = isTransfer && (match(#"^\s*[:;.,-]?\s*(?:от(?![\p{L}])|отправитель\s*:)"#, parts[2]) != nil || match(#"перевод(?: по СБП)?\s+от(?![\p{L}])"#, operationText) != nil)
        let toRecipient = isTransfer && (match(#"^\s*[:;.,-]?\s*(?:кому\s*:|получатель\s*:|получателю(?![\p{L}])|для(?![\p{L}]))"#, parts[2]) != nil || match(#"перевод(?: по СБП)?\s+(?:с вашей карты|получателю|в пользу)"#, operationText) != nil)
        let incomingEvidence = positiveSign || explicitIncome || fromSender
        let outgoingEvidence = negativeSign || explicitExpense || toRecipient
        // Sber's plain "Перевод <amount>" SMS denotes an outgoing transfer
        // when there is no sender marker or other explicit incoming evidence.
        // Conflicting direction indicators are still rejected.
        guard !(incomingEvidence && outgoingEvidence) else { return nil }
        guard incomingEvidence || outgoingEvidence || isTransfer else { return nil }
        let income = incomingEvidence
        let magnitude = amountText.trimmingCharacters(in: CharacterSet(charactersIn: "+−–- "))
        guard let amount = number(magnitude) else { return nil }
        var merchant = parts[2].trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":;.,-")))
        merchant = merchant.replacingOccurrences(of: #"^\d{1,2}[.:]\d{2}(?:[.:]\d{2,4})?\s*"#, with: "", options: .regularExpression)
        if merchant.count > 70 { merchant = String(merchant.prefix(70)) }
        let title = merchant.isEmpty ? "Сбер · " + actionText.capitalized : merchant
        return SberOperation(amount: amount, income: income, title: title, category: category(merchant, income: income), card: card, balance: balance)
    }
}
@MainActor extension Ledger {
    func importSberSMS(_ text: String) -> String {
        guard data.currency == "RUB" else { return "Импорт доступен только для рублёвого учёта." }
        guard storageError == nil else { return "Ошибка чтения хранилища. Импорт остановлен." }
        guard var state = data.sber, state.enabled else { return "Включите импорт Сбера в настройках." }
        guard let operation = SberSMS.parse(text) else { return "Пропущено: нет подтверждённой операции." }
        let now = Date()
        let fingerprint = SHA256.hash(data: Data(SberSMS.normalize(text).lowercased().utf8)).map { String(format: "%02x", $0) }.joined()
        // Identical SMS with a balance: deduplicate for 24 hours; without a balance: 2 minutes.
        let window: TimeInterval = operation.balance == nil ? 120 : 86400
        state.recent = state.recent.filter { now.timeIntervalSince($0.value) < 86400 }
        if let seen = state.recent[fingerprint], now.timeIntervalSince(seen) < window { return "Повторная SMS пропущена." }
        state.recent[fingerprint] = now
        if let card = operation.card, let balance = operation.balance {
            state.cards[card] = SberCard(balance: balance, date: now)
        }
        state.lastImport = now
        var next = data
        next.entries.append(Entry(title: operation.title, amount: operation.amount, category: operation.category, date: now, income: operation.income, sberImported: true, sberCard: operation.card))
        next.sber = state
        data = next
        if storageError != nil { return "Ошибка сохранения операции." }
        return "Добавлено: " + (operation.income ? "+" : "−") + money(operation.amount)
    }
}
struct ImportSberSMSIntent: AppIntent {
    static var title: LocalizedStringResource = "Импорт SMS Сбербанк"
    static var description = IntentDescription("Добавляет подтверждённую операцию из SMS 900 в Neon Finance. Не сохраняет SMS целиком.")
    static var openAppWhenRun = false
    @Parameter(title: "Текст SMS") var sms: String
    static var parameterSummary: some ParameterSummary { Summary("Импортировать \(\.$sms)") }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: Ledger.shared.importSberSMS(sms))
    }
}
struct SberSettingsPanel: View {
    @EnvironmentObject var ledger: Ledger
    @State private var test = ""
    @State private var result: String?
    var body: some View {
        Panel {
            HStack {
                RoundIcon(symbol: "building.columns.fill")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Сбербанк").font(.headline)
                    Text("SMS с номера 900").font(.caption).foregroundStyle(muted)
                }
                Spacer()
            }
            Toggle("Автоимпорт", isOn: Binding(get: { ledger.data.sber?.enabled ?? false }, set: { value in
                var state = ledger.data.sber ?? SberState()
                state.enabled = value
                ledger.data.sber = state
            })).tint(neon).disabled(ledger.data.currency != "RUB")
            Text("Настройте один раз в приложении «Команды»: Автоматизация → Сообщение → Отправитель 900 → Запускать немедленно → Новая автоматизация → Neon Finance → Импорт SMS Сбербанк. В поле «Текст SMS» передайте текст полученного сообщения (входные данные автоматизации).").font(.caption).foregroundStyle(muted)
            Text("Уведомления об отказах, недостатке средств, отмене и коды подтверждения пропускаются. SMS целиком не сохраняются и не отправляются на сервер.").font(.caption).foregroundStyle(muted)
            if let last = ledger.data.sber?.lastImport { Text("Последний импорт: " + last.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(neon) }
            if let cards = ledger.data.sber?.cards, !cards.isEmpty {
                Divider()
                Text("Последние остатки из SMS").font(.subheadline.bold())
                ForEach(cards.keys.sorted(), id: \.self) { key in
                    if let item = cards[key] {
                        HStack { Text("••" + key); Spacer(); Text((item.balance < 0 ? "−" : "") + ledger.money(item.balance)).bold() }
                        Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(muted)
                    }
                }
                Text("Это справочные остатки, а не онлайн-баланс. Они не суммируются с общим балансом приложения.").font(.caption).foregroundStyle(muted)
            }
            Divider()
            Text("Проверка распознавания").font(.subheadline.bold())
            TextField("Вставьте пример SMS без кодов", text: $test, axis: .vertical)
                .lineLimit(2...5).padding(10).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            Button("Проверить без сохранения") {
                if let op = SberSMS.parse(test) {
                    result = (op.income ? "+" : "−") + ledger.money(op.amount) + " · " + op.category + " · " + op.title
                } else { result = "Пропущено: нет подтверждённой операции." }
                test = ""
            }.foregroundStyle(neon).disabled(test.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let result { Text(result).font(.caption).foregroundStyle(muted) }
        }
    }
}
