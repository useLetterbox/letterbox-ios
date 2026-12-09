import Foundation
import UIKit

/// The SDK's version, sent with each session so support knows what's in the app.
public let letterboxSDKVersion = "1.2.2"

enum Device {
    /// "ios/1.0.0"; the React Native module says "expo/…".
    @MainActor static var sdkTag = "ios/\(letterboxSDKVersion)"

    /// What app and phone this is, for the team (no identifiers: no IDFA,
    /// no vendor ID).
    @MainActor static func appInfo() -> [String: Any] {
        let bundle = Bundle.main
        var info: [String: Any] = [
            "platform": "ios",
            "osVersion": UIDevice.current.systemVersion,
            "device": model(),
            "sdk": sdkTag,
        ]
        info["appId"] = bundle.bundleIdentifier
        info["appVersion"] = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        info["build"] = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return info
    }

    /// "iPhone16,2", like support tools show it.
    static func model() -> String {
        #if targetEnvironment(simulator)
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        #endif
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    static var language: String { Locale.preferredLanguages.first ?? "en" }
    static var timezone: String { TimeZone.current.identifier }

    /// Which Apple push service this build's tokens belong to: development
    /// builds (and the simulator) use the sandbox, App Store and TestFlight
    /// builds production. Read from the app's provisioning profile.
    static func apnsEnvironment() -> String {
        #if targetEnvironment(simulator)
        return "sandbox"
        #else
        guard
            let path = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
            let data = FileManager.default.contents(atPath: path)
        else { return "production" }
        return apnsEnvironment(profile: data)
        #endif
    }

    static func apnsEnvironment(profile data: Data) -> String {
        // The profile is a signed plist; its XML is readable as is.
        let text = String(decoding: data, as: UTF8.self)
        guard let range = text.range(of: "<key>aps-environment</key>") else { return "production" }
        let rest = text[range.upperBound...].prefix(200)
        return rest.contains("<string>development</string>") ? "sandbox" : "production"
    }

    /// An APNs device token as the hex string push services expect.
    static func hex(_ token: Data) -> String {
        token.map { String(format: "%02x", $0) }.joined()
    }
}
