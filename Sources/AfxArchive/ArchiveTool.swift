import AfxCore
import Foundation

/// 書庫の一覧・展開・作成。すべて macOS 標準のコマンドに委ねる。
///
/// libarchive を直接叩けないため（SDK にヘッダが無い）、
/// **libarchive 実装である `bsdtar` を通して**同じ機能を得ている。
public enum ArchiveTool {

    public struct Failure: Error, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    /// 外部ツールが要る形式のために、実行ファイルを探す
    public static func locate(_ command: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/", "/usr/local/bin/", "/usr/bin/", "/bin/",
        ].map { $0 + command }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// いま作成に使える形式。導入されていない外部ツールが要るものは外す。
    public static func availableFormats() -> [ArchiveFormat] {
        ArchiveFormat.allCases.filter { format in
            guard format.needsExternalTool else { return true }
            return locate("7zz") != nil
        }
    }

    // MARK: - 一覧

    public static func list(_ archive: URL) async throws -> [ArchiveItem] {
        // 日本語のファイル名がエスケープされないよう UTF-8 ロケールで走らせる
        if archive.pathExtension.lowercased() == "7z" {
            return try await listWith7zz(archive)
        }
        let command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -tvf \(CommandRunner.quote(archive.path))"
        let outcome = await CommandRunner.run(
            command, workingDirectory: archive.deletingLastPathComponent(), waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "書庫を読めません: \(outcome.output)")
        }
        return ArchiveListing.parse(outcome.output)
    }

    /// 7z は bsdtar が読めないことがあるので 7zz に任せる
    private static func listWith7zz(_ archive: URL) async throws -> [ArchiveItem] {
        guard let tool = locate("7zz") else {
            throw Failure(message: "7z を読むには 7zz が要ります（brew install sevenzip）")
        }
        let command = "\(CommandRunner.quote(tool)) l -ba -slt \(CommandRunner.quote(archive.path))"
        let outcome = await CommandRunner.run(
            command, workingDirectory: archive.deletingLastPathComponent(), waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "書庫を読めません: \(outcome.output)")
        }
        return SevenZipListing.parse(outcome.output)
    }

    // MARK: - 展開

    /// - Parameters:
    ///   - items: nil なら全部。指定すればその項目だけ取り出す。
    ///   - stripComponents: 取り出したパスの先頭から落とす階層数。
    ///     書庫の中の `src/sub` にいるときに `src/sub/a.txt` を取り出すと、
    ///     そのままでは `出力先/src/sub/a.txt` になってしまう。2 を渡せば `出力先/a.txt` になる。
    public static func extract(
        _ archive: URL, items: [String]? = nil, to destination: URL, stripComponents: Int = 0
    ) async throws {
        try FileManager.default.createDirectory(
            at: destination, withIntermediateDirectories: true)

        let targets = (items ?? []).map { CommandRunner.quote($0) }.joined(separator: " ")

        if archive.pathExtension.lowercased() == "7z" {
            try await extract7z(archive, targets: targets, to: destination,
                                stripComponents: stripComponents)
            return
        }

        let strip = stripComponents > 0 ? "--strip-components=\(stripComponents) " : ""
        let command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -xf \(CommandRunner.quote(archive.path)) "
            + "-C \(CommandRunner.quote(destination.path)) \(strip)\(targets)"

        let outcome = await CommandRunner.run(
            command, workingDirectory: destination, waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "展開に失敗しました: \(outcome.output)")
        }
    }

    /// 7zz には `--strip-components` が無いので、いったん別の場所へ出してから引き上げる
    private static func extract7z(
        _ archive: URL, targets: String, to destination: URL, stripComponents: Int
    ) async throws {
        guard let tool = locate("7zz") else {
            throw Failure(message: "7z を展開するには 7zz が要ります（brew install sevenzip）")
        }
        let output = stripComponents > 0
            ? destination.appendingPathComponent(".afx7z-\(UUID().uuidString)")
            : destination
        if stripComponents > 0 {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        }
        defer { if stripComponents > 0 { try? FileManager.default.removeItem(at: output) } }

        let command = "\(CommandRunner.quote(tool)) x -y "
            + "-o\(CommandRunner.quote(output.path)) "
            + "\(CommandRunner.quote(archive.path)) \(targets)"
        let outcome = await CommandRunner.run(
            command, workingDirectory: destination, waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "展開に失敗しました: \(outcome.output)")
        }
        guard stripComponents > 0 else { return }

        // 指定された階層だけ潜って、その中身を出力先へ引き上げる
        var source = output
        for _ in 0..<stripComponents {
            let children = (try? FileManager.default.contentsOfDirectory(
                at: source, includingPropertiesForKeys: nil)) ?? []
            guard let next = children.first, children.count == 1 else { break }
            source = next
        }
        for child in (try? FileManager.default.contentsOfDirectory(
            at: source, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.moveItem(
                at: child, to: destination.appendingPathComponent(child.lastPathComponent))
        }
    }

    // MARK: - 作成

    /// - Parameters:
    ///   - sources: 固める対象。すべて同じディレクトリにある前提。
    ///   - archive: 作る書庫のパス（拡張子込み）
    public static func create(
        _ sources: [URL], format: ArchiveFormat, at archive: URL
    ) async throws {
        guard let workingDirectory = sources.first?.deletingLastPathComponent() else {
            throw Failure(message: "対象がありません")
        }
        let names = sources.map { CommandRunner.quote($0.lastPathComponent) }.joined(separator: " ")
        let output = CommandRunner.quote(archive.path)

        // zip は ditto に任せるが、入力の形で結果が変わるので分ける:
        //   ・ディレクトリ 1 つ → --keepParent でそのディレクトリ名を残す（狙い通り）
        //   ・ファイル 1 つ、または複数 → --keepParent は**親ディレクトリ名**を足してしまうので使えない。
        //     一時ディレクトリに並べ直してから、その中身を固める。
        if format == .zip {
            let isSingleDirectory = sources.count == 1 && {
                var isDirectory: ObjCBool = false
                let exists = FileManager.default.fileExists(
                    atPath: sources[0].path, isDirectory: &isDirectory)
                return exists && isDirectory.boolValue
            }()

            if isSingleDirectory {
                let command = "/usr/bin/ditto -c -k --sequesterRsrc --keepParent \(names) \(output)"
                let outcome = await CommandRunner.run(
                    command, workingDirectory: workingDirectory, waitsForExit: true)
                guard outcome.succeeded else {
                    throw Failure(message: "圧縮に失敗しました: \(outcome.output)")
                }
            } else {
                try await createZipViaStaging(sources, at: archive)
            }
            return
        }

        let command: String
        switch format {
        case .zip:
            fatalError("上で処理済み")
        case .tar:
            command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -cf \(output) \(names)"
        case .tarGz:
            command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -czf \(output) \(names)"
        case .tarBz2:
            command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -cjf \(output) \(names)"
        case .tarXz:
            command = "LC_ALL=en_US.UTF-8 /usr/bin/tar -cJf \(output) \(names)"
        case .sevenZip:
            guard let tool = locate("7zz") else {
                throw Failure(message: "7z で固めるには 7zz が要ります（brew install sevenzip）")
            }
            command = "\(CommandRunner.quote(tool)) a -y \(output) \(names)"
        }

        let outcome = await CommandRunner.run(
            command, workingDirectory: workingDirectory, waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "圧縮に失敗しました: \(outcome.output)")
        }
    }

    /// 選んだものが**書庫の直下に並ぶ**ように固める。
    ///
    /// `ditto` は入力を 1 つしか取れず、`--keepParent` はファイルに対しては
    /// 親ディレクトリ名を足してしまう。そこで一時ディレクトリにハードリンクを並べ、
    /// **その中身**を `--keepParent` なしで固める（実体はコピーしない）。
    private static func createZipViaStaging(_ sources: [URL], at archive: URL) async throws {
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("AfxMacPack-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        for source in sources {
            let link = staging.appendingPathComponent(source.lastPathComponent)
            // ハードリンクが張れない相手（別ボリューム等）はコピーで代用する
            if (try? FileManager.default.linkItem(at: source, to: link)) == nil {
                try FileManager.default.copyItem(at: source, to: link)
            }
        }

        let command = "/usr/bin/ditto -c -k --sequesterRsrc "
            + "\(CommandRunner.quote(staging.path)) \(CommandRunner.quote(archive.path))"
        let outcome = await CommandRunner.run(
            command, workingDirectory: staging, waitsForExit: true)
        guard outcome.succeeded else {
            throw Failure(message: "圧縮に失敗しました: \(outcome.output)")
        }
    }
}

/// `7zz l -ba -slt` の出力を読む
enum SevenZipListing {
    static func parse(_ output: String) -> [ArchiveItem] {
        var items: [ArchiveItem] = []
        var path: String?
        var size: Int64 = 0
        var isDirectory = false
        var date: Date?

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        func flush() {
            if let path, !path.isEmpty {
                items.append(ArchiveItem(
                    path: path, isDirectory: isDirectory, size: size, modificationDate: date))
            }
            path = nil; size = 0; isDirectory = false; date = nil
        }

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }
            guard let equals = line.range(of: " = ") else { continue }
            let key = String(line[line.startIndex..<equals.lowerBound])
            let value = String(line[equals.upperBound...])

            switch key {
            case "Path": flush(); path = value
            case "Size": size = Int64(value) ?? 0
            case "Attributes": isDirectory = value.hasPrefix("D")
            case "Modified": date = formatter.date(from: value)
            default: break
            }
        }
        flush()
        return items
    }
}
