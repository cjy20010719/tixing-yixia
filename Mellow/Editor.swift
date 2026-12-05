import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct FormActionStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(primary ? milk : ink)
            .padding(.horizontal, 16)
            .frame(height: 32)
            .background(primary ? ink : surfaceColor, in: Capsule())
            .overlay { Capsule().strokeBorder(primary ? .clear : softLine) }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Capsule())
    }
}

private final class PercentSlider: NSSlider {
    var onChange: ((Double) -> Void)?

    @objc func changed() {
        doubleValue = doubleValue.rounded()
        setAccessibilityValueDescription("\(Int(doubleValue))%")
        onChange?(doubleValue / 100)
    }

    private func adjust(by step: Double) -> Bool {
        let next = min(maxValue, max(minValue, doubleValue + step))
        guard next != doubleValue else { return false }
        doubleValue = next
        changed()
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            switch event.keyCode {
            case 123, 125: _ = adjust(by: -1); return
            case 124, 126: _ = adjust(by: 1); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    override func accessibilityValue() -> Any? { NSNumber(value: doubleValue) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: minValue) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: maxValue) }
    override func accessibilityPerformIncrement() -> Bool { adjust(by: 1) }
    override func accessibilityPerformDecrement() -> Bool { adjust(by: -1) }
}

private struct ReminderVolumeControl: NSViewRepresentable {
    @Binding var volume: Double
    let accent: Color

    func makeNSView(context: Context) -> PercentSlider {
        let slider = PercentSlider()
        slider.minValue = 0
        slider.maxValue = 100
        slider.isContinuous = true
        slider.target = slider
        slider.action = #selector(PercentSlider.changed)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        slider.setAccessibilityElement(true)
        slider.setAccessibilityRole(.slider)
        slider.setAccessibilityLabel("提示音音量")
        return slider
    }

    func updateNSView(_ slider: PercentSlider, context: Context) {
        let percent = (volume * 100).rounded()
        slider.doubleValue = percent
        slider.setAccessibilityValueDescription("\(Int(percent))%")
        slider.trackFillColor = NSColor(accent)
        slider.onChange = { volume = $0 }
    }
}

