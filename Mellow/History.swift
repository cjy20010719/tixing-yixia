import SwiftUI

struct DrinkHistory: View {
    @ObservedObject var store: ReminderStore
    let add: () -> Void
    @State private var filter: DrinkKind?
    @State private var deletion: WaterEntry?
    @State private var editing: WaterEntry?

    private var accent: Color { Color(hex: store.accentHex) }
    private var days: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: store.now)
        return (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    private func dayName(_ day: Date) -> String {
        Calendar.current.isDate(day, inSameDayAs: store.now) ? "今天" :
            day.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day())
    }

    var body: some View {
        let calendar = Calendar.current
        let filtered = store.waterEntries.filter { filter == nil || $0.drink == filter }
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.date) }
        let totals = days.map { grouped[$0]?.reduce(0) { $0 + $1.milliliters } ?? 0 }
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 11) {
                    Label(filter.map { "今日" + drinkName($0) } ?? "今日饮用总量", systemImage: drinkIcon(filter ?? .water))
                        .font(.system(size: 13, weight: .medium))
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(totals.last ?? 0)").font(.system(size: 42, weight: .medium, design: .rounded))
                        Text("mL").fontWeight(.medium).foregroundStyle(mutedInk)
                    }
                    Text("共 \(grouped[days.last ?? store.now]?.count ?? 0) 次记录").font(.system(size: 12)).foregroundStyle(mutedInk)
                }.padding(20).frame(width: 230, height: 146, alignment: .leading)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("近七天饮用量").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text("mL").font(.system(size: 11)).foregroundStyle(mutedInk)
                    }
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(Array(days.enumerated()), id: \.element) { index, day in
                            let amount = totals[index]
                            VStack(spacing: 3) {
                                Spacer(minLength: 0)
                                if amount > 0 { Text("\(amount)").font(.system(size: 10)).lineLimit(1) }
                                RoundedRectangle(cornerRadius: 3).fill(index == 6 ? accent : accent.opacity(0.52))
                                    .frame(maxWidth: 32).frame(height: max(2, CGFloat(amount) / CGFloat(max(1, totals.max() ?? 1)) * 43))
                                Text(dayName(day)).font(.system(size: 10)).foregroundStyle(mutedInk).lineLimit(1)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }.padding(17).frame(maxWidth: .infinity).frame(height: 146).modifier(Surface())
            }
            HStack(spacing: 7) {
                filterButton(nil)
                ForEach(DrinkKind.allCases, id: \.self) { kind in filterButton(kind) }
            }
            if grouped.isEmpty {
                VStack(spacing: 11) {
                    Image(systemName: "drop").font(.system(size: 27, weight: .light)).foregroundStyle(mutedInk)
                    Text(filter.map { "还没有" + drinkName($0) + "记录" } ?? "还没有饮用记录").font(.system(size: 15, weight: .medium))
                    Button("记一杯", action: add).buttonStyle(ActionPill(filled: false))
                }.frame(maxWidth: .infinity).padding(25).modifier(Surface())
            } else {
                ForEach(grouped.keys.sorted(by: >), id: \.self) { date in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(dayName(date)).font(.system(size: 16, weight: .semibold))
                        VStack(spacing: 0) {
                            ForEach(Array((grouped[date] ?? []).sorted { $0.date > $1.date }.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { Divider().padding(.leading, 48) }
                                HStack(spacing: 12) {
                                    Image(systemName: drinkIcon(entry.drink)).frame(width: 27, height: 27)
                                        .background(accent.opacity(0.18), in: Circle())
                                    Text(drinkName(entry.drink)).fontWeight(.medium)
                                    Text(timeText(entry.date)).font(.system(size: 12)).foregroundStyle(mutedInk)
                                    Spacer()
                                    if let size = entry.cupSizeML, size > 0 {
                                        Text(cupMeasureText(entry.milliliters, size: size) + " × " + String(size) + " mL")
                                            .font(.system(size: 11)).foregroundStyle(mutedInk)
                                    }
                                    Text("\(entry.milliliters) mL").fontWeight(.semibold)
                                    Button { editing = entry } label: { Label("编辑", systemImage: "pencil").font(.system(size: 12)) }
                                        .buttonStyle(.plain).accessibilityLabel("编辑这笔" + drinkName(entry.drink) + "记录")
                                    Button { deletion = entry } label: { Image(systemName: "trash").font(.system(size: 12)) }
                                        .buttonStyle(.plain).foregroundStyle(mutedInk).accessibilityLabel("删除这笔记录")
                                }.padding(.horizontal, 14).padding(.vertical, 9)
                            }
                        }.modifier(Surface(radius: 13))
                    }
                }
            }
        }
        .sheet(item: $editing) { entry in
            DrinkSheet(store: store, initialDrink: entry.drink, editing: entry) { editing = nil }
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
        .alert("删除这笔饮用记录？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { entry in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { store.removeWaterEntry(entry.id) }
        } message: { entry in Text("\(drinkName(entry.drink)) · \(entry.milliliters) mL") }
    }

    private func filterButton(_ kind: DrinkKind?) -> some View {
        Button { filter = kind } label: {
            Text(kind.map(drinkName) ?? "全部").font(.system(size: 12, weight: filter == kind ? .semibold : .regular))
                .padding(.horizontal, 13).padding(.vertical, 6)
                .background(filter == kind ? accent.opacity(0.27) : surfaceColor, in: Capsule())
                .overlay(Capsule().strokeBorder(filter == kind ? accent.opacity(0.65) : softLine))
        }.buttonStyle(.plain)
    }
}
