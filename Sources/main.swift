// FolderSizeIcon — 監視しているフォルダの中にある各フォルダのアイコンを、
// 「真ん中にサイズを書いたフォルダアイコン」に書き換えるメニューバー常駐アプリ。
//
// コマンドラインからも使える（動作確認用）:
//   FolderSizeIcon --render 出力.png [バイト数]   … アイコン画像だけを書き出す
//   FolderSizeIcon --apply  フォルダ              … 中のフォルダに 1 回だけ適用して終了
//   FolderSizeIcon --restore フォルダ             … 中のフォルダのアイコンを元に戻して終了
//   FolderSizeIcon --restore-all                  … 監視中の全フォルダを元に戻して終了（アンインストール用）
//   FolderSizeIcon --login on|off                 … ログイン時に起動をオン／オフ

import AppKit
import CoreServices
import ServiceManagement

// MARK: - ログ（~/Library/Logs/FolderSizeIcon.log）

func log(_ s: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/FolderSizeIcon.log")
    let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm:ss"
    let line = "\(f.string(from: Date())) \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

// MARK: - サイズの計算

/// カスタムアイコンを付けると、フォルダ直下にこの名前の隠しファイルができる
let iconFileName = "Icon\r"

func folderSize(_ url: URL) -> Int64 {
    let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileSizeKey, .fileSizeKey]
    guard let e = FileManager.default.enumerator(
        at: url, includingPropertiesForKeys: keys, options: [],
        errorHandler: { _, _ in true }) else { return 0 }
    var total: Int64 = 0
    for case let f as URL in e {
        // 自分で作ったアイコンファイルは数えない（数えるとサイズが変わって書き換えが止まらなくなる）
        if f.lastPathComponent == iconFileName { continue }
        guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
        total += Int64(v.totalFileSize ?? v.fileSize ?? 0)
    }
    return total
}

/// 例: 1_234_567_890 → ("1.23", "GB")  ※Finder と同じ 1000 区切り
func sizeParts(_ bytes: Int64) -> (number: String, unit: String) {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    f.includesUnit = false
    let n = f.string(fromByteCount: bytes)
    f.includesUnit = true
    f.includesCount = false
    let u = f.string(fromByteCount: bytes)
    return (n, u)
}

// MARK: - アイコンの描画

enum IconRenderer {
    static func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let f = NSFont.systemFont(ofSize: size, weight: weight)
        if let d = f.fontDescriptor.withDesign(.rounded), let r = NSFont(descriptor: d, size: size) {
            return r
        }
        return f
    }

    static func render(number: String, unit: String) -> NSImage {
        let pt: CGFloat = 512
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: pt, height: pt)

        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        let base = NSWorkspace.shared.icon(for: .folder)
        base.size = NSSize(width: pt, height: pt)
        base.draw(in: NSRect(x: 0, y: 0, width: pt, height: pt),
                  from: .zero, operation: .sourceOver, fraction: 1)

        // 文字色はフォルダ本体の色を濃くしたもの（フォルダの色を変えていても自然になじむ）
        var color = NSColor(srgbRed: 0.10, green: 0.33, blue: 0.60, alpha: 0.92)
        if let c = rep.colorAt(x: 512, y: 620)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 {
            color = NSColor(hue: c.hueComponent,
                            saturation: min(1, c.saturationComponent * 0.9 + 0.15),
                            brightness: c.saturationComponent < 0.15 ? 0.30 : 0.42,
                            alpha: 0.92)
        }
        let maxWidth: CGFloat = 340

        var numFont = roundedFont(170, .bold)
        var numSize = (number as NSString).size(withAttributes: [.font: numFont])
        if numSize.width > maxWidth {
            numFont = roundedFont(170 * maxWidth / numSize.width, .bold)
            numSize = (number as NSString).size(withAttributes: [.font: numFont])
        }
        let unitFont = roundedFont(72, .semibold)
        let unitSize = (unit as NSString).size(withAttributes: [.font: unitFont])

        // 見た目の高さ（大文字の高さ）で上下中央をそろえる
        let gap: CGFloat = 26
        let blockH = numFont.capHeight + gap + unitFont.capHeight
        let centerY: CGFloat = 222
        let unitBaseline = centerY - blockH / 2
        let numBaseline = unitBaseline + unitFont.capHeight + gap

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.white.withAlphaComponent(0.55)
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.shadowBlurRadius = 2

        let numAttrs: [NSAttributedString.Key: Any] = [.font: numFont, .foregroundColor: color, .shadow: shadow]
        let unitAttrs: [NSAttributedString.Key: Any] = [.font: unitFont, .foregroundColor: color, .shadow: shadow]
        (number as NSString).draw(
            at: NSPoint(x: (pt - numSize.width) / 2, y: numBaseline + numFont.descender),
            withAttributes: numAttrs)
        (unit as NSString).draw(
            at: NSPoint(x: (pt - unitSize.width) / 2, y: unitBaseline + unitFont.descender),
            withAttributes: unitAttrs)

        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: NSSize(width: pt, height: pt))
        img.addRepresentation(rep)
        return img
    }
}

