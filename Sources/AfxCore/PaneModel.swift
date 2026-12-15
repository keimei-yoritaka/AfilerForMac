import Foundation

/// 片側の窓の状態。UI に依存しないので単体でテストできる。
/// MainActor 前提で使うが、テストしやすいよう分離指定は付けない。
public final class PaneModel {
    public private(set) var url: URL
    public private(set) var entries: [FileEntry] = []
    public private(set) var loadError: Error?

    /// 書庫の中を見ているときだけ立つ。中身の一覧は外（AfxArchive を使う側）から差し込む。
    public private(set) var archive: ArchiveContext?
    public var isInArchive: Bool { archive != nil }

    /// カーソル位置。entries が空でない限り常に有効範囲に収まる。
    public private(set) var cursor: Int = 0

    /// マーク集合。名前で持つことで再読み込みしても維持される（Phase 2 で本格使用）。
    public private(set) var marks: Set<String> = []

    public var sortOrder: SortOrder {
        didSet {
            if sortOrder != oldValue && !isApplyingState {
                applySort(keepingCursorOn: cursorEntry?.name)
            }
        }
    }

    /// 自窓の分割表示列数（1〜3）
    public var columns: Int = 1

    public var showHidden: Bool = false {
        didSet { if showHidden != oldValue && !isApplyingState { reload() } }
    }

    /// 表示するファイルの絞り込み。ディレクトリは常に出す（移動できなくなるため）。
    public var mask: FileMask = .all {
        didSet { if mask != oldValue && !isApplyingState { reload() } }
    }
    /// 一覧の文字サイズ。左右の窓で独立して持つ（あふw と同じ）。
    public var fontSize: CGFloat = 12
    /// サイズ欄の出し方（`s-Z` で切り替える）
    public var sizeStyle: SizeStyle = .human
    /// 一覧の背景の塗り方（一色 / 1 行おき）
    public var rowStyle: RowStyle = .plain
    /// 名前の前に種別アイコンを出すか
    public var showIcons: Bool = true

    /// 状態を一括で差し替えている最中は、途中の `didSet` で読み直さない
    private var isApplyingState = false
    /// `'` で積んだ状態
    private var stateStack: [PaneState] = []

    private var backStack: [URL] = []
    private var forwardStack: [URL] = []

    /// 訪れたディレクトリ。新しい順、重複なし。`H` の一覧とコピー先の候補に使う。
    public private(set) var visited: [URL] = []
    private let visitedLimit = 60

