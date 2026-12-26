import Foundation
import Observation
import ParityCore
import Security
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Same as System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Everything in the Settings window. Shared by all comparison windows and saved as it changes.
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    /// The self-check must not change what a person has set up.
    nonisolated static let isVerificationRun = CommandLine.arguments.contains("--qa-verify")

    // General
    var workspaceMode: WorkspaceMode { didSet { save(workspaceMode.rawValue, "parity.workspaceMode") } }
    var appearance: AppearanceMode { didSet { save(appearance.rawValue, "parity.appearance") } }
    var reloadsChangedFiles: Bool { didSet { save(reloadsChangedFiles, "parity.reloadsChangedFiles") } }
    var keepsRecent: Bool { didSet { save(keepsRecent, "parity.keepsRecent") } }
    var hasSeenGuide: Bool { didSet { save(hasSeenGuide, "parity.hasSeenGuide") } }

    // Comparison
    var startingSensitivity: Double { didSet { save(startingSensitivity, "parity.startingSensitivity") } }
    var linesUpPictures: Bool { didSet { save(linesUpPictures, "parity.linesUpPictures") } }
    var ignoresAntialiasing: Bool { didSet { save(ignoresAntialiasing, "parity.ignoresAntialiasing") } }
    var backdrop: CanvasBackdrop { didSet { save(backdrop.rawValue, "parity.backdrop") } }

    // Web and Figma
    var webPreset: DevicePreset { didSet { save(webPreset.rawValue, "parity.webPreset") } }
    /// The size of the screen when none of the usual ones is chosen.
    var webOwnWidth: Int { didSet { save(webOwnWidth, "parity.webOwnWidth") } }
    var webOwnHeight: Int { didSet { save(webOwnHeight, "parity.webOwnHeight") } }
    var webFullPage: Bool { didSet { save(webFullPage, "parity.webFullPage") } }
    var webReducesMotion: Bool { didSet { save(webReducesMotion, "parity.webReducesMotion") } }
    var webColorScheme: AppearanceMode { didSet { save(webColorScheme.rawValue, "parity.webColorScheme") } }
    var figmaToken: String {
        didSet {
            guard !Self.isVerificationRun, figmaToken != oldValue else { return }
            figmaTokenError = Keychain.write(figmaToken.trimmingCharacters(in: .whitespacesAndNewlines))
                ? nil : "The token could not be saved to the Keychain."
        }
    }
    private(set) var figmaTokenError: String?

    // Engineer
    var colorFormula: ColorFormula { didSet { save(colorFormula.rawValue, "parity.colorFormula") } }
    var showsAPCA: Bool { didSet { save(showsAPCA, "parity.showsAPCA") } }
    private(set) var tokenMap: DesignTokenMap?
    private(set) var tokenSource: String?
    private(set) var tokenError: String?

    static let builtInTokens = "tailwind"

    private init() {
        let d = UserDefaults.standard
        func text(_ key: String) -> String { d.string(forKey: key) ?? "" }
        func flag(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }
        let fresh = Self.isVerificationRun

        workspaceMode = fresh ? .visual : WorkspaceMode(rawValue: text("parity.workspaceMode")) ?? .visual
        appearance = fresh ? .system : AppearanceMode(rawValue: text("parity.appearance")) ?? .system
        reloadsChangedFiles = fresh || flag("parity.reloadsChangedFiles", true)
        keepsRecent = !fresh && flag("parity.keepsRecent", true)
        hasSeenGuide = fresh || flag("parity.hasSeenGuide", false)
        startingSensitivity = fresh ? 2.5 : d.object(forKey: "parity.startingSensitivity") as? Double ?? 2.5
        linesUpPictures = fresh || flag("parity.linesUpPictures", true)
        ignoresAntialiasing = !fresh && flag("parity.ignoresAntialiasing", false)
        backdrop = fresh ? .auto : CanvasBackdrop(rawValue: text("parity.backdrop")) ?? .auto
        webPreset = DevicePreset(rawValue: text("parity.webPreset")) ?? .iphonePro
        webOwnWidth = min(max(d.object(forKey: "parity.webOwnWidth") as? Int ?? 1280, 200), 4096)
        webOwnHeight = min(max(d.object(forKey: "parity.webOwnHeight") as? Int ?? 800, 200), 4096)
        webFullPage = !fresh && flag("parity.webFullPage", false)
        webReducesMotion = !fresh && flag("parity.webReducesMotion", false)
        webColorScheme = fresh ? .system : AppearanceMode(rawValue: text("parity.webColorScheme")) ?? .system
        colorFormula = fresh ? .e76 : ColorFormula(rawValue: text("parity.colorFormula")) ?? .e76
        showsAPCA = !fresh && flag("parity.showsAPCA", false)
        figmaToken = ""

        guard !fresh else { return }
        // Earlier versions kept the token in plain preferences. Move it once, then remove it there.
        if let old = d.string(forKey: "parity.figmaToken") {
            if old.isEmpty || Keychain.write(old) { d.removeObject(forKey: "parity.figmaToken") }
            figmaToken = old
        } else {
            figmaToken = Keychain.read() ?? ""
        }
        let tokens = text("parity.tokenSource")
        if tokens == Self.builtInTokens {
            useBuiltInTokens()
        } else if !tokens.isEmpty {
            loadTokens(from: URL(fileURLWithPath: tokens))
        }
    }

    private func save(_ value: Any, _ key: String) {
        guard !Self.isVerificationRun else { return }
        UserDefaults.standard.set(value, forKey: key)
    }

    // MARK: Design tokens

    var tokenDescription: String {
        guard let tokenMap else { return "None" }
        let name = tokenSource == Self.builtInTokens ? "Tailwind colors" : URL(fileURLWithPath: tokenSource ?? "").lastPathComponent
        return "\(name), \(tokenMap.count) colors"
    }

    func useBuiltInTokens() {
        setTokens(DesignTokenMap.tailwindPreset, source: Self.builtInTokens)
    }

    func loadTokens(from url: URL) {
        do {
            setTokens(try DesignTokenMap.load(from: url), source: url.path)
        } catch {
            tokenError = "\(url.lastPathComponent) has no colors Parity can read. Use a JSON or CSS file with color values."
        }
    }

    func clearTokens() { setTokens(nil, source: nil) }

    private func setTokens(_ map: DesignTokenMap?, source: String?) {
        tokenMap = map
        tokenSource = source
        tokenError = nil
        save(source ?? "", "parity.tokenSource")
    }
}

/// The one secret Parity keeps: a read-only Figma token.
enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.parity.studio.figma",
         kSecAttrAccount as String: "personal-access-token"]
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String) -> Bool {
        guard !value.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
