import AppKit
import Combine
import SwiftUI

private final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class BannerItem: ObservableObject, Identifiable {
    let id = UUID()
    let preview: Bool
    let advance: Bool
    @Published var reminder: Reminder
    @Published var expanded = false
    @Published var amount: Int
    @Published var cupSize: Int
    @Published var usesCups: Bool
    @Published var drink: DrinkKind
    var height: CGFloat = 0
    var hasAppeared = false

    init(_ reminder: Reminder, preview: Bool, advance: Bool) {
        self.reminder = reminder
        self.preview = preview
        self.advance = advance
        amount = reminder.waterML
        cupSize = reminder.cupSizeML
        usesCups = reminder.usesCups
        drink = reminder.drink
    }

    func refresh(_ newValue: Reminder) {
        reminder = newValue
        guard !expanded else { return }
        amount = newValue.waterML
        cupSize = newValue.cupSizeML
        usesCups = newValue.usesCups
        drink = newValue.drink
    }
}

private struct BannerHeight: PreferenceKey {
    static let defaultValue = CGFloat.zero
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private enum BannerAction {
    case dismiss, complete, snooze, expand
}

private struct BannerCard: View {
    @ObservedObject var data: BannerItem
    @ObservedObject var store: ReminderStore
    private var accent: Color { Color(hex: store.accentHex) }
    let action: (BannerAction) -> Void
    let measured: (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                BrandMark().frame(width: 16, height: 16)
                Text("提醒一下").font(.system(size: 11, weight: .semibold))
                if data.advance {
                    Text("开票预告 · " + timeText(data.reminder.scheduledAt) + " 开票")
                        .font(.system(size: 11, weight: .semibold))
                }
                if data.preview {
                    Text("预览").font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(accent.opacity(0.16), in: Capsule())
                }
                Spacer()
                Button { action(.dismiss) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        .frame(width: 21, height: 21).background(secondarySurface, in: Circle())
                }
                .help("关闭弹窗").accessibilityLabel("关闭弹窗")
            }.foregroundStyle(mutedInk)

            HStack(spacing: 13) {
                Mascot(kind: data.reminder.kind, sticker: data.reminder.sticker)
                    .frame(width: 66, height: 66)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 17))
                VStack(alignment: .leading, spacing: 5) {
                    Text(data.reminder.title).font(.system(size: 18, weight: .semibold))
                        .lineLimit(2).foregroundStyle(ink)
                    if data.advance {
                        Text("可以先准备好场次和票档。").font(.system(size: 12)).foregroundStyle(mutedInk)
                    } else if !data.reminder.message.isEmpty {
                        Text(data.reminder.message).font(.system(size: 12))
                            .lineLimit(3).foregroundStyle(mutedInk)
                    }
                    if data.reminder.kind == .water {
                        Button { action(.expand) } label: {
                            HStack(spacing: 5) {
                                Image(systemName: drinkIcon(data.drink))
                                Text(drinkName(data.drink) + " · " + (data.usesCups ? cupMeasureText(data.amount, size: data.cupSize) + " · " : "") + "\(data.amount) mL")
                                Image(systemName: data.expanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 8, weight: .semibold))
                            }.font(.system(size: 11, weight: .medium))
                                .padding(.vertical, 3).foregroundStyle(ink)
                        }.help("调整饮品和份量").accessibilityLabel("调整饮品和份量")
                    }
                }
                Spacer(minLength: 0)
            }

            if data.expanded && data.reminder.kind == .water {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text("饮品").font(.system(size: 12, weight: .medium))
                        Picker("饮品", selection: $data.drink) {
                            ForEach(DrinkKind.allCases, id: \.self) { value in
                                Text(drinkName(value)).tag(value)
                            }
                        }.labelsHidden().pickerStyle(.menu).fixedSize()
                    }
                    PortionPicker(milliliters: $data.amount, cupSize: $data.cupSize,
                                  usesCups: $data.usesCups, accent: accent)
                }.padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(secondarySurface, in: RoundedRectangle(cornerRadius: 11))
            }

            if (data.reminder.kind == .ticket || data.reminder.kind == .takeout),
               let url = reminderWebURL(data.reminder.link) {
                Link(destination: url) {
                    Label(data.reminder.kind == .ticket ? "打开购票页" : "打开点餐页", systemImage: "arrow.up.right.square")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(accent.opacity(0.22), in: Capsule())
                }
                .help(url.absoluteString)
            }
            if data.advance {
                HStack {
                    Text("开票时还会再提醒").font(.system(size: 11)).foregroundStyle(mutedInk)
                    Spacer()
                    Button("知道了") { action(.dismiss) }.buttonStyle(ActionPill(filled: false))
                }
            } else {
                HStack(spacing: 8) {
                    Button { action(.snooze) } label: {
                        Label("稍后 5 分钟", systemImage: "clock")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 11).frame(height: 29)
                            .foregroundStyle(ink)
                            .background(secondarySurface, in: Capsule())
                    }
                    Spacer()
                    Button { action(.complete) } label: {
                        Label(data.reminder.kind == .water ? "记录饮用" : "完成", systemImage: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 15).frame(height: 29)
                            .foregroundStyle(surfaceColor)
                            .background(ink, in: Capsule())
                    }.disabled(data.reminder.kind == .water && data.amount <= 0)
                }
            }
        }
        .padding(15)
        .frame(width: BannerHost.width)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(ink)
        .tint(accent)
        .buttonStyle(.plain)
        .background(surfaceColor, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(softLine, lineWidth: 1))
        .background(GeometryReader { proxy in
            Color.clear.preference(key: BannerHeight.self, value: proxy.size.height)
        })
        .onPreferenceChange(BannerHeight.self, perform: measured)
        .environment(\.locale, Locale(identifier: "zh_CN"))
    }
}

