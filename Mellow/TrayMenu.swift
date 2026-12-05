import AppKit
import SwiftUI
import Combine
import ServiceManagement

final class TrayMenu: NSObject, NSMenuDelegate {
    private let store: ReminderStore
    private let updates: AppUpdates
    private let showMain: () -> Void
    private let createReminder: () -> Void
    private let showSettings: () -> Void
    private let showPending: (Reminder) -> Void
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let scheduledItem = NSMenuItem(title: "定时提醒", action: nil, keyEquivalent: "")
    private let login = SMAppService.loginItem(identifier: "com.chenshanglong.remindme.login")
    private var popover: NSPopover?
    private var enabledObserver: AnyCancellable?
    private var resetFeedback: DispatchWorkItem?

    init(store: ReminderStore, updates: AppUpdates, showMain: @escaping () -> Void, create: @escaping () -> Void,
         settings: @escaping () -> Void, pending: @escaping (Reminder) -> Void) {
        self.store = store
        self.updates = updates
        self.showMain = showMain
        self.createReminder = create
        self.showSettings = settings
        self.showPending = pending
        super.init()
        menu.delegate = self
        status.menu = menu
        scheduledItem.target = self
        scheduledItem.action = #selector(toggleReminders)
        scheduledItem.toolTip = "控制所有定时提醒，包括开票提醒"
        enabledObserver = store.$remindersEnabled.sink { [weak self] enabled in
            guard let self else { return }
            self.resetFeedback?.cancel()
            self.scheduledItem.state = enabled ? .on : .off
            self.updateStatusIcon(enabled: enabled)
        }
    }

    private func updateStatusIcon(enabled: Bool, feedback: String? = nil) {
        guard let button = status.button else { return }
        let state = enabled ? "定时提醒已开启" : "定时提醒已关闭"
        let description = (feedback ?? "提醒一下") + " · " + state
        let icon = NSImage(systemSymbolName: feedback == nil ? "bell" : "checkmark.circle", accessibilityDescription: description)
        icon?.isTemplate = true
        button.image = icon
        button.imagePosition = .imageOnly
        button.appearsDisabled = !enabled
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }

    private func action(_ title: String, _ selector: Selector, in target: NSMenu, value: Any? = nil) -> NSMenuItem {
        let item = target.addItem(withTitle: title, action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = value
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        menu.removeAllItems()
        menu.addItem(scheduledItem)
        menu.addItem(.separator())
        _ = action("打开提醒一下", #selector(openMain), in: menu)
        if let next = store.upcomingReminder, let date = store.upcomingDate {
            let title = String(next.title.prefix(28))
            let prefix = next.advanceDate == date ? "开票预告" : "下一个提醒"
            menu.addItem(.sectionHeader(title: prefix + " · " + reminderWhen(date, relativeTo: store.now) + "  " + title))
        }
        let pending = store.reminders.filter { $0.pendingSince != nil }
        if !pending.isEmpty {
            let group = NSMenuItem(title: "已到点，待处理（\(pending.count)）", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for item in pending {
                _ = action(item.title, #selector(processPending(_:)), in: sub, value: item.id)
            }
            group.submenu = sub
            menu.addItem(group)
        }
        _ = action("新建提醒…", #selector(create), in: menu)
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "快捷记一杯 · 今日 \(store.waterTodayML) mL"))
        for drink in QuickDrinks.all {
            let item = action(drink.title, #selector(logFavorite(_:)), in: menu, value: drink.id)
            item.image = NSImage(systemSymbolName: drinkIcon(drink.drink), accessibilityDescription: nil)
        }
        _ = action("自选饮品与常用份量…", #selector(customDrink), in: menu)
        menu.addItem(.separator())
        let loginItem = action("登录时在菜单栏启动", #selector(toggleLogin), in: menu)
        switch login.status {
        case .enabled: loginItem.state = .on
        case .requiresApproval:
            loginItem.state = .mixed
            _ = action("在系统设置中允许登录项…", #selector(openLoginSettings), in: menu)
        default: loginItem.state = .off
        }
        _ = action("外观设置…", #selector(settings), in: menu)
        let updateGroup = NSMenuItem(title: updates.menuTitle, action: nil, keyEquivalent: "")
        let updateMenu = NSMenu()
        updates.addMenuItems(to: updateMenu)
        updateGroup.submenu = updateMenu
        menu.addItem(updateGroup)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出提醒一下", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func openMain() { showMain() }
    @objc private func create() { createReminder() }
    @objc private func settings() { showSettings() }
    @objc private func toggleReminders() { store.setRemindersEnabled(!store.remindersEnabled) }
    @objc private func processPending(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let item = store.reminders.first(where: { $0.id == id && $0.pendingSince != nil }) else { return }
        showPending(item)
    }
    @objc private func logFavorite(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let favorite = QuickDrinks.all.first(where: { $0.id == id }) else { return }
        store.logWater(favorite.milliliters, drink: favorite.drink, cupSizeML: favorite.cupSizeML)
        resetFeedback?.cancel()
        updateStatusIcon(enabled: store.remindersEnabled, feedback: "已记录 " + favorite.title)
        let reset = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.updateStatusIcon(enabled: self.store.remindersEnabled)
        }
        resetFeedback = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: reset)
    }

    @objc private func customDrink() {
        showPopover { close in DrinkSheet(store: self.store, initialDrink: .water, onClose: close) }
    }

    private func showPopover<Content: View>(_ content: @escaping (@escaping () -> Void) -> Content) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let button = self.status.button else { return }
            self.popover?.performClose(nil)
            let popup = NSPopover()
            popup.behavior = .transient
            let form = content { [weak popup] in popup?.performClose(nil) }
            popup.contentViewController = NSHostingController(rootView: form.environment(\.locale, Locale(identifier: "zh_CN")))
            self.popover = popup
            popup.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popup.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func toggleLogin() {
        do {
            switch login.status {
            case .enabled, .requiresApproval: try login.unregister()
            default:
                try login.register()
                if login.status == .requiresApproval {
                    let alert = NSAlert()
                    alert.messageText = "需要在系统设置中允许登录项"
                    alert.informativeText = "允许「提醒一下」在后台运行后，下次登录时就会出现菜单栏铃铛。"
                    alert.addButton(withTitle: "打开系统设置")
                    alert.addButton(withTitle: "稍后")
                    if alert.runModal() == .alertFirstButtonReturn { openLoginSettings() }
                }
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "未能更新登录启动设置"
            alert.runModal()
        }
    }
}
