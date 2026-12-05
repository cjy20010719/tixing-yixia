import SwiftUI

private func decimalString(_ value: Double) -> String {
    value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...3)))
}

struct PortionPicker: View {
    @Binding var milliliters: Int
    @Binding var cupSize: Int
    @Binding var usesCups: Bool
    let accent: Color
    @State private var mlText: String
    @State private var cupsText: String
    @State private var sizeText: String

    init(milliliters: Binding<Int>, cupSize: Binding<Int>, usesCups: Binding<Bool>, accent: Color) {
        _milliliters = milliliters
        _cupSize = cupSize
        _usesCups = usesCups
        self.accent = accent
        _mlText = State(initialValue: String(milliliters.wrappedValue))
        _sizeText = State(initialValue: String(cupSize.wrappedValue))
        _cupsText = State(initialValue: decimalString(Double(milliliters.wrappedValue) / Double(max(1, cupSize.wrappedValue))))
    }

    private func calculate() {
        if usesCups {
            let quantity = Double(cupsText.replacingOccurrences(of: ",", with: ".")) ?? 0
            let size = Int(sizeText) ?? 0
            cupSize = (1...100_000).contains(size) ? size : 0
            let total = quantity * Double(cupSize)
            milliliters = total.isFinite && (0.5...1_000_000).contains(total) ? Int(total.rounded()) : 0
        } else {
            let amount = Int(mlText) ?? 0
            milliliters = (1...1_000_000).contains(amount) ? amount : 0
        }
    }

    private func option(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(selected ? accent.opacity(0.25) : secondarySurface, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? accent : softLine, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("计量单位", selection: $usesCups) {
                Text("毫升").tag(false)
                Text("杯").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 135)
                .onChange(of: usesCups) { _, cups in
                    if cups {
                        if cupSize < 1 { cupSize = 250 }
                        sizeText = String(cupSize)
                        cupsText = decimalString(Double(max(1, milliliters)) / Double(cupSize))
                    } else { mlText = String(milliliters) }
                }
            HStack(spacing: 6) {
                if usesCups {
                    ForEach([0.5, 1, 1.5, 2], id: \.self) { n in
                        option("\(decimalString(n)) 杯", selected: Double(cupsText) == n) {
                            cupsText = decimalString(n)
                        }
                    }
                } else {
                    ForEach([150, 250, 350, 500], id: \.self) { n in
                        option("\(n)", selected: milliliters == n) { mlText = String(n) }
                    }
                }
            }
            HStack(spacing: 6) {
                if usesCups {
                    TextField("1", text: $cupsText).frame(width: 47).accessibilityLabel("杯数")
                    Text("杯 × 每杯")
                    TextField("250", text: $sizeText).frame(width: 60).accessibilityLabel("每杯毫升数")
                    Text("mL")
                    Text("= \(milliliters) mL").foregroundStyle(ink).fontWeight(.semibold)
                } else {
                    Text("实际饮用")
                    TextField("250", text: $mlText).frame(width: 78).accessibilityLabel("实际毫升数")
                    Text("mL")
                }
            }.textFieldStyle(.roundedBorder).font(.system(size: 12)).foregroundStyle(mutedInk)
            .onChange(of: mlText) { _, _ in if !usesCups { calculate() } }
            .onChange(of: cupsText) { _, _ in if usesCups { calculate() } }
            .onChange(of: sizeText) { _, _ in if usesCups { calculate() } }
        }.foregroundStyle(ink)
    }
}

