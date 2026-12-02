// Manager/main.swift — DockGroup 管理器
// 图形界面：新建 / 重命名 / 删除分组，添加 / 移除 / 排序成员，换图标，生成 App 并打开所在文件夹。
// 只在整理分组时打开，关闭窗口即退出。
import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    var window: NSWindow!
    var sheetWindow: NSWindow?
    var groups: [Group] = []
    var selected = -1
    var sampleMode = false          // --snapshot 用：内存样例数据，不读写磁盘
    var samplePickerEntries: [AppEntry]?
    var onReady: ((NSWindow) -> Void)?

    let groupsTable = NSTableView()
    let membersTable = NSTableView()
    let leftTitle = NSTextField(labelWithString: "分组")
    let groupTitle = NSTextField(labelWithString: "")
    let appStatus = NSTextField(labelWithString: "")
    var btn: [String: NSButton] = [:]

    var current: Group? { (selected >= 0 && selected < groups.count) ? groups[selected] : nil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ensureDirs()
        buildUI()
        reload()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onReady?(window)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    // MARK: - 界面搭建

    private func smallButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.controlSize = .small
        return b
    }

    private func configureTable(_ t: NSTableView, multi: Bool) {
        t.dataSource = self
        t.delegate = self
        t.headerView = nil
        t.rowHeight = 30
        t.style = .inset
        t.allowsMultipleSelection = multi
        t.allowsEmptySelection = true
        t.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        t.autoresizingMask = [.width]
        t.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main")))
    }

    private func makeScroll(_ t: NSTableView) -> NSScrollView {
        let s = FittingScrollView()
        s.documentView = t
        s.hasVerticalScroller = true
        s.autohidesScrollers = true
        s.borderType = .bezelBorder
        return s
    }

    func buildUI() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 560),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        window = w
        w.title = "DockGroup — 应用分组管理器"
        w.minSize = NSSize(width: 820, height: 480)
        w.delegate = self
        w.isReleasedWhenClosed = false
        w.center()
        w.setFrameAutosaveName("DockGroupManagerWindow")
        let c = w.contentView!

        // 左栏：分组列表
        leftTitle.font = .boldSystemFont(ofSize: 13)
        let newBtn = NSButton(title: "＋ 新建…", target: self, action: #selector(newGroup))
        newBtn.bezelStyle = .rounded
        configureTable(groupsTable, multi: false)
        let groupsScroll = makeScroll(groupsTable)
        let renameBtn = smallButton("重命名…", #selector(renameGroup))
        let deleteBtn = smallButton("删除…", #selector(deleteGroup))
        let divider = NSBox()
        divider.boxType = .separator

        // 右栏：成员列表
        groupTitle.font = .boldSystemFont(ofSize: 15)
        groupTitle.lineBreakMode = .byTruncatingMiddle
        let addBtn = NSButton(title: "＋ 添加应用…", target: self, action: #selector(addApps))
        addBtn.bezelStyle = .rounded
        configureTable(membersTable, multi: true)
        let membersScroll = makeScroll(membersTable)
        let removeBtn = smallButton("移除", #selector(removeMembers))
        let upBtn = smallButton("↑", #selector(moveUp))
        let downBtn = smallButton("↓", #selector(moveDown))
        let iconBtn = smallButton("更改图标…", #selector(changeIcon))
        let genBtn = smallButton("生成 App…", #selector(generateApp))
        let revealBtn = smallButton("在 Finder 中显示", #selector(revealApp))
        appStatus.lineBreakMode = .byTruncatingMiddle
        appStatus.font = .systemFont(ofSize: 11)

        btn = ["new": newBtn, "rename": renameBtn, "delete": deleteBtn, "add": addBtn, "remove": removeBtn,
               "up": upBtn, "down": downBtn, "icon": iconBtn, "gen": genBtn, "reveal": revealBtn]

        let views: [NSView] = [leftTitle, newBtn, groupsScroll, renameBtn, deleteBtn, divider, groupTitle, addBtn,
                               membersScroll, removeBtn, upBtn, downBtn, iconBtn, genBtn, revealBtn, appStatus]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(v)
        }

        NSLayoutConstraint.activate([
            // 左栏
            leftTitle.topAnchor.constraint(equalTo: c.topAnchor, constant: 16),
            leftTitle.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            newBtn.centerYAnchor.constraint(equalTo: leftTitle.centerYAnchor),
            newBtn.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -12),
            newBtn.leadingAnchor.constraint(greaterThanOrEqualTo: leftTitle.trailingAnchor, constant: 8),
            groupsScroll.topAnchor.constraint(equalTo: leftTitle.bottomAnchor, constant: 10),
            groupsScroll.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            groupsScroll.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -8),
            groupsScroll.bottomAnchor.constraint(equalTo: renameBtn.topAnchor, constant: -10),
            renameBtn.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12),
            renameBtn.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -12),
            deleteBtn.leadingAnchor.constraint(equalTo: renameBtn.trailingAnchor, constant: 8),
            deleteBtn.centerYAnchor.constraint(equalTo: renameBtn.centerYAnchor),
            divider.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 250),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.topAnchor.constraint(equalTo: c.topAnchor),
            divider.bottomAnchor.constraint(equalTo: c.bottomAnchor),
            // 右栏
            groupTitle.topAnchor.constraint(equalTo: c.topAnchor, constant: 16),
            groupTitle.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 16),
            groupTitle.trailingAnchor.constraint(lessThanOrEqualTo: addBtn.leadingAnchor, constant: -8),
            addBtn.centerYAnchor.constraint(equalTo: groupTitle.centerYAnchor),
            addBtn.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16),
            membersScroll.topAnchor.constraint(equalTo: groupTitle.bottomAnchor, constant: 10),
            membersScroll.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 12),
            membersScroll.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12),
            membersScroll.bottomAnchor.constraint(equalTo: removeBtn.topAnchor, constant: -10),
            // 右栏底部按钮条
            revealBtn.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12),
            genBtn.trailingAnchor.constraint(equalTo: revealBtn.leadingAnchor, constant: -8),
            iconBtn.trailingAnchor.constraint(equalTo: genBtn.leadingAnchor, constant: -8),
            downBtn.trailingAnchor.constraint(equalTo: iconBtn.leadingAnchor, constant: -16),
            upBtn.trailingAnchor.constraint(equalTo: downBtn.leadingAnchor, constant: -4),
            removeBtn.trailingAnchor.constraint(equalTo: upBtn.leadingAnchor, constant: -4),
            appStatus.leadingAnchor.constraint(equalTo: membersScroll.leadingAnchor),
            appStatus.trailingAnchor.constraint(lessThanOrEqualTo: removeBtn.leadingAnchor, constant: -8),
            appStatus.centerYAnchor.constraint(equalTo: removeBtn.centerYAnchor),
        ])
        for b in [removeBtn, upBtn, downBtn, iconBtn, genBtn, revealBtn] {
            b.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -12).isActive = true
        }
    }

    // MARK: - 数据刷新

    func reload(select name: String? = nil) {
        let keep = name ?? current?.name
        groups = sampleMode ? groups : loadGroups()
        iconCache.removeAll()
        if let k = keep, let i = groups.firstIndex(where: { $0.name == k }) {
            selected = i
        } else {
            selected = groups.isEmpty ? -1 : 0
        }
        groupsTable.reloadData()
        membersTable.reloadData()
        if selected >= 0 {
            groupsTable.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
        }
        refreshDetail()
    }

    private func setEnabled(_ keys: [String], _ on: Bool) {
        for k in keys { btn[k]?.isEnabled = on }
    }

    func refreshDetail() {
        guard let g = current else {
            groupTitle.stringValue = "还没有分组 — 点击「＋ 新建…」创建第一个"
            appStatus.stringValue = ""
            setEnabled(["add", "rename", "delete", "icon", "gen", "reveal", "remove", "up", "down"], false)
            return
        }
        groupTitle.stringValue = "\(g.name)  ·  \(g.members.count) 个应用"
        setEnabled(["add", "rename", "delete", "icon", "gen"], true)
        if let p = g.appPath, fm.fileExists(atPath: p) {
            appStatus.stringValue = "● App 已生成：\(p)"
            appStatus.textColor = .systemGreen
            btn["reveal"]?.isEnabled = true
        } else {
            appStatus.stringValue = "○ 尚未生成 App — 点击「生成 App…」"
            appStatus.textColor = .systemOrange
            btn["reveal"]?.isEnabled = false
        }
        refreshMembersState()
    }

    private func refreshMembersState() {
        guard let g = current else { return }
        let rows = membersTable.selectedRowIndexes
        let has = !rows.isEmpty
        btn["remove"]?.isEnabled = has
        btn["up"]?.isEnabled = rows.count == 1 && rows.first! > 0
        btn["down"]?.isEnabled = rows.count == 1 && rows.last! < g.members.count - 1
    }

    private func save(_ g: Group) {
        guard !sampleMode else { return }
        do { try writeConfig(g, managerPath: Bundle.main.bundlePath) }
        catch { showError("保存名单失败", error) }
    }

    // MARK: - 表格数据

    private var iconCache: [String: NSImage] = [:]

    /// 分组在列表里显示的图标：自定义图标 > 已生成 App 的图标 > 按组名渲染的预览图标
    private func groupIcon(_ g: Group) -> NSImage {
        let key = "\(g.name)|\(g.appPath ?? "")|\(fm.fileExists(atPath: g.iconURL.path))"
        if let c = iconCache[key] { return c }
        var icon: NSImage?
        if fm.fileExists(atPath: g.iconURL.path) {
            icon = NSImage(contentsOf: g.iconURL)
        }
        if icon == nil, let p = g.appPath, fm.fileExists(atPath: p) {
            icon = NSImage(contentsOf: URL(fileURLWithPath: p).appendingPathComponent("Contents/Resources/AppIcon.icns"))
        }
        if icon == nil, let data = renderIconPNG(px: 80, draw: { drawLabelIcon(g.name, in: $0) }) {
            icon = NSImage(data: data)
            icon?.size = NSSize(width: 40, height: 40)
        }
        let result = icon ?? NSImage(named: NSImage.applicationIconName) ?? NSImage()
        iconCache[key] = result
        return result
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === groupsTable ? groups.count : (current?.members.count ?? 0)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeAppCell(id)
        if tableView === groupsTable {
            let g = groups[row]
            cell.imageView?.image = groupIcon(g)
            cell.textField?.stringValue = "\(g.name)   ·   \(g.members.count) 个应用"
            cell.textField?.textColor = .labelColor
            cell.toolTip = g.appPath ?? "尚未生成 App"
        } else if let g = current, row < g.members.count {
            let p = g.members[row]
            let exists = fm.fileExists(atPath: p)
            cell.imageView?.image = NSWorkspace.shared.icon(forFile: p)
            cell.textField?.stringValue = exists ? appDisplayName(p) : "\(appDisplayName(p)) — 未找到"
            cell.textField?.textColor = exists ? .labelColor : .secondaryLabelColor
            cell.toolTip = p
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let t = notification.object as? NSTableView else { return }
        if t === groupsTable {
            selected = t.selectedRow
            membersTable.reloadData()
            refreshDetail()
        } else {
            refreshMembersState()
        }
    }

    // MARK: - 通用对话框

    private func askText(title: String, info: String, placeholder: String, preset: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        a.addButton(withTitle: "确定")
        a.addButton(withTitle: "取消")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        tf.placeholderString = placeholder
        tf.stringValue = preset
        a.accessoryView = tf
        a.window.initialFirstResponder = tf
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let v = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    private func nameProblem(_ n: String) -> String? {
        if n.contains("/") || n.contains(":") || n.hasPrefix(".") { return "名称不能包含 / 或 : ，也不能以 . 开头" }
        if n.count > 30 { return "名称太长（最多 30 个字符）" }
        return nil
    }

    private func showError(_ msg: String, _ err: Error?) {
        let a = NSAlert()
        a.messageText = msg
        a.informativeText = (err as? LocalizedError)?.errorDescription ?? (err?.localizedDescription ?? "")
        a.alertStyle = .warning
        a.addButton(withTitle: "好")
        a.runModal()
    }

    // MARK: - 生成 App

    /// 在 appURL 处生成分组 App。已存在时：是 DockGroup 生成的就替换（旧的移到废纸篓），否则拒绝。
    private func writeGroupApp(for g: Group, at appURL: URL) throws {
        if fm.fileExists(atPath: appURL.path) {
            guard isDockGroupApp(appURL) else {
                throw DGError("该位置已有同名的其他应用「\(appURL.lastPathComponent)」，请换个名称或位置")
            }
            try fm.trashItem(at: appURL, resultingItemURL: nil)
        }
        try fm.createDirectory(at: appURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var icon: NSImage?
        if fm.fileExists(atPath: g.iconURL.path) { icon = NSImage(contentsOf: g.iconURL) }
        try buildGroupApp(name: g.name, at: appURL, icon: icon)
    }

    /// 在原位置重新生成（换图标后用）
    private func regenerateInPlace(_ g: Group) throws {
        guard let u = g.appURL else { return }
        try writeGroupApp(for: g, at: u)
        NSWorkspace.shared.noteFileSystemChanged(u.path)
    }

    // MARK: - 分组操作

    @objc func newGroup(_ sender: Any?) {
        guard let name = askText(title: "新建分组", info: "给这一组应用起个名字，例如：AI助手、办公、设计、开发",
                                 placeholder: "分组名称", preset: "") else { return }
        if let p = nameProblem(name) { showError(p, nil); return }
        let g = Group(name: name, appPath: nil, managerPath: nil, members: [])
        if fm.fileExists(atPath: g.configURL.path) { showError("已经有一个叫「\(name)」的分组了", nil); return }
        do {
            try writeConfig(g, managerPath: Bundle.main.bundlePath)
            let appURL = defaultAppsDir.appendingPathComponent("\(name).app", isDirectory: true)
            try writeGroupApp(for: g, at: appURL)
            var created = g
            created.appPath = appURL.path
            try writeConfig(created, managerPath: Bundle.main.bundlePath)
            reload(select: name)
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
            let a = NSAlert()
            a.messageText = "分组「\(name)」已创建"
            a.informativeText = "已打开它所在的文件夹。\n把「\(name).app」拖到 Dock 栏任意位置，然后点击它 →「＋ 添加应用…」就能开始使用。"
            a.addButton(withTitle: "好")
            a.runModal()
        } catch {
            showError("创建分组失败", error)
        }
    }

    @objc func renameGroup(_ sender: Any?) {
        guard let g = current else { return }
        guard let name = askText(title: "重命名分组", info: "「\(g.name)」的新名字：", placeholder: "", preset: g.name),
              name != g.name else { return }
        if let p = nameProblem(name) { showError(p, nil); return }
        if fm.fileExists(atPath: configDir.appendingPathComponent("\(name).txt").path) {
            showError("已经有一个叫「\(name)」的分组了", nil)
            return
        }
        do {
            let dir = g.appURL?.deletingLastPathComponent() ?? defaultAppsDir
            var renamed = Group(name: name, appPath: nil, managerPath: g.managerPath, members: g.members)
            try writeConfig(renamed, managerPath: Bundle.main.bundlePath)
            let oldApp = g.appURL
            let newApp = dir.appendingPathComponent("\(name).app", isDirectory: true)
            // 新图标先沿用旧的自定义图标文件
            if fm.fileExists(atPath: g.iconURL.path) {
                try fm.copyItem(at: g.iconURL, to: renamed.iconURL)
                try? fm.removeItem(at: g.iconURL)
            }
            try writeGroupApp(for: renamed, at: newApp)
            renamed.appPath = newApp.path
            try writeConfig(renamed, managerPath: Bundle.main.bundlePath)
            try fm.trashItem(at: g.configURL, resultingItemURL: nil)
            if let old = oldApp, fm.fileExists(atPath: old.path), isDockGroupApp(old) {
                try? fm.trashItem(at: old, resultingItemURL: nil)
            }
            reload(select: name)
            NSWorkspace.shared.activateFileViewerSelecting([newApp])
            let a = NSAlert()
            a.messageText = "已重命名为「\(name)」"
            a.informativeText = "新图标已生成并打开所在文件夹。\n如果旧图标还在 Dock 上，它会变成问号：请把它从 Dock 拖走，再把新图标拖进去。"
            a.addButton(withTitle: "好")
            a.runModal()
        } catch {
            showError("重命名失败", error)
        }
    }

    @objc func deleteGroup(_ sender: Any?) {
        guard let g = current else { return }
        let a = NSAlert()
        a.messageText = "删除分组「\(g.name)」？"
        a.informativeText = "它的 App 和名单会移到废纸篓。如果图标还在 Dock 上，请手动把它拖出 Dock。"
        a.alertStyle = .warning
        a.addButton(withTitle: "删除")
        a.addButton(withTitle: "取消")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let u = g.appURL, fm.fileExists(atPath: u.path), isDockGroupApp(u) {
            try? fm.trashItem(at: u, resultingItemURL: nil)
        }
        try? fm.trashItem(at: g.configURL, resultingItemURL: nil)
        try? fm.removeItem(at: g.iconURL)
        reload(select: nil)
    }

    @objc func generateApp(_ sender: Any?) {
        guard let g = current else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "在这里生成"
        panel.message = "选择保存「\(g.name).app」的文件夹（之后从那里拖进 Dock）"
        panel.directoryURL = g.appURL?.deletingLastPathComponent() ?? defaultAppsDir
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            let appURL = dir.appendingPathComponent("\(g.name).app", isDirectory: true)
            try writeGroupApp(for: g, at: appURL)
            var updated = g
            updated.appPath = appURL.path
            try writeConfig(updated, managerPath: Bundle.main.bundlePath)
            reload(select: g.name)
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
        } catch {
            showError("生成 App 失败", error)
        }
    }

    @objc func revealApp(_ sender: Any?) {
        guard let u = current?.appURL, fm.fileExists(atPath: u.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([u])
    }

    @objc func changeIcon(_ sender: Any?) {
        guard let g = current else { return }
        if fm.fileExists(atPath: g.iconURL.path) {
            let a = NSAlert()
            a.messageText = "「\(g.name)」正在使用自定义图标"
            a.addButton(withTitle: "选择新图片…")
            a.addButton(withTitle: "恢复默认图标")
            a.addButton(withTitle: "取消")
            let r = a.runModal()
            if r == .alertSecondButtonReturn {
                do {
                    try fm.removeItem(at: g.iconURL)
                    try regenerateInPlace(g)
                    NSWorkspace.shared.noteFileSystemChanged(g.iconURL.path)
                    btn["icon"]?.isEnabled = true
                } catch { showError("恢复默认图标失败", error) }
                return
            }
            guard r == .alertFirstButtonReturn else { return }
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .icns]
        panel.message = "为「\(g.name)」选择一张图标图片（PNG / JPG / ICNS 均可）"
        guard panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }
        do {
            guard let png = renderIconPNG(px: 1024, draw: { drawCustomIcon(img, in: $0) }) else {
                throw DGError("图片转换失败")
            }
            try png.write(to: g.iconURL, options: .atomic)
            try regenerateInPlace(g)
            reload(select: g.name)
        } catch {
            showError("更改图标失败", error)
        }
    }

    // MARK: - 成员操作

    @objc func addApps(_ sender: Any?) {
        guard var g = current, sheetWindow == nil else { return }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 600),
                             styleMask: [], backing: .buffered, defer: false)
        let pv = AppPickerView(existing: Set(g.members), entries: samplePickerEntries)
        pv.onAdd = { picked in
            for e in picked where !g.members.contains(e.path) { g.members.append(e.path) }
            self.save(g)
            self.window.endSheet(sheet, returnCode: .OK)
        }
        pv.onCancel = { self.window.endSheet(sheet, returnCode: .cancel) }
        sheet.contentView = pv
        sheetWindow = sheet
        window.beginSheet(sheet) { _ in
            self.sheetWindow = nil
            self.reload(select: g.name)
        }
    }

    @objc func removeMembers(_ sender: Any?) {
        guard var g = current else { return }
        let rows = membersTable.selectedRowIndexes
        guard !rows.isEmpty else { NSSound.beep(); return }
        for i in rows.reversed() where i < g.members.count { g.members.remove(at: i) }
        save(g)
        reload(select: g.name)
    }

    @objc func moveUp(_ sender: Any?) { move(-1) }
    @objc func moveDown(_ sender: Any?) { move(1) }

    private func move(_ delta: Int) {
        guard var g = current else { return }
        let rows = membersTable.selectedRowIndexes
        guard rows.count == 1, let i = rows.first else { NSSound.beep(); return }
        let j = i + delta
        guard j >= 0, j < g.members.count else { return }
        g.members.swapAt(i, j)
        save(g)
        membersTable.reloadData()
        membersTable.selectRowIndexes(IndexSet(integer: j), byExtendingSelection: false)
        refreshMembersState()
    }
}

