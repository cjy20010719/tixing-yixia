import SwiftUI

private enum DashboardPage: String, CaseIterable {
    case home = "提醒台", diary = "饮用记录"
}

private enum ModalPage: Identifiable {
    case edit(Reminder), drink(DrinkKind), palette
    var id: String {
        switch self {
        case .edit(let item): return item.id.uuidString
        case .drink(let drink): return "drink-" + drink.rawValue
        case .palette: return "palette"
        }
    }
}

private enum ListFilter: String, CaseIterable {
    case all = "全部", running = "已开启", pending = "待处理", paused = "已暂停", completed = "已完成"
}

struct Dashboard: View {
    @ObservedObject var store: ReminderStore
    var pending: ((Reminder) -> Void)? = nil
    let preview: (Reminder) -> Void
    @State private var page = DashboardPage.home
    @State private var modal: ModalPage?
    @State private var filter = ListFilter.all
    @State private var pendingDeletionID: UUID?

    private var accent: Color { Color(hex: store.accentHex) }
    private var todayEntries: [WaterEntry] { store.waterEntries.filter { Calendar.current.isDate($0.date, inSameDayAs: store.now) } }
    private var filtered: [Reminder] {
        store.reminders.filter { item in
            switch filter {
            case .all: return true
            case .pending: return item.pendingSince != nil
            case .running: return item.enabled && item.pendingSince == nil
            case .paused: return !item.enabled && item.completedAt == nil
            case .completed: return item.completedAt != nil
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BrandMark().frame(width: 29, height: 29)
                Text("提醒一下").font(.system(size: 16, weight: .semibold))
                Rectangle().fill(softLine).frame(width: 1, height: 18).padding(.horizontal, 10)
                ForEach(DashboardPage.allCases, id: \.self) { tab in
                    Button { page = tab } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab == .home ? "square.grid.2x2" : "drop")
                            Text(tab.rawValue)
                        }.font(.system(size: 12, weight: tab == page ? .semibold : .regular))
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .foregroundStyle(tab == page ? ink : mutedInk)
                            .background(tab == page ? secondarySurface : .clear, in: Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Toggle(isOn: Binding(get: { store.remindersEnabled }, set: store.setRemindersEnabled)) {
                    Label("定时提醒", systemImage: store.remindersEnabled ? "bell" : "bell.slash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(store.remindersEnabled ? ink : mutedInk)
                }
                .toggleStyle(.switch).controlSize(.small).tint(accent).fixedSize()
                .help(store.remindersEnabled ? "关闭所有自动提醒" : "开启定时提醒")
                Button { modal = .palette } label: {
                    HStack(spacing: 7) {
                        Circle().fill(accent).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.15)))
                        Text("外观").font(.system(size: 12, weight: .medium))
                    }.padding(.horizontal, 12).padding(.vertical, 7)
                    .background(surfaceColor, in: Capsule()).overlay(Capsule().strokeBorder(softLine))
                }.buttonStyle(.plain).help("切换浅色、深色或主题颜色")
            }.padding(.leading, 85).padding(.trailing, 30).frame(height: 52)
                .background(surfaceColor)
            Rectangle().fill(softLine).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(page == .home ? "我的提醒台" : "饮用记录").font(.system(size: 29, weight: .semibold))
                            Text(store.now, format: .dateTime.locale(Locale(identifier: "zh_CN")).year().month(.wide).day().weekday(.wide))
                                .font(.system(size: 12)).foregroundStyle(mutedInk)
                        }
                        Spacer()
                        Button { 
                            if page == .home { modal = .edit(.draft(.custom)) }
                            else { modal = .drink(.water) }
                        } label: { Label(page == .home ? "新建提醒" : "记一杯", systemImage: "plus") }
                            .buttonStyle(ActionPill())
                    }
                    if page == .home {
                        HStack(spacing: 16) {
                            CountdownCard(item: store.remindersEnabled ? store.upcomingReminder : nil,
                                          deadline: store.remindersEnabled ? store.upcomingDate : nil,
                                          now: store.now, accent: accent, enabled: store.remindersEnabled,
                                          reminderCount: store.reminders.count, preview: preview) {
                                if store.remindersEnabled { modal = .edit(.draft(.custom)) }
                                else { store.setRemindersEnabled(true) }
                            }
                            .frame(maxWidth: .infinity)
                            dashboardDrinkCard.frame(width: 282)
                        }.frame(height: 182)
                        templates
                        reminderList
                    } else {
                        DrinkHistory(store: store, add: { modal = .drink(.water) })
                    }
                }.padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 24)
                .frame(maxWidth: 1240).frame(maxWidth: .infinity)
            }
        }
        .background(milk).foregroundStyle(ink)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .tint(accent)
        .onChange(of: filter) { _, _ in pendingDeletionID = nil }
        .onChange(of: page) { _, _ in pendingDeletionID = nil }
        .onChange(of: modal?.id) { _, _ in pendingDeletionID = nil }
        .sheet(item: $modal) { sheet in
            Group {
                switch sheet {
                case .edit(let item): ReminderEditor(item: item, store: store, onPreview: preview) { modal = nil }
                case .drink(let drink): DrinkSheet(store: store, initialDrink: drink) { modal = nil }
                case .palette: PaletteEditor(store: store) { modal = nil }
                }
            }.environment(\.locale, Locale(identifier: "zh_CN"))
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMellowEditor)) { _ in
            modal = .edit(.draft(.custom))
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMellowDiary)) { _ in
            modal = .drink(.water)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openMellowAppearance)) { _ in
            modal = .palette
        }
    }

    private var dashboardDrinkCard: some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 20).fill(surfaceColor)
            GlassArtwork(accent: accent).frame(width: 89, height: 115).padding(.trailing, 14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Label("今日饮用", systemImage: "drop").font(.system(size: 13, weight: .semibold))
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(store.waterTodayML.formatted()).font(.system(size: 41, weight: .medium, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.55)
                    Text("mL").font(.system(size: 15, weight: .medium)).foregroundStyle(mutedInk)
                }.frame(maxWidth: 158, alignment: .leading)
                Text("今天共记录 \(todayEntries.count) 次").font(.system(size: 11)).foregroundStyle(mutedInk)
                Spacer()
                Button { modal = .drink(.water) } label: {
                    Label("记一杯", systemImage: "plus").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 11).padding(.vertical, 5).background(secondarySurface, in: Capsule())
                }.buttonStyle(.plain)
            }.padding(19).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }.overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(softLine))
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("快捷模板").font(.system(size: 18, weight: .semibold))
            HStack(spacing: 10) {
                ForEach(ReminderKind.allCases, id: \.self) { kind in
                    TemplateTile(kind: kind) { modal = .edit(.draft(kind)) }
                }
            }
        }
    }

    private var reminderList: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("我的提醒").font(.system(size: 18, weight: .semibold))
                Spacer()
                ForEach(ListFilter.allCases.filter { value in
                    if filter == value { return true }
                    if value == .pending { return store.reminders.contains { $0.pendingSince != nil } }
                    if value == .completed { return store.reminders.contains { $0.completedAt != nil } }
                    return true
                }, id: \.self) { value in
                    Button { filter = value } label: {
                        Text(value.rawValue).font(.system(size: 11, weight: filter == value ? .semibold : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(filter == value ? accent.opacity(0.20) : .clear, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
            VStack(spacing: 0) {
                if filtered.isEmpty {
                    Text(filter == .all ? "选择上方模板，添加第一条提醒" : "没有" + filter.rawValue + "的提醒")
                        .font(.system(size: 13)).foregroundStyle(mutedInk).frame(maxWidth: .infinity).padding(24)
                } else {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Rectangle().fill(softLine).frame(height: 1).padding(.horizontal, 16) }
                        HStack(spacing: 11) {
                            Button { modal = .edit(item) } label: {
                                HStack(spacing: 12) {
                                    Mascot(kind: item.kind, sticker: item.sticker).padding(2)
                                        .frame(width: 40, height: 40).background(kindPastel(item.kind), in: RoundedRectangle(cornerRadius: 12))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                        Text(scheduleDetail(item)).font(.system(size: 11)).foregroundStyle(mutedInk).lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: item.sound ? "speaker.wave.2" : "speaker.slash")
                                        .font(.system(size: 11)).foregroundStyle(mutedInk)
                                    Text(item.pendingSince != nil ? "已到点" : item.completedAt != nil ? "已完成" : item.enabled ? reminderWhen(item.nextFire, relativeTo: store.now) : "已暂停")
                                        .font(.system(size: 13, weight: .medium, design: .rounded)).monospacedDigit()
                                        .foregroundStyle(item.enabled ? ink : mutedInk)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help("编辑" + item.title)
                            if pendingDeletionID == item.id {
                                Button("取消") { pendingDeletionID = nil }
                                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                                deleteButton(for: item, confirming: true)
                            } else {
                                if item.pendingSince != nil {
                                    Button("待处理 ›") { pending?(item) }
                                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(accent.opacity(0.22), in: Capsule()).help("查看并处理这条提醒")
                                } else {
                                    Toggle("启用" + item.title, isOn: Binding(get: { item.enabled }, set: { _ in toggle(item) }))
                                        .toggleStyle(.switch).labelsHidden().controlSize(.small).tint(accent)
                                }
                                Menu {
                                    Button("编辑提醒") { modal = .edit(item) }
                                    Button("预览弹窗") { preview(item) }
                                } label: { Image(systemName: "ellipsis").frame(width: 21, height: 24) }
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
                                deleteButton(for: item, confirming: false)
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 9)
                    }
                }
            }.modifier(Surface(radius: 15))
        }
    }

    private func deleteButton(for item: Reminder, confirming: Bool) -> some View {
        let red = adaptive("A8323A", "FF9EA5")
        return Button(role: .destructive) {
            if confirming {
                pendingDeletionID = nil
                store.remove(item.id)
            } else {
                pendingDeletionID = item.id
            }
        } label: {
            Label(confirming ? "确认删除" : "删除", systemImage: "trash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(confirming ? .white : red)
                .padding(.horizontal, 10).frame(height: 28)
                .background(confirming ? Color(hex: "B13540") : red.opacity(0.09), in: Capsule())
                .overlay(Capsule().strokeBorder(red.opacity(0.32)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).fixedSize()
        .accessibilityLabel((confirming ? "确认删除" : "删除") + "“" + item.title + "”")
    }

    private func toggle(_ item: Reminder) {
        if !item.enabled && item.cadence == .once && item.scheduledAt <= store.now {
            var updated = item
            updated.enabled = true
            updated.scheduledAt = store.now.addingTimeInterval(300)
            modal = .edit(updated)
        } else {
            store.toggle(item.id)
        }
    }

    private func scheduleDetail(_ item: Reminder) -> String {
        var parts = [frequencyText(item)]
        if let days = item.weekdays, days.count < 7 {
            let names = ["日", "一", "二", "三", "四", "五", "六"]
            let ordered = [2, 3, 4, 5, 6, 7, 1].filter { days.contains($0) }
            parts.append(days == Set(2...6) ? "周一至周五" : "周" + ordered.map { names[$0 - 1] }.joined(separator: "、"))
        }
        if item.cadence == .interval, let start = item.startMinute, let end = item.endMinute {
            parts.append(String(format: "%02d:%02d–%02d:%02d", start / 60, start % 60, end / 60, end % 60))
        }
        if item.kind == .water { parts.append(drinkName(item.drink) + " \(item.waterML) mL") }
        return parts.joined(separator: "  ·  ")
    }
}

private struct TemplateTile: View {
    let kind: ReminderKind
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Mascot(kind: kind).frame(width: 48, height: 47)
                    Spacer(minLength: 0)
                    Image(systemName: "plus").font(.system(size: 9, weight: .semibold)).foregroundStyle(mutedInk)
                        .frame(width: 18, height: 18).background(surfaceColor.opacity(0.8), in: Circle())
                }
                Text(reminderKindName(kind)).font(.system(size: 13, weight: .semibold)).padding(.leading, 3)
            }.padding(.horizontal, 11).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [kindPastel(kind).opacity(hovered ? 0.92 : 0.60), surfaceColor],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(hovered ? mutedInk.opacity(0.5) : softLine))
        }.buttonStyle(.plain).onHover { hovered = $0 }
    }
}

