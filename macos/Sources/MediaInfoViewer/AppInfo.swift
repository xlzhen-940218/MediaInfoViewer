import Foundation

enum AppInfo {
    static let displayName = "Media Info Viewer"
    static let version: String = {
        if let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String, !version.isEmpty {
            return version
        }
        return "1.0.0"
    }()

    static let build: String = {
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           !build.isEmpty {
            return build
        }
        return "1"
    }()

    static let copyright = "Copyright © 2026 xlzhen. MIT licensed."
}
