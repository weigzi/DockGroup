// Launcher/main.swift — 分组启动器（每个分组 App 的内核）
// 点击 Dock 图标 → 弹菜单选应用 → 启动 → 自己退出。平时零常驻、零权限。
import AppKit

func currentGroup() -> Group {
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "DockGroup"
    let url = configDir.appendingPathComponent("\(name).txt")
    var g = fm.fileExists(atPath: url.path)
        ? parseConfig(url)
        : Group(name: name, appPath: nil, managerPath: nil, members: [])
    // 自愈：记住自己被放到了哪里，管理器才能"在 Finder 中显示"
    if g.appPath != Bundle.main.bundlePath {
        g.appPath = Bundle.main.bundlePath
        try? writeConfig(g)
    }
    return g
}

func findManager() -> URL? {
    if let m = currentGroup().managerPath, fm.fileExists(atPath: m) { return URL(fileURLWithPath: m) }
    let candidates = [
        "/Applications/DockGroup.app",
        fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/DockGroup.app").path,
    ]
    return candidates.first { fm.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var menuOpen = false
    private var pickerWindow: NSWindow?
    private let menutest = CommandLine.arguments.contains("--menutest")

    func applicationDidFinishLaunching(_ notification: Notification) {
        showMenu()
    }

    // 分组 App 已在运行时再次点击 Dock 图标
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if pickerWindow == nil { showMenu() }
        return false
    }

    private func makeMenu() -> NSMenu {
        let g = currentGroup()
        let menu = NSMenu()
        if g.members.isEmpty {
            let hint = NSMenuItem(title: "「\(g.name)」还是空的，先添加应用：", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        } else {
            for p in g.members {
                let exists = fm.fileExists(atPath: p)
                let item = NSMenuItem(title: exists ? appDisplayName(p) : "\(appDisplayName(p))（未找到）",
                                      action: #selector(launchApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = p
                let icon = NSWorkspace.shared.icon(forFile: p)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        let add = NSMenuItem(title: "＋ 添加应用…", action: #selector(openPicker(_:)), keyEquivalent: "")
        add.target = self
        menu.addItem(add)
        let manage = NSMenuItem(title: "⚙︎ 管理分组…", action: #selector(openManager(_:)), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        let edit = NSMenuItem(title: "✏︎ 编辑名单", action: #selector(editConfig(_:)), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
        return menu
    }

    private func showMenu() {
        guard !menuOpen else { return }
        menuOpen = true
        let menu = makeMenu()
        if menutest {
            // 自动化测试：1.5 秒后自动收起菜单，验证"未选择也能自行退出"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { menu.cancelTracking() }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        menuOpen = false
        // 菜单关闭后给 action 一点分发时间，再决定是否退出
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.pickerWindow == nil else { return }
            NSApp.terminate(nil)
        }
    }

    @objc private func launchApp(_ sender: NSMenuItem) {
        guard let p = sender.representedObject as? String, fm.fileExists(atPath: p) else { NSSound.beep(); return }
        NSWorkspace.shared.open(URL(fileURLWithPath: p))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }

    @objc private func openPicker(_ sender: NSMenuItem) {
        var g = currentGroup()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 600),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "添加应用到「\(g.name)」"
        w.delegate = self
        let pv = AppPickerView(existing: Set(g.members))
        pv.onAdd = { picked in
            for e in picked where !g.members.contains(e.path) { g.members.append(e.path) }
            try? writeConfig(g)
            w.close()
        }
        pv.onCancel = { w.close() }
        w.contentView = pv
        pickerWindow = w
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        pickerWindow = nil
        NSApp.terminate(nil)
    }

    @objc private func openManager(_ sender: NSMenuItem) {
        if let m = findManager() {
            NSWorkspace.shared.open(m)
        } else {
            let a = NSAlert()
            a.messageText = "未找到 DockGroup 管理器"
            a.informativeText = "请把 DockGroup.app 放到「应用程序」文件夹后再试。"
            a.addButton(withTitle: "好")
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
        }
        NSApp.terminate(nil)
    }

    @objc private func editConfig(_ sender: NSMenuItem) {
        let g = currentGroup()
        ensureDirs()
        if !fm.fileExists(atPath: g.configURL.path) { try? writeConfig(g) }
        NSWorkspace.shared.open(g.configURL)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
    }
}

if CommandLine.arguments.contains("--selftest") {
    print("configDir: \(configDir.path)")
    print("apps: \(appDisplayName("/Applications/Doubao.app")) | \(appDisplayName("/Applications/ChatGPT.app"))")
    print("system apps found: \(systemApps().count)")
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
