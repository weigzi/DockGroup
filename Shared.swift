// Shared.swift — DockGroup 公共部分
// 配置读写 / 系统应用扫描 / 图标生成 / 组装分组 App / 应用选择器视图
import AppKit

// MARK: - 路径

let fm = FileManager.default
let configDir: URL = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("DockGroups", isDirectory: true)
let defaultAppsDir: URL = fm.homeDirectoryForCurrentUser
    .appendingPathComponent("Applications/DockGroups", isDirectory: true)

struct DGError: LocalizedError {
    let msg: String
    init(_ m: String) { msg = m }
    var errorDescription: String? { msg }
}

// MARK: - 分组数据（一个分组 = 一个 .txt 名单 + 一个生成的 .app）

struct Group {
    let name: String
    var appPath: String?       // 生成的分组 App 所在位置
    var managerPath: String?   // 生成它的管理器位置（供启动器直达管理器）
    var members: [String]      // 应用路径，顺序即菜单顺序

    var configURL: URL { configDir.appendingPathComponent("\(name).txt") }
    var appURL: URL? { appPath.map { URL(fileURLWithPath: $0) } }
    var iconURL: URL { configDir.appendingPathComponent("\(name).icon.png") }
}

func ensureDirs() {
    try? fm.createDirectory(at: configDir, withIntermediateDirectories: true)
    try? fm.createDirectory(at: defaultAppsDir, withIntermediateDirectories: true)
}

func parseConfig(_ url: URL) -> Group {
    let name = url.deletingPathExtension().lastPathComponent
    let raw = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    var appPath: String?
    var managerPath: String?
    var members: [String] = []
    for line in raw.split(separator: "\n") {
        let s = line.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { continue }
        if s.hasPrefix("#") {
            if s.hasPrefix("# app:") {
                appPath = String(s.dropFirst("# app:".count)).trimmingCharacters(in: .whitespaces)
            } else if s.hasPrefix("# manager:") {
                managerPath = String(s.dropFirst("# manager:".count)).trimmingCharacters(in: .whitespaces)
            }
            continue
        }
        members.append(s)
    }
    return Group(name: name, appPath: appPath, managerPath: managerPath, members: members)
}

@discardableResult
func writeConfig(_ g: Group, managerPath: String? = nil) throws -> URL {
    ensureDirs()
    var lines = ["# DockGroup 分组配置：\(g.name)"]
    if let p = g.appPath { lines.append("# app: \(p)") }
    if let m = managerPath ?? g.managerPath { lines.append("# manager: \(m)") }
    lines.append("# 一行一个应用路径；以 # 开头的行是注释。删除一行 = 从分组移除")
    lines.append(contentsOf: g.members)
    try (lines.joined(separator: "\n") + "\n").write(to: g.configURL, atomically: true, encoding: .utf8)
    return g.configURL
}

func loadGroups() -> [Group] {
    ensureDirs()
    let items = (try? fm.contentsOfDirectory(at: configDir, includingPropertiesForKeys: nil)) ?? []
    return items
        .filter { $0.pathExtension == "txt" }
        .map { parseConfig($0) }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// Finder 显示名（本地化名），统一去掉 .app 后缀
func cleanAppName(_ displayName: String) -> String {
    displayName.hasSuffix(".app") ? String(displayName.dropLast(4)) : displayName
}

func appDisplayName(_ path: String) -> String {
    let d = fm.displayName(atPath: path)
    return d.isEmpty ? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent : cleanAppName(d)
}

/// 判断某个 .app 是否由 DockGroup 生成（避免误动用户同名应用）
func isDockGroupApp(_ url: URL) -> Bool {
    guard let plist = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) else { return false }
    return plist["DockGroupGroup"] is String
}

// MARK: - 系统应用扫描

struct AppEntry {
    let path: String
    let name: String
    let icon: NSImage
}

