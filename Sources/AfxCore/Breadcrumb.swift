import CoreGraphics
import Foundation

/// パス帯に並べる 1 区切り。
public struct BreadcrumbSegment: Sendable, Equatable {
    /// 画面に出す文字
    public let label: String
    /// そこを押したときの行き先。省略記号のときは空
    public let path: String
    /// 入りきらない分を畳んだ印（`…`）
    public let isEllipsis: Bool

    public init(label: String, path: String, isEllipsis: Bool = false) {
        self.label = label
        self.path = path
        self.isEllipsis = isEllipsis
    }
}

/// パスを `/ › Users › you › Downloads` の形に割る。
public enum Breadcrumb {

    public static let separator = "›"
    public static let ellipsis = "…"

    /// 先頭は必ずルート（`/`）。
    /// 書庫の中を見ているときは `…/x.zip/sub` のような実在しないパスが来るが、
    /// 割り方は同じでよい（押せるかどうかは呼ぶ側が決める）。
    public static func segments(for path: String) -> [BreadcrumbSegment] {
        var result = [BreadcrumbSegment(label: "/", path: "/")]
        var accumulated = ""
        for component in path.split(separator: "/", omittingEmptySubsequences: true) {
            accumulated += "/" + component
            result.append(BreadcrumbSegment(
                label: String(component).precomposedStringWithCanonicalMapping,
                path: accumulated))
        }
        return result
    }

    /// 幅に収める。**削るのは前から**（いま居る場所は最後まで残す）。
    ///
    /// 末尾のフォルダ名が消えると「どこに居るのか」が分からなくなるので、
    /// 何があっても最後の 1 つは残す。
    ///
    /// - Parameter measure: 文字列の幅を測る。`draw` 側のフォントで測ってもらう
    public static func fit(
        _ segments: [BreadcrumbSegment],
        width: CGFloat,
        measure: (String) -> CGFloat
    ) -> [BreadcrumbSegment] {
        guard !segments.isEmpty else { return [] }
        guard width > 0 else { return [segments[segments.count - 1]] }

        func totalWidth(_ list: [BreadcrumbSegment]) -> CGFloat {
            guard !list.isEmpty else { return 0 }
            let text = list.map(\.label).joined(separator: " \(separator) ")
            return measure(text)
        }

        if totalWidth(segments) <= width { return segments }

        // ルートと省略記号を残したまま、間を前から削っていく
        let last = segments[segments.count - 1]
        var kept = Array(segments.dropFirst())        // ルートは別枠で持つ
        while kept.count > 1 {
            kept.removeFirst()
            let candidate = [segments[0], BreadcrumbSegment(
                label: ellipsis, path: "", isEllipsis: true)] + kept
            if totalWidth(candidate) <= width { return candidate }
        }
        // ルート + … + 末尾 でも入らないなら、末尾だけ出す
        let minimal = [segments[0],
                       BreadcrumbSegment(label: ellipsis, path: "", isEllipsis: true), last]
        return totalWidth(minimal) <= width ? minimal : [last]
    }
}
