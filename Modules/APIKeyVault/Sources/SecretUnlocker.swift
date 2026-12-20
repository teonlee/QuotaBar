import Foundation
import LocalAuthentication

/// Asks the owner to prove it's them before a secret leaves the Keychain.
public protocol SecretUnlocking: Sendable {
    func unlock(reason: String) async -> Bool
}

/// Touch ID, with the account password as fallback
/// (`.deviceOwnerAuthentication`). No biometrics and no password set up, a
/// cancel, or any error is `false`: nothing is copied.
public struct DeviceOwnerUnlocker: SecretUnlocking {
    public init() {}

    public func unlock(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// Always says yes or no — tests and previews.
public struct FixedUnlocker: SecretUnlocking {
    public let result: Bool
    public init(_ result: Bool) { self.result = result }
    public func unlock(reason: String) async -> Bool { result }
}