struct DrinkSheet: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var favorites: QuickDrinks
    let onClose: () -> Void
    private let entryID: UUID?
    @State private var drink: DrinkKind
    @State private var amount: Int
    @State private var cup: Int
    @State private var usesCups: Bool
    @State private var consumedAt: Date
    @State private var saveError = ""

    init(store: ReminderStore, initialDrink: DrinkKind, editing: WaterEntry? = nil,
         favorites: QuickDrinks = .shared, onClose: @escaping () -> Void) {
        self.store = store
        self.favorites = favorites
        self.onClose = onClose
        entryID = editing?.id
        _drink = State(initialValue: editing?.drink ?? initialDrink)
        _consumedAt = State(initialValue: editing?.date ?? store.now)
        let lastCup = UserDefaults.standard.integer(forKey: "mellow.lastCup")
        let lastAmount = UserDefaults.standard.integer(forKey: "mellow.lastAmount")
        _cup = State(initialValue: editing?.cupSizeML ?? (lastCup > 0 ? lastCup : 250))
        _amount = State(initialValue: editing?.milliliters ?? (lastAmount > 0 ? lastAmount : 250))
        let lastUsesCups = UserDefaults.standard.object(forKey: "mellow.lastUsesCups") as? Bool ?? true
        _usesCups = State(initialValue: editing.map { $0.cupSizeML != nil } ?? lastUsesCups)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(entryID == nil ? "记一杯" : "编辑饮用记录", systemImage: "drop").font(.system(size: 23, weight: .semibold))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.system(size: 21)).foregroundStyle(mutedInk) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("喝了什么").fontWeight(.semibold)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(DrinkKind.allCases, id: \.self) { type in
                        Button { drink = type } label: {
                            Label(drinkName(type), systemImage: drinkIcon(type)).frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(drink == type ? Color(hex: store.accentHex).opacity(0.24) : secondarySurface, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(drink == type ? Color(hex: store.accentHex) : softLine))
                        }.buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 11) {
                Text("喝了多少").fontWeight(.semibold)
                PortionPicker(milliliters: $amount, cupSize: $cup, usesCups: $usesCups, accent: Color(hex: store.accentHex))
            }
            DatePicker("饮用时间", selection: $consumedAt, in: ...max(consumedAt, store.now), displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.field).font(.system(size: 13, weight: .semibold))
            favoriteControls
            Divider()
            if !saveError.isEmpty { Text(saveError).foregroundStyle(.red).font(.system(size: 12)) }
            HStack {
                Text("\(drinkName(drink)) · \(amount) mL").fontWeight(.medium).foregroundStyle(mutedInk)
                Spacer()
                Button(entryID == nil ? "保存记录" : "保存修改", action: save)
                    .buttonStyle(ActionPill()).disabled(amount < 1 || consumedAt > store.now)
            }
        }.padding(22).frame(width: 390).foregroundStyle(ink).background(milk)
    }

    private var favoriteControls: some View {
        let size = usesCups ? cup : nil
        let favorite = favorites.match(drink, milliliters: amount, cupSizeML: size)
        return HStack {
            Button {
                if let favorite { favorites.remove(favorite.id) }
                else { favorites.add(drink, milliliters: amount, cupSizeML: size) }
            } label: {
                Label(favorite == nil ? "收藏到菜单栏" : "取消菜单栏收藏", systemImage: favorite == nil ? "star" : "star.fill")
            }.buttonStyle(.plain).disabled(amount < 1)
            Spacer()
            Menu {
                Section("移除常用饮品") {
                    ForEach(favorites.items) { item in
                        Button("移除 " + item.title, role: .destructive) { favorites.remove(item.id) }
                    }
                }
            } label: { Text("管理收藏（\(favorites.items.count)）") }
            .menuStyle(.borderlessButton).fixedSize().disabled(favorites.items.isEmpty)
        }.font(.system(size: 12, weight: .medium))
    }

    private func save() {
        guard amount > 0, consumedAt <= store.now else { return }
        if let entryID {
            guard store.updateWaterEntry(entryID, milliliters: amount, drink: drink,
                                        cupSizeML: usesCups ? cup : nil, at: consumedAt) else {
                saveError = "这条记录已发生变化，请重新打开。"
                return
            }
        } else {
            store.logWater(amount, drink: drink, cupSizeML: usesCups ? cup : nil, at: consumedAt)
            UserDefaults.standard.set(cup, forKey: "mellow.lastCup")
            UserDefaults.standard.set(amount, forKey: "mellow.lastAmount")
            UserDefaults.standard.set(usesCups, forKey: "mellow.lastUsesCups")
        }
        onClose()
    }
}