// MARK: - 入口与自动化测试钩子

/// 抓取窗口框架（含窗口背景与标题栏），比只抓 contentView 更接近真实效果
func snapshot(_ view: NSView, to url: URL) {
    let v = view.window?.contentView?.superview ?? view
    v.layoutSubtreeIfNeeded()
    let bounds = v.bounds
    // 离屏渲染时动态颜色没有外观可参照，显式指定浅色外观
    var captured: NSBitmapImageRep?
    if let aqua = NSAppearance(named: .aqua) {
        aqua.performAsCurrentDrawingAppearance {
            if let rep = v.bitmapImageRepForCachingDisplay(in: bounds) {
                v.cacheDisplay(in: bounds, to: rep)
                captured = rep
            }
        }
    }
    guard let rep = captured else { print("snapshot: no rep"); return }
    guard let data = rep.representation(using: .png, properties: [:]) else { print("snapshot: no data"); return }
    do { try data.write(to: url); print("snapshot: \(url.path)") } catch { print("snapshot: \(error)") }
}

let args = CommandLine.arguments

if let i = args.firstIndex(of: "--make-icon"), i + 2 < args.count {
    do {
        try writeIcon(label: args[i + 1], custom: nil, to: URL(fileURLWithPath: args[i + 2]))
        print("icon: OK")
        exit(0)
    } catch { print("icon: FAILED \(error)"); exit(1) }
}

