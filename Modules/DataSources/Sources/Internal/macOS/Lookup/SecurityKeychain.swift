#if os(macOS)
import Diagnostics
import Foundation
import LocalAuthentication
import Security

/// The Mac's secret store: its Keychain, asked through the `security` tool.
/// A password is answered as `security -w` prints it; with no account, a save
/// names the person, as Claude Code's own item does.
struct SecurityKeychain: KeychainItems {
    /// Runs `security` with these arguments: exit status and stdout.
    typealias Run = @Sendable (_ arguments: [String]) -> (status: Int32, output: String)

    var run: Run = SecurityKeychain.system
    var log = AppLog.credentials

    /// The item's password as `security -w` prints it; `nil` when there is
    /// none. Exit 44 is an item that isn't there; any other failure is the
    /// Keychain refusing one that may be, logged with its status, which the
    /// person needs to see (#271, #693).
    func password(service: String, account: String?) -> String? {
        let named = account.map { ["-a", $0] } ?? []
        let (status, output) = run(["find-generic-password", "-s", service] + named + ["-w"])
        if status != 0, status != Self.itemNotFound {
            log.error("Keychain item '\(service)' couldn't be read: security exited with \(status)")
        }
        return status == 0 ? output : nil
    }

    /// `security`'s exit status for an item that isn't there.
    static let itemNotFound: Int32 = 44

    func save(_ password: String, service: String, account: String?) -> Bool {
        run(["add-generic-password", "-U", "-s", service, "-a", account ?? NSUserName(), "-w", password]).status == 0
    }

    func unattendedPassword(service: String, account: String?) -> String? {
        let context = LAContext()
        context.interactionNotAllowed = true
        return unattendedItem(service: service, account: account, context: context).flatMap {
            String(data: $0.password, encoding: .utf8)
        }
    }

    func replaceUnattendedPassword(_ password: String, matching expected: String, service: String, account: String?) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        guard let item = unattendedItem(service: service, account: account, context: context),
              item.password == Data(expected.utf8) else { return false }
        let query = [kSecMatchItemList as String: [item.reference], kSecUseAuthenticationContext as String: context] as [String: Any]
        let changes = [kSecValueData as String: Data(password.utf8)]
        return SecItemUpdate(query as CFDictionary, changes as CFDictionary) == errSecSuccess
    }

    private func unattendedItem(service: String, account: String?, context: LAContext) -> (password: Data, reference: Data)? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnPersistentRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecUseAuthenticationContext as String: context,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let references = result as? [Data], references.count == 1,
              let reference = references.first else { return nil }
        let read: [String: Any] = [
            kSecMatchItemList as String: [reference],
            kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: context,
        ]
        guard SecItemCopyMatching(read as CFDictionary, &result) == errSecSuccess,
              let password = result as? Data else { return nil }
        return (password, reference)
    }

    /// The real `/usr/bin/security`, run synchronously with both pipes drained.
    static let system: Run = { arguments in
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            _ = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, "")
        }
    }
}
#endif
