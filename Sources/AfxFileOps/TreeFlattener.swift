import Foundation

/// コピー対象のツリーを 1 件ずつのノードに展開する。
///
/// `copyfile` の `COPYFILE_RECURSIVE` に任せずに自前で展開するのは、
/// **進捗を出し、途中で中断できるようにする**ため。
/// ディレクトリごと丸投げすると、巨大なフォルダのコピーを止められなくなる。
public enum TreeFlattener {

    public struct Node: Sendable, Hashable {
        public let source: URL
        /// コピー元のルートからの相対パス
        public let relativePath: String
        public let isDirectory: Bool
    }

    /// 親ディレクトリが子より先に来る順で返す。
    /// シンボリックリンクはディレクトリでも辿らず、1 ノードとして扱う。
    public static func flatten(_ root: URL) throws -> [Node] {
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let isSymlink = values.isSymbolicLink ?? false
        let isDirectory = (values.isDirectory ?? false) && !isSymlink

        let rootNode = Node(source: root, relativePath: "", isDirectory: isDirectory)
        guard isDirectory else { return [rootNode] }

        var nodes = [rootNode]
        let prefix = root.standardizedFileURL.path

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else { return nodes }

        for case let url as URL in enumerator {
            let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let link = v?.isSymbolicLink ?? false
            let dir = (v?.isDirectory ?? false) && !link

            let path = url.standardizedFileURL.path
            guard path.hasPrefix(prefix + "/") else { continue }
            let relative = String(path.dropFirst(prefix.count + 1))

            nodes.append(Node(source: url, relativePath: relative, isDirectory: dir))
        }
        return nodes
    }

    /// 進捗の分母。ディレクトリは作るだけなので数えない。
    public static func fileCount(_ nodes: [Node]) -> Int {
        nodes.count { !$0.isDirectory }
    }
}