func systemApps() -> [AppEntry] {
    let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true)
    var dirs: [URL] = [
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
        URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true),  // macOS 15 起 Safari 在这里
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        userApps,
    ]
    // 用户常把应用分类放进子文件夹：再往下扫一层
    for d in [URL(fileURLWithPath: "/Applications", isDirectory: true), userApps] {
        let subs = (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [URLResourceKey.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for s in subs where s.pathExtension != "app" && s.lastPathComponent != "DockGroups" {
            if (try? s.resourceValues(forKeys: [URLResourceKey.isDirectoryKey]).isDirectory) == true {
                dirs.append(s)
            }
        }
    }
    var seen = Set<String>()
    var out: [AppEntry] = []
    for d in dirs {
        let items = (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for u in items where u.pathExtension == "app" && seen.insert(u.path).inserted {
            out.append(AppEntry(path: u.path, name: appDisplayName(u.path), icon: NSWorkspace.shared.icon(forFile: u.path)))
        }
    }
    if fm.fileExists(atPath: finder.path) {
        out.append(AppEntry(path: finder.path, name: appDisplayName(finder.path), icon: NSWorkspace.shared.icon(forFile: finder.path)))
    }
    out.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    return out
}

// MARK: - 图标生成

/// 在指定像素尺寸的位图上绘制，返回 PNG
func renderIconPNG(px: Int, draw: (NSRect) -> Void) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    draw(NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

/// 默认图标：蓝底圆角方块 + 组名（字号随字数自适应）
func drawLabelIcon(_ label: String, in r: NSRect) {
    let base = r.width
    let rect = r.insetBy(dx: base * 0.06, dy: base * 0.06)
    let path = NSBezierPath(roundedRect: rect, xRadius: base * 0.20, yRadius: base * 0.20)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.32, green: 0.47, blue: 0.96, alpha: 1),
        NSColor(calibratedRed: 0.16, green: 0.24, blue: 0.72, alpha: 1),
    ])?.draw(in: path, angle: -90)
    let n = label.count
    let fontSize = base * (n <= 2 ? 0.40 : n <= 4 ? 0.26 : n <= 6 ? 0.20 : 0.16)
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    let text = NSAttributedString(string: label, attributes: [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: para,
    ])
    let ts = text.size()
    text.draw(at: NSPoint(x: (base - ts.width) / 2, y: (base - ts.height) / 2))
}

/// 自定义图片：等比缩放、居中、留边
func drawCustomIcon(_ image: NSImage, in r: NSRect) {
    var s = image.size
    guard s.width > 0, s.height > 0 else { return }
    let inner = r.insetBy(dx: r.width * 0.08, dy: r.height * 0.08)
    let k = min(inner.width / s.width, inner.height / s.height)
    s = NSSize(width: s.width * k, height: s.height * k)
    image.draw(in: NSRect(x: inner.midX - s.width / 2, y: inner.midY - s.height / 2, width: s.width, height: s.height),
               from: .zero, operation: .sourceOver, fraction: 1)
}

func writeIcon(label: String, custom: NSImage?, to url: URL) throws {
    let tmp = fm.temporaryDirectory.appendingPathComponent("DockGroup-\(UUID().uuidString).iconset", isDirectory: true)
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }
    let specs: [(Int, String)] = [
        (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"), (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
        (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"), (256, "icon_256x256.png"),
        (512, "icon_256x256@2x.png"), (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
    ]
    for (px, name) in specs {
        guard let data = renderIconPNG(px: px, draw: { r in
            if let c = custom { drawCustomIcon(c, in: r) } else { drawLabelIcon(label, in: r) }
        }) else { throw DGError("图标渲染失败") }
        try data.write(to: tmp.appendingPathComponent(name))
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    p.arguments = ["-c", "icns", tmp.path, "-o", url.path]
    try p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw DGError("iconutil 生成 icns 失败") }
}

// MARK: - 组装分组 App

func stableHash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(format: "%016x", h)
}

/// 用管理器内置的启动器模板组装一个分组 App（名字、图标、唯一 BundleID、ad-hoc 签名）
func buildGroupApp(name: String, at appURL: URL, icon: NSImage?) throws {
    guard let launcher = Bundle.main.resourceURL?.appendingPathComponent("DockGroupLauncher"),
          fm.fileExists(atPath: launcher.path) else {
        throw DGError("找不到启动器模板（DockGroupLauncher），请重新安装 DockGroup.app")
    }
    let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
    let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
    let res = contents.appendingPathComponent("Resources", isDirectory: true)
    try fm.createDirectory(at: macos, withIntermediateDirectories: true)
    try fm.createDirectory(at: res, withIntermediateDirectories: true)
    try fm.copyItem(at: launcher, to: macos.appendingPathComponent("DockGroupLauncher"))

    let plist: [String: Any] = [
        "CFBundleName": name,
        "CFBundleDisplayName": name,
        "CFBundleIdentifier": "com.weigang.dockgroup." + stableHash(name),
        "CFBundleExecutable": "DockGroupLauncher",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.0",
        "CFBundleVersion": "1",
        "CFBundleIconFile": "AppIcon",
        "LSMinimumSystemVersion": "12.0",
        "LSUIElement": true,
        "NSHighResolutionCapable": true,
        "NSPrincipalClass": "NSApplication",
        "DockGroupGroup": name,
    ]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    try writeIcon(label: name, custom: icon, to: res.appendingPathComponent("AppIcon.icns"))

    // ad-hoc 签名；失败也不影响本地运行
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    p.arguments = ["--force", "-s", "-", appURL.path]
    do { try p.run(); p.waitUntilExit() } catch {}
}

// MARK: - 通用控件

/// 让表格始终铺满滚动区宽度
final class FittingScrollView: NSScrollView {
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard let t = documentView as? NSTableView else { return }
        let cw = contentView.bounds.width
        if cw > 0, abs(t.frame.width - cw) > 0.5 {
            t.setFrameSize(NSSize(width: cw, height: t.frame.height))
            t.sizeLastColumnToFit()
        }
    }
}

