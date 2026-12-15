import AppKit
import AfxCore

/// クリップボード（とドラッグ中のペーストボード）でファイルをやり取りする。
///
/// **ファイルそのものと、パスの文字列の両方を載せる。**
/// Finder に貼れば実体が貼られ、エディタやターミナルに貼ればパスが貼られる
/// （Finder の `⌘C` と同じ振る舞い）。
/// `writeObjects` のあとに `setString` を足すと両方が残ることは実機で確かめた。
@MainActor
enum FilePasteboard {

    static func write(_ urls: [URL], to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        guard !urls.isEmpty else { return }
        pasteboard.writeObjects(urls as [NSURL])
        // 文字列も足す。`N`（パスをコピー）と同じ書式にそろえる
        pasteboard.setString(PathFormat.text(for: urls, style: .full), forType: .string)
    }

    static func read(from pasteboard: NSPasteboard = .general) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
