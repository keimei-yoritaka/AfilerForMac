import CoreServices
import Foundation

/// カレントディレクトリを監視して、外で変化があったら知らせる。
///
/// `DispatchSource` の vnode 監視ではなく FSEvents を使うのは、
/// ディレクトリ自体が改名・移動されたときも追随できることと、
/// ディレクトリの fd を開きっぱなしにしないで済むため。
public final class DirectoryWatcher: @unchecked Sendable {

    private let onChange: @Sendable () -> Void
    private var stream: FSEventStreamRef?
    private let lock = NSLock()

    /// 連続した変更をまとめる秒数。細かい書き込みのたびに再読み込みしないための間。
    private let latency: CFTimeInterval = 0.3

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    deinit { stop() }

    public func watch(_ url: URL) {
        stop()
        lock.lock()
        defer { lock.unlock() }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil
        )

        let flags = UInt32(
            kFSEventStreamCreateFlagNoDefer      // 最初の変更をすぐ通知する
            | kFSEventStreamCreateFlagWatchRoot  // 監視対象自体の改名・移動も拾う
        )

        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            Self.callback,
            &context,
            [url.standardizedFileURL.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else { return }

        // メインキューで受けるので、通知の受け手は UI をそのまま触れる
        FSEventStreamSetDispatchQueue(created, DispatchQueue.main)
        FSEventStreamStart(created)
        stream = created
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// C の関数ポインタになるので、何もキャプチャしてはいけない。
    private static let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
        guard let info else { return }
        Unmanaged<DirectoryWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
    }
}