// MARK: - 監視対象フォルダの子フォルダ

func childFolders(of dir: String) -> [String] {
    let url = URL(fileURLWithPath: dir)
    let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
    guard let items = try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
    return items.compactMap { u in
        guard let v = try? u.resourceValues(forKeys: Set(keys)),
              v.isDirectory == true, v.isPackage != true, v.isSymbolicLink != true else { return nil }
        return u.path
    }
}

func normalize(_ path: String) -> String {
    // FSEvents が返す実パス（/tmp → /private/tmp など）に合わせる。
    // URL.resolvingSymlinksInPath は逆に /private を取り除いてしまうので realpath を使う
    guard let p = realpath(path, nil) else { return path }
    defer { free(p) }
    return String(cString: p)
}

// MARK: - 保存する設定

final class Settings {
    private let d = UserDefaults.standard
    var watched: [String] {
        get { d.stringArray(forKey: "watchedFolders") ?? [] }
        set { d.set(newValue, forKey: "watchedFolders") }
    }

    /// 中身が変わってから測り直すまでの秒数（-1 = 変更では測り直さない）
    var changeDelay: TimeInterval {
        get { d.object(forKey: "changeDelay") as? Double ?? 2 }
        set { d.set(newValue, forKey: "changeDelay") }
    }

    /// 全部を見直す間隔の秒数（0 = 見直さない）
    var periodicInterval: TimeInterval {
        get { d.object(forKey: "periodicInterval") as? Double ?? 30 * 60 }
        set { d.set(newValue, forKey: "periodicInterval") }
    }
}

// MARK: - アイコンの付け外し（メインスレッドで呼ぶ）
//
// このアプリが付けたアイコンかどうかは、フォルダ自体の拡張属性に書いた「表示中のサイズ」で見分ける。
// 拡張属性はフォルダの名前を変えても移動しても付いてくる。

enum Applier {
    static let marker = "io.github.goldxegg.FolderSizeIcon.label"

    static func hasIconFile(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent(iconFileName))
    }

    static func readXattr(_ path: String, _ name: String) -> String? {
        let n = getxattr(path, name, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: n)
        guard getxattr(path, name, &buf, n, 0, 0) == n else { return nil }
        return String(decoding: buf, as: UTF8.self)
    }

    /// このアプリが付けた表示（付けていなければ nil）
    static func label(_ path: String) -> String? {
        readXattr(path, marker)
    }

    static func setLabel(_ path: String, _ label: String?) {
        if let label {
            let data = Array(label.utf8)
            setxattr(path, marker, data, data.count, 0, 0)
        } else {
            removexattr(path, marker, 0)
        }
    }

    /// もともと自分で別のアイコンを付けていたフォルダは触らない
    static func isForeignCustomIcon(_ path: String) -> Bool {
        label(path) == nil && hasIconFile(path)
    }

    static func apply(_ path: String, bytes: Int64, force: Bool = false) {
        guard !isForeignCustomIcon(path) else { return }
        let p = sizeParts(bytes)
        let text = "\(p.number) \(p.unit)"
        if !force && label(path) == text && hasIconFile(path) { return }
        let img = IconRenderer.render(number: p.number, unit: p.unit)
        let ok = NSWorkspace.shared.setIcon(img, forFile: path, options: [])
        log("\(ok ? "更新" : "失敗") \(text)  \(path)")
        if ok { setLabel(path, text) }
    }

    static func restore(_ path: String) {
        guard label(path) != nil else { return }
        NSWorkspace.shared.setIcon(nil, forFile: path, options: [])
        setLabel(path, nil)
        log("元に戻す \(path)")
    }

    static func restoreAll(in dirs: [String]) {
        for dir in dirs { for sub in childFolders(of: dir) { restore(sub) } }
    }
}

