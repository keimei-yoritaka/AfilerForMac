import Foundation

/// フルディスクアクセス(TCC)の状態確認。
///
/// ファイラは ~/Library や他ユーザ領域を辿るため、非サンドボックスでも TCC に阻まれる。
/// 「許可されている場合のみ読める」既知のパスを試すのが確実な判定方法。
public enum FullDiskAccess {
    private static let probes = [
        "\(NSHomeDirectory())/Library/Safari",
        "\(NSHomeDirectory())/Library/Application Support/com.apple.TCC",
    ]

    public static var isGranted: Bool {
        for path in probes {
            // 存在するのに読めない → TCC で止められている
            if (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil {
                return true
            }
        }
        return false
    }

    /// システム設定 > プライバシーとセキュリティ > フルディスクアクセス
    public static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )!
}
