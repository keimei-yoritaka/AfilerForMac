import Darwin
import Foundation

/// 1 ファイル分のコピー。
///
/// `FileManager.copyItem` を使わないのは、拡張属性・リソースフォーク・ACL・
/// quarantine フラグ・作成日時を落とさずに運ぶ必要があるため。
/// `copyfile(3)` の `COPYFILE_ALL` はこれらをまとめて面倒を見てくれる。
public enum FileCopier {

    public struct CopyError: Error, CustomStringConvertible {
        public let code: Int32
        public var description: String { String(cString: strerror(code)) }
    }

    /// ファイル 1 個（またはシンボリックリンク 1 本）をコピーする。
    /// - 同一ボリュームなら APFS のクローンを試し、実体のコピーを避ける。
    /// - シンボリックリンクは辿らず、リンクそのものを複製する。
    public static func copyFile(from source: URL, to destination: URL) throws {
        // COPYFILE_CLONE は宛先が存在すると失敗する（COPYFILE_EXCL 相当）ので、
        // 空いているときだけ試す。同一ボリュームでなければ自動的に通常コピーになる。
        if !FileManager.default.fileExists(atPath: destination.path) {
            let cloneFlags = copyfile_flags_t(COPYFILE_CLONE | COPYFILE_NOFOLLOW_SRC)
            if copyfile(source.path, destination.path, nil, cloneFlags) == 0 { return }
        }

        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_NOFOLLOW_SRC | COPYFILE_UNLINK)
        if copyfile(source.path, destination.path, nil, flags) != 0 {
            throw CopyError(code: errno)
        }
    }

    /// ディレクトリを作り、元のディレクトリの属性を引き継ぐ。
    public static func createDirectory(at destination: URL, like source: URL) throws {
        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        }
        // データを伴わないメタデータだけの複製。失敗しても中身は運べているので致命傷にしない。
        _ = copyfile(source.path, destination.path,
                     nil, copyfile_flags_t(COPYFILE_METADATA | COPYFILE_NOFOLLOW))
    }
}