// MARK: - FSEvents によるフォルダ監視

final class Watcher {
    private var stream: FSEventStreamRef?
    private let handler: ([(String, FSEventStreamEventFlags)]) -> Void

    init(handler: @escaping ([(String, FSEventStreamEventFlags)]) -> Void) { self.handler = handler }

    func start(paths: [String]) {
        stop()
        guard !paths.isEmpty else { return }
        var ctx = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            let me = Unmanaged<Watcher>.fromOpaque(info!).takeUnretainedValue()
            let arr = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as! [String]
            var events: [(String, FSEventStreamEventFlags)] = []
            for i in 0..<count { events.append((arr[i], flags[i])) }
            me.handler(events)
        }
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        stream = FSEventStreamCreate(
            nil, cb, &ctx, paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags)
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
    }
}

// MARK: - アプリ本体

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let settings = Settings()
    /// 「今すぐ更新」のとき、表示が同じでも描き直す
    var forceNext = false
    lazy var watcher = Watcher { [weak self] in self?.handle(events: $0) }

    var statusItem: NSStatusItem!
    let work = DispatchQueue(label: "FolderSizeIcon.work", qos: .utility)
    var pending = Set<String>()
    var debounce: Timer?
    var running = 0
    var lastUpdate: Date?
    var periodic: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let img = NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: "フォルダサイズ")
        img?.isTemplate = true
        statusItem.button?.image = img
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        // 保存されているパスを正規化しておく（/tmp → /private/tmp など）
        settings.watched = settings.watched.map(normalize)

        restartWatching()
        // open … --args --refresh で起動すると、表示が同じでも全部描き直す
        if CommandLine.arguments.contains("--refresh") { forceNext = true }
        fullRescan()
        restartPeriodic()

        if settings.watched.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.addFolder() }
        }
    }

    // MARK: 更新の流れ

    func restartWatching() {
        watcher.start(paths: settings.watched)
    }

    /// 取りこぼし対策の定期的な見直し
    func restartPeriodic() {
        periodic?.invalidate()
        periodic = nil
        let interval = settings.periodicInterval
        guard interval > 0 else { return }
        periodic = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.fullRescan()
        }
        periodic?.tolerance = interval * 0.1   // まとめて起こしてもらい、電池にやさしく
    }

    /// 監視中の全フォルダを測り直す
    func fullRescan() {
        let known = Set(settings.watched.flatMap(childFolders(of:)))
        enqueue(known, delay: 0)
    }

    /// 変更のあったパスから、どの「子フォルダ」を測り直すかを決める
    func handle(events: [(String, FSEventStreamEventFlags)]) {
        let delay = settings.changeDelay
        guard delay >= 0 else { return }   // 「変更では測り直さない」設定
        var dirty = Set<String>()
        var relist = false
        let structural = FSEventStreamEventFlags(
            kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved |
            kFSEventStreamEventFlagItemRenamed)
        for (path, flags) in events {
            for w in settings.watched where path.hasPrefix(w + "/") {
                let rel = path.dropFirst(w.count + 1).split(separator: "/", omittingEmptySubsequences: true)
                guard let first = rel.first else { continue }
                let sub = w + "/" + first
                if rel.count == 1 {
                    // 直下の項目: 増えた・消えた・名前が変わったときだけ並べ直す
                    // （それ以外はアイコンを付けたことによる属性変更なので無視）
                    if flags & structural != 0 { relist = true }
                } else if rel.count == 2, rel[1] == iconFileName || rel[1] == ".DS_Store" {
                    continue
                } else {
                    dirty.insert(sub)
                }
            }
        }
        if relist {
            let known = Set(settings.watched.flatMap(childFolders(of:)))
            dirty.formUnion(known.filter { Applier.label($0) == nil })
        }
        enqueue(dirty.filter { FileManager.default.fileExists(atPath: $0) }, delay: delay)
    }

    func enqueue(_ paths: Set<String>, delay: TimeInterval) {
        guard !paths.isEmpty else { return }
        pending.formUnion(paths)
        // すでに同じか早い予定があればそれに相乗りする。
        // （変更が続いても先送りし続けず、待ち時間ごとに 1 回は測る）
        if let t = debounce, t.isValid, t.fireDate <= Date().addingTimeInterval(delay) { return }
        debounce?.invalidate()
        debounce = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.flush()
        }
    }

    func flush() {
        let batch = pending
        pending.removeAll()
        let force = forceNext
        forceNext = false
        for path in batch.sorted() {
            if Applier.isForeignCustomIcon(path) { log("スキップ(元から別アイコン) \(path)"); continue }
            running += 1
            updateButton()
            work.async {
                let bytes = folderSize(URL(fileURLWithPath: path))
                DispatchQueue.main.async {
                    // 測っている間に監視をやめたフォルダには付けない
                    if self.settings.watched.contains(where: { path.hasPrefix($0 + "/") }),
                       FileManager.default.fileExists(atPath: path) {
                        Applier.apply(path, bytes: bytes, force: force)
                    }
                    self.running -= 1
                    if self.running == 0 { self.lastUpdate = Date() }
                    self.updateButton()
                }
            }
        }
    }

    func updateButton() {
        statusItem.button?.appearsDisabled = false
        statusItem.button?.toolTip = running > 0 ? "サイズを計算中…（残り \(running)）" : "フォルダサイズ表示"
    }

    // MARK: メニュー

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        if running > 0 {
            status = "計算中…（残り \(running)）"
        } else if let t = lastUpdate {
            let f = DateFormatter(); f.dateFormat = "H:mm"
            status = "最終更新 \(f.string(from: t))"
        } else {
            status = "待機中"
        }
        menu.addItem(disabled(status))
        menu.addItem(.separator())

        menu.addItem(disabled("サイズを表示するフォルダ"))
        if settings.watched.isEmpty {
            menu.addItem(disabled("  （まだありません）"))
        }
        for w in settings.watched {
            let item = NSMenuItem(title: (w as NSString).abbreviatingWithTildeInPath, action: nil, keyEquivalent: "")
            item.image = NSWorkspace.shared.icon(forFile: w)
            item.image?.size = NSSize(width: 16, height: 16)
            let sub = NSMenu()
            sub.addItem(action("Finder で開く", #selector(reveal(_:)), w))
            sub.addItem(action("表示をやめてアイコンを元に戻す", #selector(removeFolder(_:)), w))
            item.submenu = sub
            menu.addItem(item)
        }
        menu.addItem(action("フォルダを追加…", #selector(addFolder), nil))
        menu.addItem(.separator())
        menu.addItem(action("今すぐ更新", #selector(refreshNow), nil))
        menu.addItem(intervalMenu("変更を反映するまで", key: "changeDelay", current: settings.changeDelay, choices: [
            ("すぐ（2秒）", 2), ("30秒", 30), ("1分", 60), ("5分", 300), ("15分", 900),
            ("反映しない（定期的な見直しだけ）", -1)]))
        menu.addItem(intervalMenu("定期的な見直し", key: "periodicInterval", current: settings.periodicInterval, choices: [
            ("15分ごと", 900), ("30分ごと", 1800), ("1時間ごと", 3600), ("6時間ごと", 21600),
            ("しない", 0)]))
        menu.addItem(action("すべてのアイコンを元に戻す", #selector(restoreEverything), nil))
        menu.addItem(.separator())
        let login = action("ログイン時に起動", #selector(toggleLogin), nil)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(action("終了", #selector(quit), nil))
    }

    /// 選択肢つきのサブメニュー（今の値にチェック）
    func intervalMenu(_ title: String, key: String, current: TimeInterval,
                      choices: [(String, TimeInterval)]) -> NSMenuItem {
        let currentName = choices.first { $0.1 == current }?.0 ?? ""
        let item = NSMenuItem(title: "\(title): \(currentName)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (name, value) in choices {
            let i = action(name, #selector(setInterval(_:)), [key: value])
            i.state = value == current ? .on : .off
            sub.addItem(i)
        }
        item.submenu = sub
        return item
    }

    @objc func setInterval(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? [String: TimeInterval], let (key, value) = d.first else { return }
        if key == "changeDelay" {
            settings.changeDelay = value
        } else {
            settings.periodicInterval = value
            restartPeriodic()
        }
        log("設定 \(key) = \(value)")
    }

    func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    func action(_ title: String, _ sel: Selector, _ obj: Any?) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        i.representedObject = obj
        return i
    }

    @objc func addFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "選択"
        panel.message = "選んだフォルダの「中にあるフォルダ」のアイコンに、サイズを表示します。"
        guard panel.runModal() == .OK else { return }
        var w = settings.watched
        for url in panel.urls {
            let p = normalize(url.path)
            if !w.contains(p) { w.append(p) }
        }
        settings.watched = w
        restartWatching()
        fullRescan()
    }

    @objc func removeFolder(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String else { return }
        settings.watched = settings.watched.filter { $0 != w }
        pending = pending.filter { !$0.hasPrefix(w + "/") }
        restartWatching()
        Applier.restoreAll(in: [w])
    }

    @objc func reveal(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: w))
    }

    @objc func refreshNow() {
        // 表示が同じでも必ず描き直す
        forceNext = true
        fullRescan()
    }

    @objc func restoreEverything() {
        let alert = NSAlert()
        alert.messageText = "すべてのアイコンを元に戻しますか？"
        alert.informativeText = "このアプリが付けたサイズ表示のアイコンを外し、監視もやめます。"
        alert.addButton(withTitle: "元に戻す")
        alert.addButton(withTitle: "キャンセル")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let dirs = settings.watched
        settings.watched = []
        pending.removeAll()
        restartWatching()
        Applier.restoreAll(in: dirs)
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    @objc func quit() { NSApp.terminate(nil) }
}

// MARK: - 起動

let args = CommandLine.arguments
if args.count >= 3, args[1] == "--render" {
    let bytes = args.count >= 4 ? Int64(args[3]) ?? 1_234_567_890 : 1_234_567_890
    let p = sizeParts(bytes)
    let img = IconRenderer.render(number: p.number, unit: p.unit)
    let rep = img.representations.first as! NSBitmapImageRep
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
    print("\(p.number) \(p.unit) → \(args[2])")
    exit(0)
}
if args.count >= 3, args[1] == "--login" {
    // メニューの「ログイン時に起動」と同じ（on / off）
    do {
        if args[2] == "on" { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        print("ログイン時に起動: \(SMAppService.mainApp.status == .enabled ? "オン" : "オフ")")
        exit(0)
    } catch {
        print("失敗: \(error.localizedDescription)")
        exit(1)
    }
}
if args.count >= 2, args[1] == "--restore-all" {
    // アンインストール用: 監視していた全フォルダのアイコンを元に戻す（アプリは先に終了させておく）
    let dirs = Settings().watched
    Applier.restoreAll(in: dirs)
    print("元に戻しました: \(dirs.joined(separator: ", "))")
    exit(0)
}
if args.count >= 3, args[1] == "--apply" || args[1] == "--restore" {
    let dir = normalize(args[2])
    for sub in childFolders(of: dir) {
        if args[1] == "--apply" {
            let bytes = folderSize(URL(fileURLWithPath: sub))
            Applier.apply(sub, bytes: bytes)
            print("\(sizeParts(bytes)) \(sub)")
        } else {
            Applier.restore(sub)
            print("restored \(sub)")
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