final class BannerHost {
    fileprivate static let width: CGFloat = 364
    private let store: ReminderStore
    private var queue: [BannerItem] = []
    private var panels: [UUID: NSPanel] = [:]
    private var screen: NSScreen?
    private var displayObserver: NSObjectProtocol?
    private var enabledObserver: AnyCancellable?

    init(store: ReminderStore) {
        self.store = store
        store.onInvalidate = { [weak self] id in
            guard let self else { return }
            self.dismiss { $0.reminder.id == id && !$0.preview }
        }
        enabledObserver = store.$remindersEnabled.sink { [weak self] enabled in
            guard !enabled else { return }
            Chimes.stop()
            self?.dismiss { !$0.preview }
        }
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.screen = nil
            self?.layout()
        }
    }

    deinit {
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        for panel in panels.values { panel.orderOut(nil) }
    }

    func show(_ item: Reminder, preview: Bool = false, advance: Bool = false, userInitiated: Bool = false) {
        guard store.remindersEnabled || preview || userInitiated else { return }
        if !advance && !preview {
            dismiss { $0.advance && !$0.preview && $0.reminder.id == item.id }
        }
        let front = userInitiated || (!preview && item.kind == .ticket)
        if let index = queue.firstIndex(where: { $0.preview == preview && $0.advance == advance && $0.reminder.id == item.id }) {
            let existing = queue[index]
            existing.refresh(item)
            existing.hasAppeared = false
            if front && index > 0 {
                queue.remove(at: index)
                queue.insert(existing, at: 0)
            }
        } else {
            let banner = BannerItem(item, preview: preview, advance: advance)
            queue.insert(banner, at: front ? 0 : queue.endIndex)
        }
        layout()
    }

    private func panel(for data: BannerItem) -> NSPanel {
        if let panel = panels[data.id] { return panel }
        let id = data.id
        let card = BannerCard(data: data, store: store,
                              action: { [weak self] in self?.handle($0, id: id) },
                              measured: { [weak self] _ in
            // After a quick expand/collapse a preference may belong to the previous state.
            self?.measureAfterUpdate(id)
        })
        let view = NSHostingView(rootView: card)
        let window = ReminderPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 178),
                                   styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        window.title = data.preview ? "提醒一下 · 预览" : data.reminder.title
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.animationBehavior = .utilityWindow
        window.contentView = view
        panels[id] = window
        data.height = max(142, ceil(view.fittingSize.height))
        return window
    }

    private func measureHeight(for id: UUID) -> Bool {
        guard let data = queue.first(where: { $0.id == id }),
              let view = panels[id]?.contentView else { return false }
        view.layoutSubtreeIfNeeded()
        let height = max(142, ceil(view.fittingSize.height))
        guard height != data.height else { return false }
        data.height = height
        return true
    }

    private func measureAfterUpdate(_ id: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.measureHeight(for: id) else { return }
            self.layout()
        }
    }

    private func layout() {
        guard !queue.isEmpty else { screen = nil; return }
        if screen == nil {
            screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        }
        guard let frame = screen?.visibleFrame else { return }
        let edge: CGFloat = 14
        var top = frame.maxY - edge
        var spaceLeft = true
        for data in queue {
            guard spaceLeft else {
                panels[data.id]?.orderOut(nil)
                continue
            }
            let window = panel(for: data)
            let bottom = top - data.height
            guard bottom >= frame.minY + edge else {
                window.orderOut(nil)
                spaceLeft = false
                continue
            }
            let rect = NSRect(x: frame.maxX - Self.width - edge, y: bottom,
                              width: Self.width, height: data.height)
            if window.frame != rect {
                window.setFrame(rect, display: true)
                window.invalidateShadow()
            }
            if !window.isVisible { window.orderFrontRegardless() }
            if !data.hasAppeared {
                data.hasAppeared = true
                if data.reminder.sound && data.reminder.effectiveSoundVolume > 0 && (data.preview || store.remindersEnabled) {
                    Chimes.play(data.reminder.soundName, volume: data.reminder.soundVolume)
                }
            }
            top = bottom - 9
        }
    }

    private func handle(_ action: BannerAction, id: UUID) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        let data = queue[index]
        if action == .expand {
            data.expanded.toggle()
            if data.expanded && index > 0 {
                queue.remove(at: index)
                queue.insert(data, at: 0)
            }
            _ = measureHeight(for: id)
            layout()
            measureAfterUpdate(id)
            return
        }
        if !data.preview && !data.advance {
            switch action {
            case .complete:
                panels[id]?.makeFirstResponder(nil)
                guard data.reminder.kind != .water || data.amount > 0 else { return }
                store.complete(data.reminder.id, waterML: data.amount, drink: data.drink, cupSizeML: data.usesCups ? data.cupSize : nil)
            case .snooze:
                store.snooze(data.reminder.id)
            case .dismiss, .expand:
                break
            }
        }
        dismiss { $0.id == id }
    }

    private func dismiss(where matches: (BannerItem) -> Bool) {
        let removed = queue.filter(matches)
        guard !removed.isEmpty else { return }
        queue.removeAll(where: matches)
        for item in removed {
            if let window = panels.removeValue(forKey: item.id) {
                window.orderOut(nil)
                window.contentView = nil
                window.close()
            }
        }
        layout()
    }
}
