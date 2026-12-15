// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AfxMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AfxMacApp", targets: ["AfxMacApp"]),
        .library(name: "AfxCore", targets: ["AfxCore"]),
        .library(name: "AfxCommand", targets: ["AfxCommand"]),
        .library(name: "AfxFileOps", targets: ["AfxFileOps"]),
        .library(name: "AfxArchive", targets: ["AfxArchive"]),
    ],
    targets: [
        // モデル層: ファイル列挙・ソート・ペイン状態。UI 非依存。
        .target(name: "AfxCore"),

        // コマンド層: CommandID / キーマップ / ディスパッチャ状態機械。UI・モデル非依存。
        .target(name: "AfxCommand", dependencies: ["AfxCore"]),

        // ファイル操作: コピー/移動/削除/リネーム。UI 非依存。
        .target(name: "AfxFileOps"),

        // 書庫: 一覧・展開・圧縮。macOS 標準の bsdtar / ditto に委ねる。
        .target(name: "AfxArchive", dependencies: ["AfxCore"]),

        // アプリ本体: AppKit
        .executableTarget(
            name: "AfxMacApp",
            dependencies: ["AfxCore", "AfxCommand", "AfxFileOps", "AfxArchive"]
        ),

        .testTarget(name: "AfxCoreTests", dependencies: ["AfxCore"]),
        .testTarget(name: "AfxCommandTests", dependencies: ["AfxCommand"]),
        .testTarget(name: "AfxFileOpsTests", dependencies: ["AfxFileOps"]),
        .testTarget(name: "AfxArchiveTests", dependencies: ["AfxArchive"]),
    ]
)
