import Foundation

/// Single source for the version shown in About, Settings, and diagnostics.
/// A bundled app reads its Info.plist; a command-line build has no bundle and
/// falls back to the value below, which `scripts/verify.sh` keeps in step with
/// `Resources/Info.plist`.
public enum AppVersion {
    public static let fallback = "0.7.0"
    public static let fallbackBuild = "7"

    public static var short: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallback
    }

    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? fallbackBuild
    }
}
