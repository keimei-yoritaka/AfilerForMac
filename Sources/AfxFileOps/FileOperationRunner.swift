import Foundation

/// コピー・移動の実行役。
///
/// 常にバックグラウンドで動き、進捗を返し、`Task.cancel()` で止まる。
/// あふw は同期コピーと外部ツールによる非同期コピー（FastCopy）を使い分けていたが、
/// ここでは**常に非同期**にしたので、その区別自体を無くしている。
public enum FileOperationRunner {

    /// 事前チェックで弾く理由
    public enum Rejection: Sendable, Hashable {
        case sameLocation
        case intoItself
        case sourceMissing

        public var message: String {
            switch self {
            case .sameLocation: "移動元と移動先が同じ場所です"
            case .intoItself: "自分自身の中には入れられません"
            case .sourceMissing: "元のファイルが見つかりません"
            }
        }
    }

    public static func run(
        _ request: FileOpRequest,
        ui: any FileOperationUI
    ) async -> OperationSummary {
        await run(request, ui: ui, forceDeepCopy: false)
    }

    /// - Parameter forceDeepCopy: 同一ボリュームでも「コピーしてから元を消す」経路を通す。
    ///   ボリュームを 2 つ用意せずにその経路をテストするための入口。
    static func run(
        _ request: FileOpRequest,
        ui: any FileOperationUI,
        forceDeepCopy: Bool
    ) async -> OperationSummary {
        var summary = OperationSummary()
        guard !request.sources.isEmpty else { return summary }

        // 全部が同一ボリューム内の移動なら、実体を動かさず名前の付け替えで済む
        let useFastMove = !forceDeepCopy
            && request.kind == .move
            && request.sources.allSatisfy {
                sameVolume($0.deletingLastPathComponent(), request.destinationDirectory)
            }

        var applyToAll: ConflictChoice?

        /// 衝突したときの答えを得る。「すべてに適用」が押されていれば以降は尋ねない。
        func resolve(_ source: URL, _ destination: URL) async -> ConflictChoice {
            if let applyToAll { return applyToAll }
            let response = await ui.resolveConflict(source: source, destination: destination)
            if response.applyToAll { applyToAll = response.choice }
            return response.choice
        }

        if useFastMove {
            for (index, source) in request.sources.enumerated() {
                if Task.isCancelled { summary.cancelled = true; break }
                await ui.report(progress: OperationProgress(
                    completed: index, total: request.sources.count,
                    currentName: source.lastPathComponent))

                if let rejection = validate(
                    source: source, destinationDirectory: request.destinationDirectory,
                    kind: request.kind, renaming: request.rootName != nil) {
                    summary.failures.append(OperationFailure(url: source, message: rejection.message))
                    continue
                }

                var destination = request.destinationDirectory
                    .appendingPathComponent(request.rootName ?? source.lastPathComponent)

                if FileManager.default.fileExists(atPath: destination.path) {
                    switch await resolve(source, destination) {
                    case .skip: summary.skipped += 1; continue
                    case .cancel: summary.cancelled = true; return summary
                    case .keepBoth: destination = UniqueName.make(for: destination)
                    case .overwrite:
                        try? FileManager.default.removeItem(at: destination)
                    }
                }

                do {
                    try FileManager.default.moveItem(at: source, to: destination)
                    summary.succeeded += 1
                } catch {
                    summary.failures.append(OperationFailure(
                        url: source, message: error.localizedDescription))
                }
            }
            await ui.report(progress: OperationProgress(
                completed: request.sources.count, total: request.sources.count, currentName: ""))
            return summary
        }

        // 遅い経路: ツリーを展開してファイル単位で運ぶ
        var plans: [(root: URL, nodes: [TreeFlattener.Node])] = []
        for source in request.sources {
            if let rejection = validate(
                source: source, destinationDirectory: request.destinationDirectory,
                kind: request.kind, renaming: request.rootName != nil) {
                summary.failures.append(OperationFailure(url: source, message: rejection.message))
                continue
            }
            do {
                plans.append((source, try TreeFlattener.flatten(source)))
            } catch {
                summary.failures.append(OperationFailure(url: source, message: error.localizedDescription))
            }
        }

        let total = plans.reduce(0) { $0 + TreeFlattener.fileCount($1.nodes) }
        var completed = 0
        await ui.report(progress: OperationProgress(completed: 0, total: total, currentName: ""))

        for plan in plans {
            if Task.isCancelled { summary.cancelled = true; break }

            // ルート自身の宛先。ここだけ衝突を尋ね、以降はその判断を引き継ぐ。
            // 名前の指定（リネームしてコピー）があれば先頭だけその名前にする。
            // 配下は rootDestination からの相対パスで並ぶので元の名前のまま
            var rootDestination = request.destinationDirectory
                .appendingPathComponent(request.rootName ?? plan.root.lastPathComponent)
            var overwriteInsideTree = false

            // 同じ場所へのコピーは「複製したい」という意思表示なので、
            // 自分自身に上書きしないよう名前を付け替える。ここは尋ねない。
            // 名前を指定されたときは付け替えない（付ける名前はもう決まっている）
            let duplicating = request.kind == .copy && request.rootName == nil
                && Self.isDuplicate(plan.root, request.destinationDirectory)
            if duplicating {
                rootDestination = CopyName.destination(
                    for: plan.root, in: request.destinationDirectory)
            }

            if !duplicating, FileManager.default.fileExists(atPath: rootDestination.path) {
                switch await resolve(plan.root, rootDestination) {
                case .skip:
                    summary.skipped += 1
                    completed += TreeFlattener.fileCount(plan.nodes)
                    continue
                case .cancel:
                    summary.cancelled = true
                    return summary
                case .keepBoth:
                    rootDestination = UniqueName.make(for: rootDestination)
                case .overwrite:
                    // ディレクトリなら中身をマージし、同名ファイルは上書きする
                    overwriteInsideTree = true
                }
            }

            var treeFailed = false
            for node in plan.nodes {
                if Task.isCancelled { summary.cancelled = true; break }

                let destination = node.relativePath.isEmpty
                    ? rootDestination
                    : rootDestination.appendingPathComponent(node.relativePath)

                do {
                    if node.isDirectory {
                        try FileCopier.createDirectory(at: destination, like: node.source)
                        continue
                    }

                    if FileManager.default.fileExists(atPath: destination.path),
                       !overwriteInsideTree,
                       node.relativePath.isEmpty == false {
                        // マージ中に出てきた同名ファイル。ルートの判断が「上書き」でなければ尋ねる。
                        switch await resolve(node.source, destination) {
                        case .skip: summary.skipped += 1; completed += 1; continue
                        case .cancel: summary.cancelled = true; return summary
                        case .keepBoth:
                            try FileCopier.copyFile(from: node.source, to: UniqueName.make(for: destination))
                            summary.succeeded += 1
                            completed += 1
                            continue
                        case .overwrite: break
                        }
                    }

                    try FileCopier.copyFile(from: node.source, to: destination)
                    summary.succeeded += 1
                } catch {
                    treeFailed = true
                    summary.failures.append(OperationFailure(
                        url: node.source, message: "\(error)"))
                }
                completed += 1
                await ui.report(progress: OperationProgress(
                    completed: completed, total: total,
                    currentName: node.source.lastPathComponent))
            }

            // 移動のときは、そのツリーを運び終えてから元を消す。
            // 1 つでも失敗していたら消さない（データを失わせない）。
            if request.kind == .move, !treeFailed, !summary.cancelled {
                do {
                    try FileManager.default.removeItem(at: plan.root)
                } catch {
                    summary.failures.append(OperationFailure(
                        url: plan.root, message: "コピーはできましたが元を消せません: \(error.localizedDescription)"))
                }
            }
        }

        return summary
    }

