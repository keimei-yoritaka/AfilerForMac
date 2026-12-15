import Foundation

/// 一括リネームの「名前の作り方」。
/// ファイルシステムに触らない純粋関数なので、プレビューと実行で同じコードを使える。
public enum BatchRename {

    public struct Pair: Sendable, Hashable {
        public let oldName: String
        public let newName: String
        public var isChanged: Bool { oldName != newName }

        public init(oldName: String, newName: String) {
            self.oldName = oldName
            self.newName = newName
        }
    }

    /// 文字列置換モード
    public struct ReplaceOptions: Sendable {
        public var find: String
        public var replace: String
        public var caseSensitive: Bool
        /// 拡張子も置換対象に含めるか
        public var includeExtension: Bool

        public init(find: String = "", replace: String = "",
                    caseSensitive: Bool = true, includeExtension: Bool = false) {
            self.find = find
            self.replace = replace
            self.caseSensitive = caseSensitive
            self.includeExtension = includeExtension
        }
    }

    /// 連番モード
    public struct NumberOptions: Sendable {
        public var prefix: String
        public var suffix: String
        public var start: Int
        public var step: Int
        public var digits: Int
        public var keepExtension: Bool

        public init(prefix: String = "", suffix: String = "", start: Int = 1,
                    step: Int = 1, digits: Int = 3, keepExtension: Bool = true) {
            self.prefix = prefix
            self.suffix = suffix
            self.start = start
            self.step = step
            self.digits = digits
            self.keepExtension = keepExtension
        }
    }

    public static func plan(names: [String], replace options: ReplaceOptions) -> [Pair] {
        guard !options.find.isEmpty else {
            return names.map { Pair(oldName: $0, newName: $0) }
        }
        let comparison: String.CompareOptions = options.caseSensitive ? [] : [.caseInsensitive]

        return names.map { name in
            if options.includeExtension {
                let replaced = name.replacingOccurrences(
                    of: options.find, with: options.replace, options: comparison)
                return Pair(oldName: name, newName: replaced)
            }
            let ext = (name as NSString).pathExtension
            let stem = (name as NSString).deletingPathExtension
            let replaced = stem.replacingOccurrences(
                of: options.find, with: options.replace, options: comparison)
            let newName = ext.isEmpty ? replaced : "\(replaced).\(ext)"
            return Pair(oldName: name, newName: newName)
        }
    }

    public static func plan(names: [String], number options: NumberOptions) -> [Pair] {
        names.enumerated().map { index, name in
            let value = options.start + index * options.step
            let digits = max(1, options.digits)
            let number = String(format: "%0\(digits)d", value)

            let ext = (name as NSString).pathExtension
            var newName = "\(options.prefix)\(number)\(options.suffix)"
            if options.keepExtension, !ext.isEmpty { newName += ".\(ext)" }
            return Pair(oldName: name, newName: newName)
        }
    }

    // MARK: - 検証

    public enum Issue: Sendable, Hashable, CustomStringConvertible {
        case emptyName(old: String)
        case containsSeparator(name: String)
        case duplicateNewName(name: String)
        case collidesWithExisting(name: String)

        public var description: String {
            switch self {
            case .emptyName(let old): "『\(old)』の新しい名前が空です"
            case .containsSeparator(let name): "『\(name)』に / は使えません"
            case .duplicateNewName(let name): "『\(name)』が重複しています"
            case .collidesWithExisting(let name): "『\(name)』は既に存在します"
            }
        }
    }

    /// - Parameter existingNames: そのディレクトリにある全ての名前（リネーム対象も含む）
    public static func validate(_ pairs: [Pair], existingNames: Set<String>) -> [Issue] {
        var issues: [Issue] = []
        var seen = Set<String>()

        // リネーム対象は名前が空くので、衝突判定からは外す
        let vacating = Set(pairs.map(\.oldName))
        let occupied = existingNames.subtracting(vacating)

        for pair in pairs {
            if pair.newName.isEmpty {
                issues.append(.emptyName(old: pair.oldName))
                continue
            }
            if pair.newName.contains("/") || pair.newName.contains(":") {
                issues.append(.containsSeparator(name: pair.newName))
                continue
            }
            if !seen.insert(pair.newName).inserted {
                issues.append(.duplicateNewName(name: pair.newName))
            }
            if occupied.contains(pair.newName) {
                issues.append(.collidesWithExisting(name: pair.newName))
            }
        }
        return issues
    }

    // MARK: - 実行

    /// 名前の入れ替え（a→b, b→a）でも壊れないよう、必ず一時名を経由する 2 段階でリネームする。
    public static func apply(_ pairs: [Pair], in directory: URL) -> OperationSummary {
        var summary = OperationSummary()
        let fm = FileManager.default
        let targets = pairs.filter(\.isChanged)
        guard !targets.isEmpty else { return summary }

        let token = UUID().uuidString.prefix(8)
        var staged: [(temporary: URL, final: URL, original: String)] = []

        // 第 1 段階: 全部を一時名へ
        for pair in targets {
            let source = directory.appendingPathComponent(pair.oldName)
            let temporary = directory.appendingPathComponent(".afxrename-\(token)-\(staged.count)")
            do {
                try fm.moveItem(at: source, to: temporary)
                staged.append((temporary, directory.appendingPathComponent(pair.newName), pair.oldName))
            } catch {
                summary.failures.append(OperationFailure(url: source, message: error.localizedDescription))
            }
        }

        // 第 2 段階: 一時名から本来の名前へ
        for item in staged {
            do {
                try fm.moveItem(at: item.temporary, to: item.final)
                summary.succeeded += 1
            } catch {
                // 戻せるなら元の名前に戻す
                try? fm.moveItem(at: item.temporary,
                                 to: directory.appendingPathComponent(item.original))
                summary.failures.append(OperationFailure(
                    url: item.final, message: error.localizedDescription))
            }
        }
        return summary
    }
}
