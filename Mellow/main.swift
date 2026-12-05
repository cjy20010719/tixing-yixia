import AppKit
import SwiftUI

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var window: NSWindow!
    private var store: ReminderStore!
    private var banners: BannerHost!
    private var tray: TrayMenu!
    private let updates = AppUpdates()
    private var defaultsObserver: NSObjectProtocol?
    private var appliedMode: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyAppearance()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyAppearance() }
        }
        store = ReminderStore()
        banners = BannerHost(store: store)
        store.onFire = { [weak self] item in self?.banners.show(item) }
        store.onAdvance = { [weak self] item in self?.banners.show(item, advance: true) }
        buildMenus()
        do { try updates.startIfConfigured() }
        catch { NSLog("无法启动软件更新：%@", error.localizedDescription) }
        let root = Dashboard(store: store, pending: { [weak self] item in self?.banners.show(item, userInitiated: true) },
                             preview: { [weak self] item in self?.banners.show(item, preview: true) })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 980, height: 685),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        self.window = window
        window.title = "提醒一下"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 545)
        window.contentView = NSHostingView(rootView: root.ignoresSafeArea())
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("RemindMe.MainWindow")
        if !menuBarLogin { showWindow() }
        store.checkDue()
    }

    private func applyAppearance() {
        let mode = UserDefaults.standard.string(forKey: "mellow.appearance") ?? "system"
        guard appliedMode != mode else { return }
        appliedMode = mode
        switch mode {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    private func command(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func buildMenus() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu(title: "提醒一下")
        updates.addMenuItems(to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(command("外观设置…", #selector(settings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏提醒一下", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出提醒一下", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let file = NSMenu(title: "提醒")
        file.addItem(command("新建提醒…", #selector(addReminder), "n"))
        file.addItem(command("记一杯…", #selector(logDrink), "d"))
        file.addItem(.separator())
        file.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem(); fileItem.submenu = file; main.addItem(fileItem)

        let edit = NSMenu(title: "编辑")
        for (title, selector, key) in [("撤销", "undo:", "z"), ("重做", "redo:", "Z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let editItem = NSMenuItem(); editItem.submenu = edit; main.addItem(editItem)
        let windows = NSMenu(title: "窗口")
        windows.addItem(command("显示提醒台", #selector(showWindow)))
        windows.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        let windowsItem = NSMenuItem(); windowsItem.submenu = windows; main.addItem(windowsItem)
        NSApp.windowsMenu = windows
        NSApp.mainMenu = main

        tray = TrayMenu(store: store, updates: updates,
                        showMain: { [weak self] in self?.showWindow() },
                        create: { [weak self] in self?.addReminder() },
                        settings: { [weak self] in self?.settings() },
                        pending: { [weak self] item in self?.banners.show(item, userInitiated: true) })
    }

    @objc func showWindow() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow, closingWindow === window else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    private func show(_ screen: Notification.Name) {
        showWindow()
        guard window?.attachedSheet == nil else { return }
        NotificationCenter.default.post(name: screen, object: nil)
    }
    @objc func addReminder() { show(.openMellowEditor) }
    @objc func logDrink() { show(.openMellowDiary) }
    @objc func settings() { show(.openMellowAppearance) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

let menuBarLogin = CommandLine.arguments.contains("--menu-bar-login")
let app = NSApplication.shared
app.setActivationPolicy(menuBarLogin ? .accessory : .regular)
let appDelegate = MainActor.assumeIsolated { ApplicationDelegate() }
app.delegate = appDelegate
app.run()