    /// 明らかにおかしい操作を実行前に弾く。
    ///
    /// - Parameter kind: **コピーは同じ場所でも通す**（`report_copy.txt` として複製する）。
    ///   移動は同じ場所なら何も起きないので断る。
    /// - Parameter renaming: 先頭の名前を変えて運ぶか。変えるなら同じ場所への移動も意味がある。
    public static func validate(
        source: URL, destinationDirectory: URL, kind: FileOpKind = .move,
        renaming: Bool = false
    ) -> Rejection? {
        guard FileManager.default.fileExists(atPath: source.path) else { return .sourceMissing }

        let sourcePath = source.standardizedFileURL.path
        let destinationPath = destinationDirectory.standardizedFileURL.path

        if source.deletingLastPathComponent().standardizedFileURL.path == destinationPath {
            if kind == .move && !renaming { return .sameLocation }
            // コピーは通す。名前は CopyName が付け替える
        }
        // 自分の下に自分を入れようとしている
        if destinationPath == sourcePath || destinationPath.hasPrefix(sourcePath + "/") {
            return .intoItself
        }
        return nil
    }

    /// この操作が「同じ場所への複製」か
    static func isDuplicate(_ source: URL, _ destinationDirectory: URL) -> Bool {
        source.deletingLastPathComponent().standardizedFileURL.path
            == destinationDirectory.standardizedFileURL.path
    }

    static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIdentifierKey]
        guard let va = try? a.resourceValues(forKeys: keys).volumeIdentifier,
              let vb = try? b.resourceValues(forKeys: keys).volumeIdentifier else { return false }
        return va.isEqual(vb)
    }
}
