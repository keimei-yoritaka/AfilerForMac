import Foundation

/// 名前つきのワイルドカード集合。
/// ファイルマスク（`s-;`）とワイルドカードマーク（`s-8`）で共用する。
public struct NamedPattern: Sendable, Hashable {
    public let label: String
    public let mask: FileMask

    public var key: Character? { label.first.map { Character($0.lowercased()) } }

    public init(label: String, mask: FileMask) {
        self.label = label
        self.mask = mask
    }
}

public final class PatternStore {
    public let fileURL: URL
    public private(set) var patterns: [NamedPattern] = []

    public init(fileURL: URL) {
        self.fileURL = fileURL
        load()
        if patterns.isEmpty {
            patterns = Self.builtIn
            save()
        }
    }

    public func load() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        var result: [NamedPattern] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let label = line[line.startIndex..<equals].trimmingCharacters(in: .whitespaces)
            let body = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if label.isEmpty || body.isEmpty { continue }
            result.append(NamedPattern(label: label, mask: FileMask.parse(body)))
        }
        patterns = result
    }

    public func save() {
        let text = patterns.map { "\($0.label) = \($0.mask.displayText)" }.joined(separator: "\n") + "\n"
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// ラベルの頭文字が重ならないように選んである（1 打で選べるように）
    public static let builtIn: [NamedPattern] = [
        NamedPattern(label: "all", mask: .all),
        NamedPattern(label: "image", mask: FileMask.parse("*.jpg;*.jpeg;*.png;*.gif;*.heic;*.webp;*.tif;*.tiff;*.bmp")),
        NamedPattern(label: "video", mask: FileMask.parse("*.mp4;*.mov;*.m4v;*.avi;*.mkv;*.webm")),
        NamedPattern(label: "doc", mask: FileMask.parse("*.pdf;*.docx;*.xlsx;*.pptx;*.doc;*.xls;*.ppt;*.pages;*.numbers;*.key")),
        NamedPattern(label: "text", mask: FileMask.parse("*.txt;*.md;*.csv;*.tsv;*.json;*.yaml;*.yml;*.log")),
        NamedPattern(label: "source", mask: FileMask.parse("*.swift;*.c;*.h;*.cpp;*.hpp;*.m;*.mm;*.py;*.rb;*.js;*.ts;*.go;*.rs;*.sh")),
        NamedPattern(label: "zip", mask: FileMask.parse("*.zip;*.7z;*.tar;*.gz;*.tgz;*.bz2;*.xz;*.rar;*.dmg")),
        NamedPattern(label: "music", mask: FileMask.parse("*.mp3;*.m4a;*.aac;*.flac;*.wav;*.aiff")),
    ]
}
