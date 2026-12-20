import AppKit
import Foundation
import Observation

/// The pasteboard as the clipboard guard sees it — injectable, so the clear
/// decision is tested without touching the real clipboard.
@MainActor
public protocol SecretPasteboard: AnyObject {
    var changeCount: Int { get }
    /// Puts `secret` on the pasteboard and returns the change count it got.
    func writeSecret(_ secret: String) -> Int
    func clear()
}

/// `NSPasteboard.general`, with the secret marked concealed and transient so
/// clipboard managers that honour nspasteboard.org skip it.
@MainActor
public final class SystemSecretPasteboard: SecretPasteboard {
    private let pasteboard: NSPasteboard

    public init(_ pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public var changeCount: Int { pasteboard.changeCount }

    public func writeSecret(_ secret: String) -> Int {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(secret, forType: .string)
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        return pasteboard.changeCount
    }

    public func clear() {
        pasteboard.clearContents()
    }
}

/// Copies a secret and clears the clipboard `duration` seconds later — but only
/// if nothing else has been copied since. App-lifetime (`shared`), so the timer
/// outlives the popover closing.
@MainActor
@Observable
public final class ClipboardAutoClear {
    /// Clear the clipboard only if it still holds what we put there.
    public nonisolated static func shouldClear(recordedChangeCount: Int, currentChangeCount: Int) -> Bool {
        recordedChangeCount == currentChangeCount
    }

    /// Seconds until the clipboard clears; nil when no copy is pending.
    public private(set) var secondsRemaining: Int?

    public let duration: Int
    @ObservationIgnored private let pasteboard: SecretPasteboard
    @ObservationIgnored private var recordedChangeCount: Int?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let tick: Duration

    public init(pasteboard: SecretPasteboard, duration: Int = 30, tick: Duration = .seconds(1)) {
        self.pasteboard = pasteboard
        self.duration = duration
        self.tick = tick
    }

    public func copy(_ secret: String) {
        recordedChangeCount = pasteboard.writeSecret(secret)
        secondsRemaining = duration
        timer?.cancel()
        timer = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: self.tick)
                if Task.isCancelled { return }
                self.advance()
                if self.secondsRemaining == nil { return }
            }
        }
    }

    /// One tick: count down; at zero, clear if the clipboard is still ours.
    /// Something else copied meanwhile ends the countdown and leaves it alone.
    func advance() {
        guard let recorded = recordedChangeCount, let remaining = secondsRemaining else { return }
        guard Self.shouldClear(recordedChangeCount: recorded, currentChangeCount: pasteboard.changeCount) else {
            finish()
            return
        }
        if remaining <= 1 {
            pasteboard.clear()
            finish()
        } else {
            secondsRemaining = remaining - 1
        }
    }

    private func finish() {
        recordedChangeCount = nil
        secondsRemaining = nil
    }
}
