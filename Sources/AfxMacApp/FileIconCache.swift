import AppKit
import AfxCore
import UniformTypeIdentifiers

/// 一覧に出す種別アイコン。
///
/// **1 行ごとに `NSWorkspace.icon(forFile:)` を呼んではいけない。**
/// 描画のたびに数十回走り、スクロールが目に見えて重くなる。
/// 拡張子（＝種別）で引けるものは種別で引き、使い回す。
///
/// アプリやバンドルだけは中身ごとに絵が違うのでパスで覚えるが、
/// 際限なく増えないよう上限を設けて古いものから捨てる。
@MainActor
final class FileIconCache {

    static let shared = FileIconCache()

    private var byKind: [String: NSImage] = [:]
    private var byPath: [String: NSImage] = [:]
    private var pathOrder: [String] = []
    private let pathLimit = 256

    /// アイコンの一辺。行の高さに収まる範囲で 16pt を上限にする
    static func side(forRowHeight rowHeight: CGFloat) -> CGFloat {
        min(16, max(10, rowHeight - 2))
    }

    func icon(for entry: FileEntry, side: CGFloat) -> NSImage {
        let image = lookup(entry)
        // NSImage の size は共有インスタンスに効くので、描く直前に合わせる
        image.size = NSSize(width: side, height: side)
        return image
    }

    /// パスから引く（メニューの行など、`FileEntry` を持っていない場所用）。
    /// 実在しなければ種別の絵になる。
    func icon(forPath path: String, side: CGFloat) -> NSImage {
        let image: NSImage
        if let cached = byPath[path] {
            image = cached
        } else {
            let found = NSWorkspace.shared.icon(forFile: path)
            remember(found, forPath: path)
            image = found
        }
        image.size = NSSize(width: side, height: side)
        return image
    }

    private func lookup(_ entry: FileEntry) -> NSImage {
        // アプリ・書類バンドルは 1 つずつ絵が違う
        if entry.isPackage {
            let key = entry.url.path
            if let cached = byPath[key] { return cached }
            let icon = NSWorkspace.shared.icon(forFile: key)
            remember(icon, forPath: key)
            return icon
        }

        let kind: String
        if entry.isParent {
            kind = "kind:parent"
        } else if entry.isSymlink {
            kind = "kind:symlink"
        } else if entry.isDirectory {
            kind = "kind:folder"
        } else {
            kind = "ext:" + entry.ext
        }
        if let cached = byKind[kind] { return cached }

        let icon: NSImage
        switch kind {
        case "kind:parent", "kind:folder":
            icon = NSWorkspace.shared.icon(for: .folder)
        case "kind:symlink":
            icon = NSWorkspace.shared.icon(for: .symbolicLink)
        default:
            let type = entry.ext.isEmpty
                ? UTType.data
                : (UTType(filenameExtension: entry.ext) ?? .data)
            icon = NSWorkspace.shared.icon(for: type)
        }
        byKind[kind] = icon
        return icon
    }

    private func remember(_ icon: NSImage, forPath path: String) {
        byPath[path] = icon
        pathOrder.append(path)
        while pathOrder.count > pathLimit {
            byPath.removeValue(forKey: pathOrder.removeFirst())
        }
    }

    /// 見た目の設定が変わったときに捨てる（アイコンの大きさが変わるため）
    func removeAll() {
        byKind.removeAll()
        byPath.removeAll()
        pathOrder.removeAll()
    }
}