private struct CountdownCard: View {
    let item: Reminder?
    let deadline: Date?
    let now: Date
    let accent: Color
    let enabled: Bool
    let reminderCount: Int
    let preview: (Reminder) -> Void
    let emptyAction: () -> Void

    private var countDown: String {
        if !enabled { return "已关闭" }
        guard let deadline else { return "— : —" }
        let remaining = max(0, Int(ceil(deadline.timeIntervalSince(now))))
        let days = remaining / 86400
        if days > 0 { return "\(days)天 \(remaining % 86400 / 3600)时" }
        if remaining >= 3600 { return String(format: "%d:%02d:%02d", remaining / 3600, remaining % 3600 / 60, remaining % 60) }
        return String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var body: some View {
        GeometryReader { geo in
            let artWidth = min(geo.size.width * 0.39, 222)
            let tint = enabled ? accent : mutedInk.opacity(0.35)
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [surfaceColor, tint.opacity(0.22), tint.opacity(0.46)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width - artWidth * 0.57, y: size.height * 0.81)
                    for i in 0..<5 {
                        let w = CGFloat(i) * 55 + 83
                        ctx.stroke(Path(ellipseIn: CGRect(x: center.x - w / 2, y: center.y - w / 2.1, width: w, height: w * 0.94)),
                                   with: .color(tint.opacity(0.23)), lineWidth: 0.75)
                    }
                    for (x, y, r) in [(0.62, 0.22, 5.0), (0.94, 0.32, 7.0), (0.65, 0.73, 3.0)] {
                        let m = CGPoint(x: size.width*x, y: size.height*y)
                        var p = Path()
                        p.move(to: CGPoint(x: m.x, y: m.y-r))
                        p.addQuadCurve(to: CGPoint(x: m.x+r, y: m.y), control: m)
                        p.addQuadCurve(to: CGPoint(x: m.x, y: m.y+r), control: m)
                        p.addQuadCurve(to: CGPoint(x: m.x-r, y: m.y), control: m)
                        p.addQuadCurve(to: CGPoint(x: m.x, y: m.y-r), control: m)
                        ctx.fill(p, with: .color(.white.opacity(0.92)))
                    }
                }
                Mascot(kind: item?.kind ?? .custom, sticker: item?.sticker ?? "auto")
                    .saturation(enabled ? 1 : 0.35).opacity(enabled ? 1 : 0.76)
                    .frame(width: artWidth, height: min(geo.size.height * 1.06, artWidth))
                    .padding(.trailing, 14).shadow(color: .black.opacity(0.09), radius: 6, x: 0, y: 5)
                VStack(alignment: .leading, spacing: 0) {
                    Label(enabled ? (deadline != nil && item?.advanceDate == deadline ? "距离开票预告" : "距离下次提醒") : "定时提醒", systemImage: enabled ? "alarm" : "bell.slash").font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 4)
                    Text(countDown).font(.system(size: 48, weight: .medium, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text(item.map { $0.title + "  ·  " + reminderWhen(deadline ?? $0.nextFire, relativeTo: now) } ?? (enabled ? "暂无即将到点的提醒" : "共 \(reminderCount) 条提醒计划"))
                        .font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 7)
                    Button {
                        if let item { preview(item) } else { emptyAction() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item != nil ? "macwindow" : (enabled ? "plus" : "bell"))
                            Text(item != nil ? "预览弹窗" : (enabled ? "添加提醒" : "开启定时提醒"))
                        }.font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 5).background(surfaceColor.opacity(0.78), in: Capsule())
                        .overlay(Capsule().strokeBorder(softLine.opacity(0.7)))
                    }.buttonStyle(.plain)
                }.padding(.leading, 22).padding(.vertical, 17)
                .frame(width: max(1, geo.size.width - artWidth - 13), height: geo.size.height, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(tint.opacity(0.44)))
        }
    }
}

