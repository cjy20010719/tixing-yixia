import AppKit

// LaunchServices starts the containing bundle so normal opens reuse its process.
let helperURL = Bundle.main.bundleURL
let applicationURL = (0..<4).reduce(helperURL) { url, _ in url.deletingLastPathComponent() }
let identifier = "com.chenshanglong.remindme"
guard Bundle(url: applicationURL)?.bundleIdentifier == identifier else { exit(1) }
guard NSRunningApplication.runningApplications(withBundleIdentifier: identifier).isEmpty else { exit(0) }

let config = NSWorkspace.OpenConfiguration()
config.activates = false
config.createsNewApplicationInstance = false
config.arguments = ["--menu-bar-login"]
NSWorkspace.shared.openApplication(at: applicationURL, configuration: config) { app, _ in
    exit(app == nil ? 1 : 0)
}
RunLoop.main.run()
