# DockGroup

> 把任意几个应用聚合为**一个 Dock 图标**，放在 Dock **任意位置**，点一下弹出菜单，选哪个开哪个。
> 原生 Swift / AppKit，**零常驻、零权限**，只用公开 API。

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![platform](https://img.shields.io/badge/platform-macOS%2012%2B-lightgrey)
![architecture](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-lightgrey)

![DockGroup 管理器](docs/manager-main.png)

## 它解决什么问题

Dock 的应用区放不了文件夹——系统只允许把文件夹堆栈放在分隔线右侧（废纸篓旁边）。
于是一堆同类应用（AI 助手、办公、设计、开发……）只能平铺成一长排，又长又乱。

DockGroup 让你把任意几个应用聚合成一个图标，当作普通 App 拖到 Dock 任意位置：

```
Dock:  [🟦 工作效率]  [🟪 创意设计]  [🟩 开发工具]  [其他 App…]      ← 每组一个图标，位置随意
            │              │             │
            ▼              ▼             ▼
        点一下弹出菜单 → 选一个应用启动 → 分组程序自己退出
```

## 特性

- **任意位置**：分组是真正的 `.app`，可以放在 Dock 应用区任何地方
- **零常驻**：分组启动器只在点击后的那一两秒存在，选完即退出，活动监视器里查不到
- **零权限**：不需要辅助功能、屏幕录制等任何授权
- **只用公开 API**：不依赖私有接口，macOS 升级不受影响
- **纯文本名单**：每个分组就是一个 `.txt`，一行一个应用路径，随时手工编辑
- **通用二进制**：Apple 芯片与 Intel 均可运行

## 截图

| 管理器：分组与成员 | 添加应用：搜索、多选 |
|---|---|
| ![管理器](docs/manager-main.png) | ![添加应用](docs/manager-picker.png) |

## 安装

**系统要求**：macOS 12 及以上。

1. 到 [Releases](https://github.com/weigzi/DockGroup/releases) 下载 `DockGroup.dmg`（尚未发布时请[从源码构建](#从源码构建)）
2. 双击 DMG，把 `DockGroup.app` 拖进 `Applications`
3. 首次打开若被系统拦截：在「应用程序」里右键 `DockGroup` → 打开

## 快速上手

```
① 打开 DockGroup → 「＋ 新建…」→ 输入分组名（如：AI助手）
     管理器自动生成分组 App，并打开它所在的文件夹
② 把「AI助手.app」拖到 Dock 栏任意位置
③ 选中分组 → 「＋ 添加应用…」→ 搜索、⌘ 多选 → 添加
```

之后点 Dock 上的分组图标，在菜单里点想开的应用即可。

## 界面操作一览

| 位置 | 操作 | 说明 |
|---|---|---|
| 左侧 | ＋ 新建… | 输名字即可，自动生成 App 并打开所在文件夹 |
| | 重命名… | 改名并重新生成图标 |
| | 删除… | App 和名单移到废纸篓 |
| 右侧 | ＋ 添加应用… | 从全部已安装应用里搜索、多选添加（含子文件夹中的应用） |
| | 移除 / ↑ ↓ | 移出分组、调整菜单顺序 |
| | 更改图标… | 选一张图片当图标（PNG / JPG / ICNS），也可恢复默认 |
| | 生成 App… | 重新生成，可另选保存位置（App 被误删时用它） |
| | 在 Finder 中显示 | 找到生成的分组 App |
| Dock 分组图标的菜单 | 应用列表 / ＋ 添加应用… / ⚙︎ 管理分组… / ✎ 编辑名单 | 不开管理器也能快速加应用 |

## 工作原理

DockGroup 由两部分组成：

| 组件 | 角色 | 何时运行 |
|---|---|---|
| **DockGroup.app**（管理器） | 图形界面：管理分组与成员，负责**生成**分组 App | 只在整理分组时打开，关闭窗口即退出 |
| **`<组名>.app`**（分组启动器） | 点击弹出菜单、启动应用，约 800 KB | 只在点击后的 1~2 秒内存在 |

每个分组对应两样东西：

```
~/Documents/DockGroups/
    <组名>.txt          名单：一行一个应用路径，# 开头为注释
    <组名>.icon.png     自定义图标（可选；删掉它 = 恢复默认图标）
~/Applications/DockGroups/
    <组名>.app          生成的分组启动器
```

启动器完全由管理器内置的模板组装而成：复制内核 → 写入 `Info.plist`（组名、按名称哈希生成的唯一 BundleID）→ 渲染组名图标为 `.icns` → ad-hoc 签名。
所以新建一个分组不需要编译任何东西。

## 从源码构建

依赖：Xcode Command Line Tools（`xcode-select --install`）。

> 注意：本仓库使用 SHA-256 对象格式，需要 git 2.29 及以上（macOS 自带的 Apple Git 可用）。

```bash
git clone https://github.com/weigzi/DockGroup.git
cd DockGroup
./build.sh
```

产物在 `dist/`：

- `DockGroup.app` —— 管理器
- `DockGroup.dmg` —— 安装镜像

`build.sh` 会分别编译 arm64 与 x86_64 两个架构，再用 `lipo` 合并为通用二进制。

### 目录结构

```
.
├── Shared.swift          公共部分：配置读写、系统应用扫描、图标生成、组装分组 App、应用选择器
├── Launcher/main.swift   分组启动器（每个分组 App 的内核）
├── Manager/main.swift    管理器界面
├── build.sh              一键构建 + 打包 DMG
├── 使用说明.txt           随 DMG 分发的说明
└── docs/                 README 截图
```

### 开发用钩子

构建出的二进制支持几个不弹界面的自检参数，便于改动后验证：

```bash
APP=dist/DockGroup.app/Contents
$APP/Resources/DockGroupLauncher --selftest                   # 打印配置目录、扫描到的应用数量
$APP/MacOS/DockGroup --test-create 测试组 /tmp/测试组.app        # 用界面同一套函数生成一个分组 App
$APP/MacOS/DockGroup --snapshot /tmp/shots                    # 用样例数据渲染界面并截图
```

## 常见问题

**点击分组图标后，图标下面出现「运行中」小圆点？**
正常现象。分组程序在菜单弹出期间存在，选完就退出，小圆点随之消失。

**重命名或删除分组后，Dock 上出现了问号图标？**
旧图标指向的 App 已经不在了。把它从 Dock 拖走即可，再拖入新的。

**菜单里某个应用显示「未找到」？**
应用被移动或卸载了。在管理器里把它移除后重新添加。

**分组 App 默认生成在哪里？**
`~/Applications/DockGroups/`，不需要管理员密码。想放到别处，用「生成 App…」选择位置。

---

## English

DockGroup lets you bundle any set of apps into a single Dock icon, placed anywhere in the Dock. Click the icon to get a menu; pick an app to launch it. The per-group launcher is a tiny native app that exists only while its menu is open: zero background footprint, no permissions, public APIs only.

A manager app (`DockGroup.app`) provides the UI to create, rename and delete groups, add / remove / reorder apps, customize icons and (re)generate the launcher `.app` for each group. Each group is backed by a plain-text list at `~/Documents/DockGroups/<name>.txt`.

Requires macOS 12+. Build with `./build.sh` (needs Xcode Command Line Tools); output is a universal `dist/DockGroup.dmg`.

## License

[MIT](LICENSE)