/// 图标 + 文字 的表格行视图
func makeAppCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
    let v = NSTableCellView()
    v.identifier = id
    let iv = NSImageView()
    iv.imageScaling = .scaleProportionallyUpOrDown
    iv.translatesAutoresizingMaskIntoConstraints = false
    let tf = NSTextField(labelWithString: "")
    tf.lineBreakMode = .byTruncatingMiddle
    tf.translatesAutoresizingMaskIntoConstraints = false
    v.addSubview(iv)
    v.addSubview(tf)
    v.imageView = iv
    v.textField = tf
    NSLayoutConstraint.activate([
        iv.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 8),
        iv.centerYAnchor.constraint(equalTo: v.centerYAnchor),
        iv.widthAnchor.constraint(equalToConstant: 20),
        iv.heightAnchor.constraint(equalToConstant: 20),
        tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8),
        tf.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -8),
        tf.centerYAnchor.constraint(equalTo: v.centerYAnchor),
    ])
    return v
}

// MARK: - 应用选择器（搜索 + 列表 + 多选添加），管理器以 sheet 形式用，启动器以窗口形式用

final class AppPickerView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private let search = NSSearchField()
    private let table = NSTableView()
    private let scroll = FittingScrollView()
    private let addBtn = NSButton(title: "添加所选", target: nil, action: nil)
    private let cancelBtn = NSButton(title: "取消", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private var all: [AppEntry] = []
    private var filtered: [AppEntry] = []
    private var existing: Set<String> = []
    var onAdd: (([AppEntry]) -> Void)?
    var onCancel: (() -> Void)?

    /// entries：默认扫描系统全部应用；传入可替换列表（仅截图钩子用，避免暴露本机装了什么）
    init(existing: Set<String>, entries: [AppEntry]? = nil) {
        self.existing = existing
        super.init(frame: NSRect(x: 0, y: 0, width: 580, height: 600))

        all = entries ?? systemApps()
        filtered = all

        search.placeholderString = "搜索应用名称…"
        search.target = self
        search.action = #selector(searchChanged)
        addSubview(search)

        table.dataSource = self
        table.delegate = self
        table.headerView = nil
        table.rowHeight = 30
        table.style = .inset
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.autoresizingMask = [.width]
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app")))
        table.doubleAction = #selector(doubleClicked)
        table.target = self
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        addSubview(scroll)

        addBtn.bezelStyle = .rounded
        addBtn.target = self
        addBtn.action = #selector(addTapped)
        addBtn.isEnabled = false
        addSubview(addBtn)
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.target = self
        cancelBtn.action = #selector(cancelTapped)
        addSubview(cancelBtn)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        addSubview(status)
        status.stringValue = "共 \(all.count) 个 · ✓ 已在分组 · ⌘ 可多选"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        let w = bounds.width, h = bounds.height
        let bw: CGFloat = 104, cw: CGFloat = 76, bh: CGFloat = 32
        search.frame = NSRect(x: 16, y: h - 16 - 24, width: w - 32, height: 24)
        scroll.frame = NSRect(x: 16, y: 60, width: w - 32, height: h - 60 - 24 - 32)
        addBtn.frame = NSRect(x: w - 16 - bw, y: 16, width: bw, height: bh)
        cancelBtn.frame = NSRect(x: w - 16 - bw - 8 - cw, y: 16, width: cw, height: bh)
        status.frame = NSRect(x: 16, y: 26, width: max(100, w - 32 - bw - cw - 16), height: 18)
        super.layout()
    }

    private func refilter() {
        let q = search.stringValue.trimmingCharacters(in: .whitespaces)
        filtered = q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) }
        table.reloadData()
    }

    @objc private func searchChanged() { refilter() }

    @objc private func doubleClicked() {
        let r = table.clickedRow
        guard r >= 0, r < filtered.count else { return }
        onAdd?([filtered[r]])
    }

    @objc private func addTapped() {
        let picked = table.selectedRowIndexes.compactMap { $0 < filtered.count ? filtered[$0] : nil }
        guard !picked.isEmpty else { NSSound.beep(); return }
        onAdd?(picked)
    }

    @objc private func cancelTapped() { onCancel?() }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("appCell")
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeAppCell(id)
        let e = filtered[row]
        let added = existing.contains(e.path)
        cell.imageView?.image = e.icon
        cell.textField?.stringValue = (added ? "✓  " : "") + e.name
        cell.textField?.textColor = added ? .secondaryLabelColor : .labelColor
        cell.toolTip = e.path
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let n = table.selectedRowIndexes.count
        addBtn.isEnabled = n > 0
        addBtn.title = n > 1 ? "添加所选 (\(n))" : "添加"
    }
}