if let i = args.firstIndex(of: "--test-create"), i + 2 < args.count {
    // 用界面同一套函数生成一个分组 App，供自动化验证
    do {
        try buildGroupApp(name: args[i + 1], at: URL(fileURLWithPath: args[i + 2]), icon: nil)
        print("build: OK")
        exit(0)
    } catch { print("build: FAILED \(error)"); exit(1) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

/// 截图用的样例应用：只用 macOS 自带应用，不暴露本机装了什么
func stockAppPath(_ name: String) -> String? {
    let candidates = ["/System/Applications/\(name).app", "/System/Cryptexes/App/System/Applications/\(name).app"]
    return candidates.first { fm.fileExists(atPath: $0) }
}

func sampleApps(_ names: [String]) -> [AppEntry] {
    names.compactMap { n in
        stockAppPath(n).map { AppEntry(path: $0, name: appDisplayName($0), icon: NSWorkspace.shared.icon(forFile: $0)) }
    }
}

if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    // 截图验证：样例数据渲染主窗口 + 添加应用 sheet，不读写用户配置
    let dir = URL(fileURLWithPath: args[i + 1])
    delegate.sampleMode = true
    delegate.samplePickerEntries = sampleApps([
        "Safari", "Mail", "Calendar", "Notes", "Maps", "Messages", "Photos", "Music", "Preview", "QuickTime Player",
        "Terminal", "Utilities/Script Editor", "Utilities/Activity Monitor", "Utilities/Disk Utility",
        "Utilities/Console", "FaceTime", "Freeform", "Reminders", "Contacts", "Dictionary",
    ])
    // 真实生成一个样例分组 App，让截图呈现"已生成"状态和真实图标
    let sampleApp = URL(fileURLWithPath: "/tmp/DockGroupSample/工作效率.app", isDirectory: true)
    try? buildGroupApp(name: "工作效率", at: sampleApp, icon: nil)
    delegate.groups = [
        Group(name: "工作效率", appPath: fm.fileExists(atPath: sampleApp.path) ? sampleApp.path : nil, managerPath: nil,
              members: ["Safari", "Mail", "Calendar", "Notes", "Maps"].compactMap { stockAppPath($0) }),
        Group(name: "创意设计", appPath: nil, managerPath: nil,
              members: ["Photos", "Music", "Preview", "QuickTime Player"].compactMap { stockAppPath($0) }),
        Group(name: "开发工具", appPath: nil, managerPath: nil,
              members: ["Terminal", "Utilities/Script Editor"].compactMap { stockAppPath($0) }),
    ]
    delegate.onReady = { w in
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            snapshot(w.contentView!, to: dir.appendingPathComponent("manager-main.png"))
            delegate.addApps(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let s = delegate.sheetWindow {
                    snapshot(s.contentView!, to: dir.appendingPathComponent("manager-picker.png"))
                }
                exit(0)
            }
        }
    }
}

app.run()