private struct ChoicePill: View {
    let text: String
    let selected: Bool
    let accent: Color
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .medium)) }
                Text(text).font(.system(size: 11, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background {
                Capsule().fill(surfaceColor)
                Capsule().fill(selected ? accent.opacity(0.16) : .clear)
            }
            .overlay { Capsule().strokeBorder(selected ? ink.opacity(0.55) : softLine, lineWidth: selected ? 1.2 : 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct FormLabel<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    func mellowField() -> some View {
        self.textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(surfaceColor, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(softLine) }
    }
}

private enum IntervalUnit: String, CaseIterable, Identifiable {
    case seconds = "秒"
    case minutes = "分钟"
    case hours = "小时"

    var id: Self { self }
    var multiplier: Int {
        switch self {
        case .seconds: return 1
        case .minutes: return 60
        case .hours: return 3600
        }
    }

    static func best(for seconds: Int) -> Self {
        if seconds > 0 && seconds.isMultiple(of: 3600) { return .hours }
        if seconds > 0 && seconds.isMultiple(of: 60) { return .minutes }
        return .seconds
    }
}

private func secondsValue(_ text: String, unit: IntervalUnit) -> Int? {
    guard let value = Int(text.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
    let result = value.multipliedReportingOverflow(by: unit.multiplier)
    // Date cannot represent arbitrary machine-sized integer intervals.
    guard !result.overflow, result.partialValue <= Int(Date.distantFuture.timeIntervalSinceNow) else { return nil }
    return result.partialValue
}

private func kindSymbol(_ kind: ReminderKind) -> String {
    switch kind {
    case .water: return "drop"
    case .eyes: return "eye"
    case .ticket: return "ticket"
    case .takeout: return "takeoutbag.and.cup.and.straw"
    case .offWork: return "briefcase"
    case .outing: return "figure.walk"
    case .custom: return "sparkles"
    }
}

private func cadenceName(_ cadence: Cadence) -> String {
    switch cadence {
    case .interval: return "间隔重复"
    case .once: return "指定日期"
    case .daily: return "固定时刻"
    }
}

private let workingWeekdays = Set(2...6)
private let everyWeekday = Set(1...7)
private let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
private let weekdayNames = [1: "日", 2: "一", 3: "二", 4: "三", 5: "四", 6: "五", 7: "六"]

private func weekdaySummary(_ days: Set<Int>?) -> String {
    guard let days, days != everyWeekday else { return "每天" }
    if days == workingWeekdays { return "工作日" }
    let labels = weekdayOrder.filter(days.contains).compactMap { weekdayNames[$0] }
    return labels.isEmpty ? "请选择星期" : "周" + labels.joined(separator: "、")
}

private struct WeekdayPicker: View {
    private enum Mode: String, CaseIterable {
        case all = "全部"
        case work = "工作日"
        case custom = "手选"
    }
    @Binding var weekdays: Set<Int>?
    let accent: Color
    @State private var mode: Mode
    @State private var manualDays: Set<Int>

    init(weekdays: Binding<Set<Int>?>, accent: Color) {
        _weekdays = weekdays
        self.accent = accent
        let selected = weekdays.wrappedValue ?? everyWeekday
        let mode: Mode = selected == everyWeekday ? .all : (selected == workingWeekdays ? .work : .custom)
        _mode = State(initialValue: mode)
        _manualDays = State(initialValue: mode == .custom ? selected : [])
    }

    var body: some View {
        FormLabel(title: "重复星期") {
            HStack(spacing: 6) {
                ForEach(Mode.allCases, id: \.self) { value in
                    ChoicePill(text: value.rawValue, selected: value == mode, accent: accent) {
                        mode = value
                        switch value {
                        case .all: weekdays = nil
                        case .work: weekdays = workingWeekdays
                        case .custom: weekdays = manualDays
                        }
                    }
                }
            }
            if mode == .custom {
                HStack(spacing: 5) {
                    ForEach(weekdayOrder, id: \.self) { day in
                        let name = weekdayNames[day] ?? ""
                        let isOn = manualDays.contains(day)
                        Button {
                            if isOn { manualDays.remove(day) } else { manualDays.insert(day) }
                            weekdays = manualDays
                        } label: {
                            Text(name).font(.system(size: 12, weight: isOn ? .semibold : .regular))
                                .frame(width: 32, height: 27)
                                .background(isOn ? accent.opacity(0.25) : surfaceColor, in: Capsule())
                                .overlay { Capsule().strokeBorder(isOn ? ink.opacity(0.5) : softLine) }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("星期" + name)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
        }
    }
}

private func hourMinute(_ value: Int) -> String {
    String(format: "%02d:%02d", value / 60, value % 60)
}

private struct MinuteField: View {
    let label: String
    @Binding var minutes: Int?
    let defaultMinutes: Int

    var body: some View {
        DatePicker(label, selection: Binding(get: {
            // A fixed reference date keeps the time field independent of today's DST transitions.
            let minute = min(1439, max(0, minutes ?? defaultMinutes))
            let parts = DateComponents(year: 2001, month: 1, day: 15, hour: minute / 60, minute: minute % 60)
            return Calendar.current.date(from: parts) ?? Date(timeIntervalSinceReferenceDate: 0)
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }), displayedComponents: .hourAndMinute)
        .labelsHidden().datePickerStyle(.field).accessibilityLabel(label)
    }
}

struct ReminderEditor: View {
    @ObservedObject var store: ReminderStore
    let onPreview: ((Reminder) -> Void)?
    let onClose: () -> Void
    @State private var draft: Reminder
    @State private var advanceEnabled: Bool
    @State private var advanceText: String
    @State private var intervalText: String
    @State private var unit: IntervalUnit
    @State private var customSticker: String
    @State private var showCustomSticker: Bool
    @State private var imageError = ""
    @State private var attemptedSave = false
    @State private var deleting = false

    private static let stickers = ["🌱", "🐈", "🐼", "🦦", "🍓", "🪩"]
    private let isEditing: Bool
    private let initiallyEnabled: Bool

    init(item: Reminder, store: ReminderStore, onPreview: ((Reminder) -> Void)? = nil, onClose: @escaping () -> Void) {
        self.store = store
        self.onPreview = onPreview
        self.onClose = onClose
        self.isEditing = store.reminders.contains { $0.id == item.id }
        self.initiallyEnabled = item.enabled
        let startUnit = IntervalUnit.best(for: item.intervalSeconds)
        let isCustom = item.sticker != "auto" && !item.sticker.hasPrefix("file:") && !Self.stickers.contains(item.sticker)
        _draft = State(initialValue: item)
        _advanceEnabled = State(initialValue: item.advanceMinutes != nil)
        _advanceText = State(initialValue: String(item.advanceMinutes ?? 10))
        _unit = State(initialValue: startUnit)
        _intervalText = State(initialValue: String(max(1, item.intervalSeconds / startUnit.multiplier)))
        _customSticker = State(initialValue: isCustom ? item.sticker : "")
        _showCustomSticker = State(initialValue: isCustom)
    }

    private var accent: Color { Color(hex: store.accentHex) }
    private var titleText: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var sticker: String {
        if showCustomSticker { return customSticker.isEmpty ? "auto" : customSticker }
        return draft.sticker
    }

    private var scheduleText: String {
        switch draft.cadence {
        case .interval:
            var detail = weekdaySummary(draft.weekdays)
            if let start = draft.startMinute, let end = draft.endMinute {
                detail += " " + hourMinute(start) + "–" + (end < start ? "次日 " : "") + hourMinute(end)
            }
            return detail + " · 每隔 " + (intervalText.isEmpty ? "…" : intervalText) + " " + unit.rawValue
        case .once: return draft.scheduledAt.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).month().day().hour().minute())
        case .daily: return weekdaySummary(draft.weekdays) + " " + draft.scheduledAt.formatted(.dateTime.locale(Locale(identifier: "zh_CN")).hour().minute())
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: isEditing ? "slider.horizontal.3" : "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.16), in: Circle())
                Text(isEditing ? "编辑提醒" : "新建提醒")
                    .font(.system(size: 21, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26)
                        .background(surfaceColor, in: Circle()).overlay { Circle().strokeBorder(softLine) }
                }
                .buttonStyle(.plain).accessibilityLabel("关闭")
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            Rectangle().fill(softLine).frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        FormLabel(title: "提醒类型") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 7, alignment: .leading)],
                                      alignment: .leading, spacing: 6) {
                                ForEach(ReminderKind.allCases, id: \.self) { kind in
                                    ChoicePill(text: kindShortName(kind), selected: draft.kind == kind, accent: accent, symbol: kindSymbol(kind)) {
                                        chooseKind(kind)
                                    }
                                }
                            }
                        }
                        FormLabel(title: "提醒名称") {
                            TextField("给提醒取个名字", text: $draft.title).mellowField().accessibilityLabel("提醒名称")
                        }
                        FormLabel(title: "提醒时间") {
                            HStack(spacing: 6) {
                                ForEach([Cadence.interval, .once, .daily], id: \.self) { mode in
                                    ChoicePill(text: cadenceName(mode), selected: draft.cadence == mode, accent: accent) { draft.cadence = mode }
                                }
                            }
                            scheduleControls
                        }
                        if draft.cadence != .once {
                            WeekdayPicker(weekdays: $draft.weekdays, accent: accent).id(draft.kind)
                        }
                        if draft.cadence == .interval { timeWindowControls }
                        if supportsAdvance { advanceControls }
                        if supportsLink { linkControls }
                        if draft.kind == .water { waterControls }
                        FormLabel(title: "弹窗文案") {
                            TextField("想在提醒里看到什么？", text: $draft.message, axis: .vertical)
                                .textFieldStyle(.plain).font(.system(size: 13))
                                .lineLimit(2...4).padding(10)
                                .background(surfaceColor, in: RoundedRectangle(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(softLine) }
                                .accessibilityLabel("弹窗文案")
                        }
                        stickerControls
                        soundControls
                        if isEditing {
                            Toggle("启用这条提醒", isOn: $draft.enabled)
                                .font(.system(size: 12, weight: .semibold)).toggleStyle(.switch).controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 24).padding(.vertical, 20)
                }
                .frame(maxWidth: .infinity)
                Rectangle().fill(softLine).frame(width: 1)
                ScrollView { previewColumn }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: 253)
                    .background {
                        Rectangle().fill(secondarySurface)
                        Rectangle().fill(LinearGradient(colors: [accent.opacity(0.02), accent.opacity(0.06)],
                                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
            Rectangle().fill(softLine).frame(height: 1)
            HStack(spacing: 9) {
                if isEditing {
                    Button(role: .destructive) { deleting = true } label: {
                        Image(systemName: "trash").font(.system(size: 13)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain).foregroundStyle(mutedInk).help("删除提醒").accessibilityLabel("删除提醒")
                }
                Text(editorError).font(.system(size: 11)).foregroundStyle(.red).lineLimit(2)
                Spacer(minLength: 4)
                Button("取消", action: onClose).buttonStyle(FormActionStyle()).keyboardShortcut(.cancelAction)
                Button(isEditing ? "保存修改" : "添加提醒", action: save).buttonStyle(FormActionStyle(primary: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .foregroundStyle(ink)
        .background(milk)
        .tint(ink)
        .frame(width: 725, height: min(555, max(390, (NSScreen.main?.visibleFrame.height ?? 760) - 110)))
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .alert("删除这条提醒？", isPresented: $deleting) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                store.remove(draft.id)
                onClose()
            }
        } message: { Text("“" + titleText + "”的后续提醒将一并取消。") }
    }

    @ViewBuilder private var scheduleControls: some View {
        switch draft.cadence {
        case .interval:
            HStack(spacing: 7) {
                Text("每隔").font(.system(size: 12)).foregroundStyle(mutedInk)
                TextField("30", text: $intervalText).mellowField().frame(width: 72).accessibilityLabel("重复间隔")
                Picker("时间单位", selection: $unit) {
                    ForEach(IntervalUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().frame(width: 76)
                Text("提醒一次").font(.system(size: 12)).foregroundStyle(mutedInk)
            }
        case .once:
            DatePicker("提醒日期和时间", selection: $draft.scheduledAt, displayedComponents: [.date, .hourAndMinute])
                .labelsHidden().datePickerStyle(.field)
                .controlSize(.regular).frame(minHeight: 32)
        case .daily:
            DatePicker("每日提醒时间", selection: $draft.scheduledAt, displayedComponents: [.hourAndMinute])
                .labelsHidden().datePickerStyle(.field)
                .controlSize(.regular).frame(minHeight: 32)
        }
    }

    private var supportsAdvance: Bool { draft.kind == .ticket && draft.cadence == .once }
    private var supportsLink: Bool { draft.kind == .ticket || draft.kind == .takeout }

    private var timeWindowControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("只在指定时段提醒", isOn: Binding(get: {
                draft.startMinute != nil && draft.endMinute != nil
            }, set: { enabled in
                draft.startMinute = enabled ? 9 * 60 : nil
                draft.endMinute = enabled ? 18 * 60 : nil
            }))
            .font(.system(size: 12, weight: .semibold)).toggleStyle(.switch).controlSize(.small)
            if let start = draft.startMinute, let end = draft.endMinute {
                HStack(spacing: 7) {
                    Text("从")
                    MinuteField(label: "时段开始时间", minutes: $draft.startMinute, defaultMinutes: 9 * 60)
                    Text(end < start ? "至次日" : "至")
                    MinuteField(label: "时段结束时间", minutes: $draft.endMinute, defaultMinutes: 18 * 60)
                }
                .font(.system(size: 12))
                if end < start {
                    Text("跨午夜时按开始日计算，例如周五开始的时段可延续到周六。")
                        .font(.system(size: 11)).foregroundStyle(mutedInk)
                }
            }
        }
    }

    private var advanceControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("开票前再提醒一次", isOn: $advanceEnabled)
                .font(.system(size: 12, weight: .semibold)).toggleStyle(.switch).controlSize(.small)
            if advanceEnabled {
                HStack(spacing: 7) {
                    Text("提前")
                    TextField("10", text: $advanceText).mellowField().frame(width: 66).accessibilityLabel("提前分钟数")
                    Text("分钟")
                }.font(.system(size: 12))
                let seconds = secondsValue(advanceText, unit: .minutes)
                let earlyTimeHasPassed = seconds.map { draft.scheduledAt.addingTimeInterval(-Double($0)) <= store.now } ?? false
                Text(earlyTimeHasPassed && draft.scheduledAt > store.now
                     ? "提前提醒的时间已过，保存后会提醒一次，开票时再次提醒。"
                     : "开票时间到时仍会准点提醒。")
                    .font(.system(size: 11)).foregroundStyle(mutedInk)
            }
        }
    }

    private var linkControls: some View {
        FormLabel(title: draft.kind == .ticket ? "购票链接（可选）" : "点餐链接（可选）") {
            TextField("https://", text: Binding(get: { draft.link ?? "" }, set: { draft.link = $0 }))
                .mellowField().accessibilityLabel("提醒网页链接")
            Text("可在提醒弹窗中打开这个网页。").font(.system(size: 11)).foregroundStyle(mutedInk)
        }
    }

    private var soundControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $draft.sound) {
                Label("播放提示音", systemImage: draft.sound ? "speaker.wave.2" : "speaker.slash")
                    .font(.system(size: 12, weight: .semibold))
            }
            .toggleStyle(.switch).controlSize(.small)
            HStack(spacing: 10) {
                Picker("提示音", selection: Binding(get: { ChimeTone(storedName: draft.soundName) }, set: { tone in
                    draft.soundName = tone.rawValue
                })) {
                    ForEach(ChimeTone.allCases) { tone in Text(tone.title).tag(tone) }
                }
                .labelsHidden().frame(width: 125)
                Button { Chimes.play(draft.soundName, volume: draft.soundVolume) } label: {
                    Label("试听", systemImage: "play.fill")
                }
                .buttonStyle(FormActionStyle())
            }
            HStack(spacing: 9) {
                Text("音量").font(.system(size: 12, weight: .medium))
                ReminderVolumeControl(volume: Binding(get: { draft.effectiveSoundVolume }, set: { draft.soundVolume = $0 }),
                                      accent: accent)
                    .frame(height: 26)
                Text("\(volumePercent)%")
                    .font(.system(size: 12)).monospacedDigit()
                    .frame(width: 35, alignment: .trailing)
                    .accessibilityHidden(true)
                Button { draft.soundVolume = nil } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 25, height: 25)
                        .background(secondarySurface, in: Circle())
                }
                .buttonStyle(.plain).disabled(draft.soundVolume == nil)
                .help("恢复当前音色的默认音量").accessibilityLabel("恢复默认音量")
            }
        }
    }

    private var volumePercent: Int {
        Int((draft.effectiveSoundVolume * 100).rounded())
    }

    private var waterControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("默认饮品").font(.system(size: 12, weight: .semibold))
                Picker("默认饮品", selection: $draft.drink) {
                    ForEach(DrinkKind.allCases, id: \.self) { drink in Text(drinkName(drink)).tag(drink) }
                }
                .labelsHidden().frame(width: 110)
            }
            FormLabel(title: "每次饮用量") {
                PortionPicker(milliliters: $draft.waterML, cupSize: $draft.cupSizeML, usesCups: $draft.usesCups, accent: accent)
            }
        }
    }

    private func kindShortName(_ kind: ReminderKind) -> String {
        switch kind {
        case .water: return "喝水"
        case .eyes: return "护眼"
        case .ticket: return "开票"
        case .takeout: return "外卖"
        case .offWork: return "下班"
        case .outing: return "出门"
        case .custom: return "自定义"
        }
    }

    private func chooseKind(_ kind: ReminderKind) {
        guard kind != draft.kind else { return }
        let oldDefault = Reminder.draft(draft.kind)
        let newDefault = Reminder.draft(kind)
        if draft.title == oldDefault.title || titleText.isEmpty { draft.title = newDefault.title }
        if draft.message == oldDefault.message || draft.message.isEmpty { draft.message = newDefault.message }
        if !isEditing && draft.cadence == oldDefault.cadence {
            let calendar = Calendar.autoupdatingCurrent
            let time = calendar.dateComponents([.hour, .minute], from: draft.scheduledAt)
            let oldTime = calendar.dateComponents([.hour, .minute], from: oldDefault.scheduledAt)
            if oldDefault.cadence != newDefault.cadence || (oldDefault.cadence == .daily && time == oldTime) {
                draft.scheduledAt = newDefault.scheduledAt
            }
            if draft.weekdays == oldDefault.weekdays { draft.weekdays = newDefault.weekdays }
            draft.cadence = newDefault.cadence
            if secondsValue(intervalText, unit: unit) == oldDefault.intervalSeconds {
                unit = IntervalUnit.best(for: newDefault.intervalSeconds)
                intervalText = String(newDefault.intervalSeconds / unit.multiplier)
            }
        }
        if !isEditing && kind == .ticket {
            advanceEnabled = newDefault.advanceMinutes != nil
            advanceText = String(newDefault.advanceMinutes ?? 10)
        }
        draft.kind = kind
    }

    private var stickerControls: some View {
        FormLabel(title: "提醒表情") {
            HStack(spacing: 4) {
                ChoicePill(text: "默认", selected: !showCustomSticker && draft.sticker == "auto", accent: accent) {
                    showCustomSticker = false
                    draft.sticker = "auto"
                }
                ForEach(Self.stickers, id: \.self) { emoji in
                    Button {
                        showCustomSticker = false
                        draft.sticker = emoji
                    } label: {
                        Text(emoji).font(.system(size: 18)).frame(width: 28, height: 28)
                            .background(!showCustomSticker && draft.sticker == emoji ? accent.opacity(0.22) : .clear, in: Circle())
                            .overlay { Circle().strokeBorder(!showCustomSticker && draft.sticker == emoji ? ink.opacity(0.5) : .clear) }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("选择表情 " + emoji)
                }
                Button {
                    showCustomSticker = true
                } label: {
                    Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).frame(width: 26, height: 26)
                        .background(showCustomSticker ? accent.opacity(0.16) : surfaceColor, in: Circle())
                        .overlay { Circle().strokeBorder(softLine) }
                }
                .buttonStyle(.plain).help("使用自己的表情").accessibilityLabel("使用自己的表情")
            }
            Button(action: chooseStickerFile) {
                Label(sticker.hasPrefix("file:") ? "更换已选图片…" : "从电脑选择表情图片…", systemImage: "photo")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(mutedInk)
            }
            .buttonStyle(.plain)
            if showCustomSticker {
                HStack(spacing: 8) {
                    TextField("输入或粘贴一个表情", text: $customSticker).mellowField()
                        .onChange(of: customSticker) { _, value in
                            if value.count > 1 { customSticker = String(value.prefix(1)) }
                        }
                    Button { NSApp.orderFrontCharacterPalette(nil) } label: {
                        Image(systemName: "face.smiling").font(.system(size: 17))
                    }.buttonStyle(.plain).help("打开表情选择器").accessibilityLabel("打开表情选择器")
                }
            }
        }
    }

    private func chooseStickerFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "选择图片"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            draft.sticker = try importSticker(url)
            showCustomSticker = false
            imageError = ""
        } catch {
            imageError = error.localizedDescription
        }
    }

    private var previewColumn: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("弹窗预览", systemImage: "macwindow")
                .font(.system(size: 12, weight: .semibold))
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Mascot(kind: draft.kind, sticker: sticker).frame(width: 51, height: 51)
                    Spacer()
                    Button { Chimes.play(draft.soundName, volume: draft.soundVolume) } label: {
                        Label("试听", systemImage: "play.circle").font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(secondarySurface, in: Capsule())
                    }
                    .buttonStyle(.plain).help("试听当前提示音（\(volumePercent)%）").accessibilityLabel("试听当前提示音")

                }
                Text(titleText.isEmpty ? reminderKindName(draft.kind) : titleText)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2)
                if !draft.message.isEmpty {
                    Text(draft.message).font(.system(size: 12)).foregroundStyle(mutedInk).lineLimit(4)
                }
                if draft.kind == .water {
                    Label(drinkName(draft.drink) + " · \(draft.waterML) mL", systemImage: "drop.fill")
                        .font(.system(size: 11, weight: .medium))
                }
                Rectangle().fill(softLine).frame(height: 1)
                Text(draft.kind == .water ? "喝完了" : "完成")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(milk)
                    .padding(.horizontal, 15).frame(height: 26)
                    .background(ink, in: Capsule())
                    .accessibilityHidden(true)
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 17).fill(surfaceColor)
                RoundedRectangle(cornerRadius: 17).fill(LinearGradient(colors: [.clear, accent.opacity(0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(softLine, lineWidth: 1) }
            .shadow(color: ink.opacity(0.08), radius: 7, y: 4)
            Label(scheduleText, systemImage: draft.cadence == .once ? "calendar" : "repeat")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(mutedInk).lineLimit(2)
            if let onPreview {
                Button {
                    var item = draft
                    item.title = titleText.isEmpty ? reminderKindName(item.kind) : titleText
                    item.sticker = sticker
                    item.link = supportsLink ? reminderWebURL(draft.link)?.absoluteString : nil
                    item.advanceMinutes = supportsAdvance && advanceEnabled ? Int(advanceText) : nil
                    onPreview(item)
                } label: {
                    Label("在桌面预览", systemImage: "macwindow.badge.plus")
                }
                .buttonStyle(FormActionStyle())
            }
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum Check {
        case ready(Reminder)
        case invalid(String)
    }

    private var editorError: String {
        if attemptedSave, case .invalid(let message) = checkedReminder() { return message }
        return imageError
    }

    private func checkedReminder() -> Check {
        var item = draft
        guard !titleText.isEmpty else { return .invalid("请填写提醒名称。") }
        if item.kind == .water && (item.waterML <= 0 || (item.usesCups && item.cupSizeML <= 0)) {
            return .invalid("请输入有效的饮用量与杯容量。")
        }
        if item.cadence == .interval {
            guard let duration = secondsValue(intervalText, unit: unit) else {
                return .invalid("请输入有效的正整数间隔。")
            }
            item.intervalSeconds = duration
        }
        if item.cadence == .once || item.weekdays == everyWeekday {
            item.weekdays = nil
        } else if item.weekdays?.isEmpty == true {
            return .invalid("请至少选择一个重复星期。")
        }
        if item.cadence != .interval {
            item.startMinute = nil
            item.endMinute = nil
        } else if let start = item.startMinute, let end = item.endMinute, start == end {
            return .invalid("请选择不同的开始与结束时间，或关闭时段限制。")
        }
        if supportsAdvance && advanceEnabled {
            guard let seconds = secondsValue(advanceText, unit: .minutes) else {
                return .invalid("请输入大于零的整数分钟数。")
            }
            item.advanceMinutes = seconds / 60
        } else {
            item.advanceMinutes = nil
        }
        let link = item.link?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if supportsLink && !link.isEmpty {
            guard let url = reminderWebURL(link) else {
                return .invalid("请输入完整的 http 或 https 网页地址。")
            }
            item.link = url.absoluteString
        } else {
            item.link = nil
        }
        let previous = store.reminders.first { $0.id == item.id }
        if let previous, item.enabled == initiallyEnabled, previous.enabled != initiallyEnabled,
           previous.cadence == item.cadence, previous.scheduledAt == item.scheduledAt {
            item.enabled = previous.enabled
        }
        if item.cadence != .interval, previous?.scheduledAt != item.scheduledAt || previous?.cadence != item.cadence,
           let minute = Calendar.current.dateInterval(of: .minute, for: item.scheduledAt) {
            item.scheduledAt = minute.start
        }
        let now = Date()
        if item.cadence == .once && item.enabled && item.scheduledAt <= now {
            let keepsActiveOccurrence = previous.map { origin in
                origin.kind == item.kind && origin.cadence == .once && origin.scheduledAt == item.scheduledAt
                    && origin.enabled && (origin.pendingSince != nil || origin.nextFire > now)
            } ?? false
            guard keepsActiveOccurrence else {
                return .invalid("请为这次提醒选择未来的时间。")
            }
        }
        if showCustomSticker && customSticker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalid("请输入一个表情，或选择默认表情。")
        }
        item.title = titleText
        item.sticker = sticker
        item.message = item.message.trimmingCharacters(in: .whitespacesAndNewlines)
        return .ready(item)
    }

    private func save() {
        attemptedSave = true
        guard case .ready(let item) = checkedReminder() else { return }
        store.save(item)
        onClose()
    }
}

private struct MilkPalette: Identifiable {
    let name: String
    let hex: String
    var id: String { hex }

    static let all = [
        Self(name: "晴蓝", hex: "#83B5E5"),
        Self(name: "薄荷", hex: "#8BBBA4"),
        Self(name: "蜜桃", hex: "#DF9D8B"),
        Self(name: "雾蓝", hex: "#8CAACD"),
        Self(name: "香芋", hex: "#AC9BC8"),
        Self(name: "奶杏", hex: "#D9B574")
    ]
}

private func normalizedHex(_ input: String) -> String? {
    var hex = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if hex.hasPrefix("#") { hex.removeFirst() }
    if hex.count == 3 { hex = hex.map { String(repeating: String($0), count: 2) }.joined() }
    guard hex.count == 6, hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    return "#" + hex.uppercased()
}

private func hexString(from color: Color) -> String? {
    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
    let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
    return "#" + components.map { String(format: "%02X", Int(round(min(1, max(0, $0)) * 255))) }.joined()
}

struct PaletteEditor: View {
    @ObservedObject var store: ReminderStore
    let onClose: () -> Void
    @State private var selection: String
    @AppStorage("mellow.appearance") private var appearance = "system"
    @State private var field: String
    @State private var validation = ""

    init(store: ReminderStore, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        let hex = normalizedHex(store.accentHex) ?? MilkPalette.all[0].hex
        _selection = State(initialValue: hex)
        _field = State(initialValue: hex)
    }

    private var accent: Color { Color(hex: selection) }

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "paintpalette").font(.system(size: 15, weight: .medium))
                    .frame(width: 32, height: 32).background(accent.opacity(0.10), in: Circle())
                Text("外观设置").font(.system(size: 21, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26).background(surfaceColor, in: Circle()).overlay { Circle().strokeBorder(softLine) }
                }.buttonStyle(.plain).accessibilityLabel("关闭")
            }
            FormLabel(title: "外观模式") {
                Picker("外观模式", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            HStack(spacing: 18) {
                Mascot(kind: .water, sticker: "auto").frame(width: 78, height: 78)
                VStack(alignment: .leading, spacing: 8) {
                    Label("提醒预览", systemImage: "bell").font(.system(size: 11, weight: .medium)).foregroundStyle(mutedInk)
                    Text("喝口水，歇一会儿").font(.system(size: 20, weight: .semibold))
                }
                Spacer()
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 16).fill(surfaceColor)
                RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [accent.opacity(0.04), accent.opacity(0.20)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(softLine, lineWidth: 1.5) }
            FormLabel(title: "主题色") {
                HStack {
                    ForEach(MilkPalette.all) { palette in
                        Button {
                            pick(palette.hex)
                        } label: {
                            VStack(spacing: 6) {
                                Circle().fill(Color(hex: palette.hex)).frame(width: 31, height: 31)
                                    .overlay {
                                        if selection == palette.hex { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(white: 0.12)) }
                                    }
                                    .padding(2).overlay { Circle().strokeBorder(selection == palette.hex ? ink : .clear, lineWidth: 1.2) }
                                Text(palette.name).font(.system(size: 10, weight: .medium))
                            }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(selection == palette.hex ? .isSelected : [])
                    }
                }
            }
            FormLabel(title: "自选颜色") {
                HStack(spacing: 10) {
                    ColorPicker("打开系统调色盘", selection: Binding(get: { accent }, set: { value in
                        if let hex = hexString(from: value) { pick(hex) }
                    }), supportsOpacity: false)
                    .labelsHidden().help("打开系统调色盘")
                    TextField("#83B5E5", text: $field).mellowField().fontDesign(.monospaced)
                        .accessibilityLabel("十六进制颜色值").onChange(of: field) { _, newValue in
                            if let hex = normalizedHex(newValue) { selection = hex; store.accentHex = hex; validation = "" }
                        }
                }
            }
            Divider()
            HStack {
                if validation.isEmpty {
                    Button("恢复默认外观") {
                        appearance = "system"
                        pick(MilkPalette.all[0].hex)
                    }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(mutedInk)
                } else {
                    Text(validation).foregroundStyle(.red).font(.system(size: 11))
                }
                Spacer()
                Button("完成") {
                    guard let hex = normalizedHex(field) else { validation = "请输入 3 或 6 位颜色值。"; return }
                    store.accentHex = hex
                    onClose()
                }
                .buttonStyle(FormActionStyle(primary: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 425)
        .foregroundStyle(ink)
        .background(milk)
    }

    private func pick(_ hex: String) {
        selection = hex
        field = hex
        store.accentHex = hex
        validation = ""
    }
}
