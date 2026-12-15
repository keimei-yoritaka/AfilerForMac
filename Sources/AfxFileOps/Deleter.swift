import Foundation

public enum Deleter {

    /// ゴミ箱へ入れる。`FileManager.trashItem` は Finder と同じ扱いで、
    /// 「元に戻す」情報も残る。
    public static func moveToTrash(_ urls: [URL]) -> OperationSummary {
        var summary = OperationSummary()
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                summary.succeeded += 1
            } catch {
                summary.failures.append(OperationFailure(url: url, message: error.localizedDescription))
            }
        }
        return summary
    }

    /// ゴミ箱を経由せず消す。呼ぶ側で必ず確認を取ること。
    public static func removePermanently(_ urls: [URL]) -> OperationSummary {
        var summary = OperationSummary()
        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
                summary.succeeded += 1
            } catch {
                summary.failures.append(OperationFailure(url: url, message: error.localizedDescription))
            }
        }
        return summary
    }
}
