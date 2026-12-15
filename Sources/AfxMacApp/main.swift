import AppKit

// 開発用: 既定の設定ファイル一式を書き出して終わる。
// リポジトリの `examples/` はこれで作る（Scripts/dump-examples.sh）。
// GUI を立ち上げる前に片付けるので、画面が一瞬も出ない。
if let path = ProcessInfo.processInfo.environment["AFXMAC_DUMP_DEFAULTS"] {
    let ok = MainActor.assumeIsolated {
        DefaultsDump.write(to: URL(fileURLWithPath: path))
    }
    exit(ok ? 0 : 1)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
