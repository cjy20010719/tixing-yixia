import AppKit
import Sparkle

@MainActor
final class AppUpdates: NSObject, NSMenuItemValidation, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private let localFeedKey = "mellow.releaseFeedURL"
    private var started = false
    private var availableVersion: String?
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                          userDriver: SPUStandardUserDriver(hostBundle: .main, delegate: self),
                                          delegate: self)

    private var bundledFeed: String? { Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String }
    private var feed: URL? { Self.secureFeed(bundledFeed ?? UserDefaults.standard.string(forKey: localFeedKey)) }
    private var canSetFeed: Bool { bundledFeed == nil }

    static func secureFeed(_ value: String?) -> URL? {
        guard let value,
              let parts = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines),
                                        encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.fragment == nil else { return nil }
        return parts.url
    }

    func feedURLString(for updater: SPUUpdater) -> String? { feed?.absoluteString }

    func startIfConfigured() throws {
        guard feed != nil, !started else { return }
        try updater.start()
        started = true
    }

    func addMenuItems(to menu: NSMenu) {
        func add(_ title: String, _ selector: Selector) {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.target = self
        }
        add("检查更新…", #selector(checkForUpdates(_:)))
        add("自动检查更新", #selector(toggleAutomaticChecks(_:)))
        add("自动下载并安装", #selector(toggleAutomaticInstall(_:)))
        if canSetFeed { add("设置更新地址…", #selector(changeFeed(_:))) }
    }

    var menuTitle: String { availableVersion.map { "软件更新 · 有新版本 " + $0 } ?? "软件更新" }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkForUpdates(_:)):
            item.title = availableVersion.map { "查看更新（" + $0 + "）…" } ?? "检查更新…"
            return !started || updater.canCheckForUpdates
        case #selector(toggleAutomaticChecks(_:)):
            item.state = updater.automaticallyChecksForUpdates ? .on : .off
        case #selector(toggleAutomaticInstall(_:)):
            item.state = updater.automaticallyChecksForUpdates && updater.automaticallyDownloadsUpdates ? .on : .off
            return updater.automaticallyChecksForUpdates && updater.allowsAutomaticUpdates
        case #selector(changeFeed(_:)):
            return !started || !updater.sessionInProgress
        default: break
        }
        return true
    }

    @objc func toggleAutomaticChecks(_ sender: NSMenuItem) {
        updater.automaticallyChecksForUpdates.toggle()
    }

    @objc func toggleAutomaticInstall(_ sender: NSMenuItem) {
        guard updater.automaticallyChecksForUpdates, updater.allowsAutomaticUpdates else { return }
        updater.automaticallyDownloadsUpdates.toggle()
    }

    @objc func checkForUpdates(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        if feed == nil, canSetFeed {
            let alert = NSAlert()
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            alert.messageText = "尚未接入更新频道"
            alert.informativeText = "当前版本为 " + version + "。接入「提醒一下」的正式更新地址后，即可检查并接收新版本。"
            alert.addButton(withTitle: "好")
            alert.addButton(withTitle: "设置更新地址…")
            if alert.runModal() == .alertSecondButtonReturn { changeFeed(nil) }
            return
        }
        do {
            guard feed != nil else { throw URLError(.badURL) }
            try startIfConfigured()
            if updater.canCheckForUpdates { updater.checkForUpdates() }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "无法开始检查更新"
            alert.runModal()
        }
    }

    @objc private func changeFeed(_ sender: Any?) {
        guard canSetFeed, !started || !updater.sessionInProgress else { return }
        let alert = NSAlert()
        alert.messageText = "设置更新地址"
        alert.informativeText = "请输入「提醒一下」发布时提供的 HTTPS 更新地址。应用会验证更新签名。"
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 330, height: 24))
        input.placeholderString = "https://…/appcast.xml"
        input.setAccessibilityLabel("更新地址")
        input.stringValue = feed?.absoluteString ?? ""
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        alert.addButton(withTitle: "保存并检查")
        alert.addButton(withTitle: "取消")
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        while alert.runModal() == .alertFirstButtonReturn {
            if let address = Self.secureFeed(input.stringValue) {
                UserDefaults.standard.set(address.absoluteString, forKey: localFeedKey)
                checkForUpdates(nil)
                return
            }
            alert.informativeText = "请输入含有主机名的完整 HTTPS 地址，地址中不能包含账号、密码或页内锚点。"
        }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        NSApp.activationPolicy() == .regular && NSApp.isActive
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        availableVersion = state.userInitiated ? nil : update.displayVersionString
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { availableVersion = nil }
    func standardUserDriverWillFinishUpdateSession() { availableVersion = nil }
}