    /// パスの末尾に `/` を付けない形にそろえる。
    ///
    /// `URL(fileURLWithPath:)` はディレクトリだと末尾に `/` を足すため、
    /// 作り方によって `/tmp/x` と `/tmp/x/` が混ざる。
    /// 置換マクロ `$P` は「末尾に / は付かない」約束なので、ここで必ず落としておく。
    static func normalized(_ url: URL) -> URL {
        URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: false)
    }

    public init(url: URL, sortOrder: SortOrder = SortOrder()) {
        self.url = PaneModel.normalized(url)
        self.sortOrder = sortOrder
        visited = [self.url]
        reload()
    }

    // MARK: - 一覧

    public var cursorEntry: FileEntry? {
        entries.indices.contains(cursor) ? entries[cursor] : nil
    }

    public var isAtRoot: Bool { url.pathComponents.count <= 1 }

    /// 窓の上端に出すパス。書庫の中なら `/path/x.zip/sub` と見せる。
    public var displayPath: String { archive?.displayPath ?? url.path }

    public func reload() {
        // 書庫の中身は外から差し込まれるので、ここでは触らない
        guard archive == nil else { return }
        let keepName = cursorEntry?.name
        do {
            var listed = try DirectoryLister.list(at: url, showHidden: showHidden)
            if !mask.matchesEverything {
                listed = listed.filter { $0.behavesAsDirectory || mask.matches($0.name) }
            }
            if !isAtRoot { listed.insert(FileEntry.parent(of: url), at: 0) }
            entries = listed
            loadError = nil
        } catch {
            // 権限が無いディレクトリでも空一覧＋".." を出して脱出できるようにする
            entries = isAtRoot ? [] : [FileEntry.parent(of: url)]
            loadError = error
        }
        marks.formIntersection(Set(entries.map(\.name)))
        applySort(keepingCursorOn: keepName)
    }

    private func applySort(keepingCursorOn name: String?) {
        entries = EntrySorter.sort(entries, by: sortOrder)
        if let name, let idx = entries.firstIndex(where: { $0.name == name }) {
            cursor = idx
        } else {
            clampCursor()
        }
    }

    // MARK: - カーソル

    /// 端で止まる移動。ページ送りなど、行き過ぎても先頭・末尾で留めたいものに使う。
    public func moveCursor(by delta: Int) {
        setCursor(cursor + delta)
    }

    /// 端で反対側へ回り込む移動。↑↓ の 1 行移動に使う。
    /// 末尾で ↓ を押すと先頭へ、先頭で ↑ を押すと末尾へ飛ぶ。
    public func moveCursorWrapping(by delta: Int) {
        cursor = CursorMath.wrapped(cursor, by: delta, count: entries.count)
    }

    public func setCursor(_ index: Int) {
        cursor = index
        clampCursor()
    }

    public func moveCursorToTop() { setCursor(0) }
    public func moveCursorToBottom() { setCursor(entries.count - 1) }

    private func clampCursor() {
        if entries.isEmpty { cursor = 0; return }
        cursor = min(max(cursor, 0), entries.count - 1)
    }

    // MARK: - 移動

    /// 履歴を積んで移動する。移動できたら true。
    @discardableResult
    public func navigate(to destination: URL, recordHistory: Bool = true) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDir),
              isDir.boolValue else { return false }

        if archive != nil { archive = nil }
        if recordHistory {
            backStack.append(url)
            forwardStack.removeAll()
        }
        let previous = url
        url = PaneModel.normalized(destination)
        recordVisit(url)
        marks.removeAll()
        cursor = 0
        reload()

        // 親へ戻ったときは、いま出てきたディレクトリにカーソルを合わせる
        if PaneModel.normalized(previous.deletingLastPathComponent()) == url,
           let idx = entries.firstIndex(where: { $0.name == previous.lastPathComponent }) {
            cursor = idx
        }
        return true
    }

    /// 実ディレクトリを一段上がる。
    ///
    /// **書庫の中にいるときは何もしない。** 書庫の中の階層移動は、中身を用意できる
    /// 呼び出し側（AfxArchive を使う層）の仕事で、ここで実パスを辿ると
    /// 書庫を飛び出して見当違いのディレクトリへ行ってしまう。
    @discardableResult
    public func goToParent() -> Bool {
        guard archive == nil else { return false }
        guard !isAtRoot else { return false }
        return navigate(to: url.deletingLastPathComponent())
    }

    @discardableResult
    public func goBack() -> Bool {
        guard let dest = backStack.popLast() else { return false }
        forwardStack.append(url)
        return navigate(to: dest, recordHistory: false)
    }

    @discardableResult
    public func goForward() -> Bool {
        guard let dest = forwardStack.popLast() else { return false }
        backStack.append(url)
        return navigate(to: dest, recordHistory: false)
    }

    private func recordVisit(_ url: URL) {
        let normalized = PaneModel.normalized(url)
        visited.removeAll { $0 == normalized }
        visited.insert(normalized, at: 0)
        if visited.count > visitedLimit { visited.removeLast(visited.count - visitedLimit) }
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    // MARK: - 状態の写し取りと復元

    /// いまの見え方を写し取る。
    /// 書庫の中にいるときは、**書庫が置かれている実ディレクトリ**を記録する
    /// （書庫の中の位置まで覚えても、次に開いたとき書庫が無いかもしれない）。
    public func captureState() -> PaneState {
        PaneState(
            path: url.path,
            cursorName: isInArchive ? nil : cursorEntry?.name,
            sortKey: sortOrder.key.rawValue,
            sortAscending: sortOrder.ascending,
            directoriesFirst: sortOrder.directoriesFirst,
            columns: columns,
            fontSize: Double(fontSize),
            showHidden: showHidden,
            maskPatterns: mask.matchesEverything ? [] : mask.patterns)
    }

    /// 写し取った状態に戻す。
    /// - Returns: 記録されたディレクトリが今も開けたら true
    @discardableResult
    public func apply(_ state: PaneState) -> Bool {
        archive = nil

        // 並び方などは、ディレクトリを読む前に決めておく（読み直しが 1 回で済む）
        columns = max(1, min(3, state.columns))
        fontSize = CGFloat(min(28, max(8, state.fontSize)))

        var order = sortOrder
        order.key = SortKey(rawValue: state.sortKey) ?? order.key
        order.ascending = state.sortAscending
        order.directoriesFirst = state.directoriesFirst

        let newMask = state.maskPatterns.isEmpty ? FileMask.all : FileMask(patterns: state.maskPatterns)
        let target = URL(fileURLWithPath: state.path)

        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory)
        let reachable = exists && isDirectory.boolValue

        // didSet の連鎖で何度も読み直さないよう、値を入れてから最後に 1 回だけ読む
        setQuietly(sortOrder: order, showHidden: state.showHidden, mask: newMask)
        if reachable {
            url = PaneModel.normalized(target)
            recordVisit(url)
        }
        marks.removeAll()
        cursor = 0
        reload()

        if let name = state.cursorName,
           let index = entries.firstIndex(where: { $0.name == name }) {
            cursor = index
        }
        return reachable
    }

    /// `didSet` を経由せずにまとめて差し替える
    private func setQuietly(sortOrder newOrder: SortOrder, showHidden hidden: Bool, mask newMask: FileMask) {
        isApplyingState = true
        sortOrder = newOrder
        showHidden = hidden
        mask = newMask
        isApplyingState = false
    }

    // MARK: - プッシュとポップ（`'` / `s-'`）

    /// いまの状態を積む
    public func pushState() {
        stateStack.append(captureState())
        if stateStack.count > 20 { stateStack.removeFirst() }
    }

    /// 積んだ状態に戻す
    @discardableResult
    public func popState() -> Bool {
        guard let state = stateStack.popLast() else { return false }
        apply(state)
        return true
    }

    public var hasPushedState: Bool { !stateStack.isEmpty }

    // MARK: - 書庫の中

    /// 書庫に入る、または書庫の中で移動する。一覧は呼ぶ側が用意する。
    public func showArchive(_ context: ArchiveContext, entries listed: [FileEntry], cursorOn name: String? = nil) {
        archive = context
        marks.removeAll()
        var all = listed
        // 書庫のルートでも ".." は出す（押せば書庫を抜けられる）
        all.insert(FileEntry.parent(of: context.archiveURL), at: 0)
        entries = EntrySorter.sort(all, by: sortOrder)
        loadError = nil
        cursor = 0
        if let name, let index = entries.firstIndex(where: { $0.name == name }) { cursor = index }
    }

    /// 書庫を抜けて、元のディレクトリに戻る。
    public func leaveArchive() {
        guard let context = archive else { return }
        archive = nil
        marks.removeAll()
        reload()
        if let index = entries.firstIndex(where: { $0.name == context.archiveURL.lastPathComponent }) {
            cursor = index
        }
    }

    // MARK: - マーク（描画は Phase 1、操作コマンドは Phase 2）

    public func isMarked(_ entry: FileEntry) -> Bool { marks.contains(entry.name) }

    public func toggleMark(at index: Int) {
        guard entries.indices.contains(index) else { return }
        let entry = entries[index]
        guard !entry.isParent else { return }
        if marks.contains(entry.name) { marks.remove(entry.name) } else { marks.insert(entry.name) }
    }

    public func clearMarks() { marks.removeAll() }

    /// マークを反転する。あふw の `A` / `s-A` は「全選択」ではなく反転命令なので、
    /// 何もマークしていない状態で押すと全選択に見える、という作りをそのまま写す。
    /// - Parameter includingDirectories: false ならファイルだけを対象にする（`A`）
    public func invertMarks(includingDirectories: Bool) {
        for entry in entries where !entry.isParent {
            if !includingDirectories && entry.behavesAsDirectory { continue }
            if marks.contains(entry.name) { marks.remove(entry.name) } else { marks.insert(entry.name) }
        }
    }

    /// ワイルドカードに一致するファイルをマークする（`s-8`）。
    /// - Returns: 新しくマークした件数
    @discardableResult
    public func markMatching(_ pattern: FileMask, includingDirectories: Bool = false) -> Int {
        var added = 0
        for entry in entries where !entry.isParent {
            if !includingDirectories && entry.behavesAsDirectory { continue }
            guard pattern.matches(entry.name) else { continue }
            if marks.insert(entry.name).inserted { added += 1 }
        }
        return added
    }

    /// 名前で検索してカーソルを合わせる（インクリメンタルサーチ・頭文字ジャンプ）
    /// - Parameter from: この位置の**次**から探す。折り返して一周する。
    /// - Returns: 見つかった位置
    public func findIndex(matching predicate: (FileEntry) -> Bool, from start: Int) -> Int? {
        guard !entries.isEmpty else { return nil }
        let count = entries.count
        for offset in 0..<count {
            let index = (start + offset) % count
            if predicate(entries[index]) { return index }
        }
        return nil
    }

    /// カーソル位置のマークを反転してカーソルを動かす（`Space` / `s-Space`）
    public func toggleMarkAtCursorAndMove(by delta: Int) {
        toggleMark(at: cursor)
        moveCursorWrapping(by: delta)
    }

    /// 操作対象。マークが無ければカーソル位置の 1 件（あふw の $MF と同じ規則）。
    public var targets: [FileEntry] {
        let marked = entries.filter { !$0.isParent && marks.contains($0.name) }
        if !marked.isEmpty { return marked }
        if let e = cursorEntry, !e.isParent { return [e] }
        return []
    }

    // MARK: - 表示用サマリ

    public var summary: String {
        if let archive {
            let files = entries.filter { !$0.isParent && !$0.behavesAsDirectory }
            let total = files.reduce(Int64(0)) { $0 + $1.size }
            var text = "[書庫] \(files.count) file  \(ByteFormat.format(total, style: sizeStyle))"
            if !archive.isAtRoot { text += "  \(archive.internalPath)" }
            if !marks.isEmpty { text += "  mark:\(marks.count)" }
            return text
        }
        let dirs = entries.filter { !$0.isParent && $0.behavesAsDirectory }.count
        let files = entries.filter { !$0.isParent && !$0.behavesAsDirectory }
        let total = files.reduce(Int64(0)) { $0 + $1.size }
        var text = "\(dirs) dir / \(files.count) file  \(ByteFormat.short(total))  [\(sortOrder.label)]"
        if !mask.matchesEverything { text += "  mask:\(mask.displayText)" }
        if showHidden { text += "  +hidden" }
        if !marks.isEmpty { text += "  mark:\(marks.count)" }
        if loadError != nil { text += "  ⚠︎ 読み込めません" }
        return text
    }
}