private struct GlassArtwork: View {
    let accent: Color
    var body: some View {
        Canvas { context, size in
            var ctx = context
            ctx.scaleBy(x: size.width / 90, y: size.height / 116)
            let blue = accent
            ctx.fill(Path(ellipseIn: CGRect(x: 13, y: 100, width: 65, height: 8)), with: .color(blue.opacity(0.17)))
            var glass = Path()
            glass.move(to: CGPoint(x: 10, y: 18))
            glass.addQuadCurve(to: CGPoint(x: 80, y: 18), control: CGPoint(x: 45, y: 4))
            glass.addLine(to: CGPoint(x: 71, y: 94))
            glass.addQuadCurve(to: CGPoint(x: 20, y: 94), control: CGPoint(x: 45, y: 107))
            glass.closeSubpath()
            ctx.fill(glass, with: .linearGradient(Gradient(colors: [blue.opacity(0.10), blue.opacity(0.27), blue.opacity(0.09)]),
                                                     startPoint: CGPoint(x: 10, y: 40), endPoint: CGPoint(x: 78, y: 48)))
            var water = Path()
            water.move(to: CGPoint(x: 16, y: 55))
            water.addCurve(to: CGPoint(x: 74, y: 52), control1: CGPoint(x: 33, y: 45), control2: CGPoint(x: 58, y: 62))
            water.addLine(to: CGPoint(x: 69, y: 92))
            water.addQuadCurve(to: CGPoint(x: 22, y: 92), control: CGPoint(x: 45, y: 103))
            water.closeSubpath()
            ctx.fill(water, with: .linearGradient(Gradient(colors: [blue.opacity(0.43), blue.opacity(0.83)]),
                                                  startPoint: CGPoint(x: 15, y: 52), endPoint: CGPoint(x: 72, y: 95)))
            ctx.stroke(glass, with: .color(blue.opacity(0.76)), lineWidth: 1.4)
            ctx.stroke(Path(ellipseIn: CGRect(x: 10, y: 11.4, width: 70, height: 12.8)), with: .color(blue.opacity(0.86)), lineWidth: 1.2)
            var marks = Path()
            for i in 0..<5 {
                let y = CGFloat(34 + 10*i), x = CGFloat(69 - i)
                marks.move(to: CGPoint(x: x - (i % 2 == 0 ? 10 : 6), y: y)); marks.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(marks, with: .color(.white.opacity(0.95)), lineWidth: 1.6)
        }
    }
}

extension Notification.Name {
    static let openMellowEditor = Notification.Name("Mellow.OpenEditor")
    static let openMellowDiary = Notification.Name("Mellow.OpenDiary")
    static let openMellowAppearance = Notification.Name("Mellow.OpenAppearance")
}
