import Darwin
import Foundation

/// Moves the data folders from before the TosunBar -> AyBar rename, once, at
/// launch: `~/.tosun-bar` to `~/.aybar` and `~/.config/tosun-bar` to
/// `~/.config/aybar`. Each old path is left as a link to the new folder, since
/// other tools still read files there. A new folder that already exists is
/// never written over, and running it again changes nothing.
///
/// Migration code: remove it, with the links, once nothing reads the old paths.
public struct RenameMigration {
    public enum Outcome: Equatable, Sendable {
        /// No old folder: a fresh install, or one that never used it.
        case nothingToMove
        /// The old folder now lives at the new path, with a link left behind.
        case moved
        /// Moved on an earlier launch: the old path links to the new folder.
        case alreadyMoved
        /// Both folders exist as they are; the new one wins and the old one is left alone.
        case bothPresent
        case failed(String)
    }

    public let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// Old and new, relative to home. Each pair shares its parent folder.
    static let renames = [(old: ".tosun-bar", new: ".aybar"), (old: ".config/tosun-bar", new: ".config/aybar")]

    var folders: [(old: URL, new: URL)] {
        Self.renames.map { (home.appendingPathComponent($0.old), home.appendingPathComponent($0.new)) }
    }

    @discardableResult
    public func run() -> [Outcome] {
        folders.map { folder in
            let outcome = move(from: folder.old, to: folder.new)
            if outcome == .moved || outcome == .alreadyMoved {
                rewriteSettings(in: folder.new)
            }
            switch outcome {
            case .moved: AppLog.updates.info("Moved \(folder.old.path) to \(folder.new.path)")
            case .bothPresent: AppLog.updates.info("Both \(folder.old.path) and \(folder.new.path) exist; using the new one")
            case .failed(let reason): AppLog.updates.error("Could not move \(folder.old.path): \(reason)")
            case .nothingToMove, .alreadyMoved: break
            }
            return outcome
        }
    }

    func move(from old: URL, to new: URL) -> Outcome {
        if Self.exists(new) {
            guard Self.isLink(old) else { return Self.exists(old) ? .bothPresent : .nothingToMove }
            return old.resolvingSymlinksInPath().path == new.resolvingSymlinksInPath().path ? .alreadyMoved : .bothPresent
        }
        // a dangling link counts as nothing to move
        guard FileManager.default.fileExists(atPath: old.path) else { return .nothingToMove }

        // RENAME_EXCL: never replace a folder that appeared since the check above.
        // An old path that is itself a link moves as a link; both stay in the same parent folder.
        if renamex_np(old.path, new.path, UInt32(RENAME_EXCL)) != 0 {
            let error = errno
            guard error == EXDEV else { return .failed(String(cString: strerror(error))) }
            if let failure = copyAcrossVolumes(from: old, to: new) { return .failed(failure) }
        }
        do {
            try FileManager.default.createSymbolicLink(atPath: old.path, withDestinationPath: new.lastPathComponent)
        } catch {
            // the data moved; only the link for other tools is missing
            AppLog.updates.error("Could not link \(old.path) to \(new.path): \(error.localizedDescription)")
        }
        return .moved
    }

    /// Copies into a temporary sibling first, so an interrupted copy never
    /// leaves a half-filled new folder that a later launch would trust.
    private func copyAcrossVolumes(from old: URL, to new: URL) -> String? {
        let staging = new.deletingLastPathComponent().appendingPathComponent(".\(new.lastPathComponent)-moving-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: old, to: staging)
            guard renamex_np(staging.path, new.path, UInt32(RENAME_EXCL)) == 0 else {
                let reason = String(cString: strerror(errno))
                try? FileManager.default.removeItem(at: staging)
                return reason
            }
            try FileManager.default.removeItem(at: old)
            return nil
        } catch {
            try? FileManager.default.removeItem(at: staging)
            return error.localizedDescription
        }
    }

    /// Account folders are kept in settings.json as absolute paths under the
    /// old folder; point them at the new one so they survive the link's removal.
    func rewriteSettings(in folder: URL) {
        let file = folder.appendingPathComponent("settings.json")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) else { return }
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys]
        guard let out = try? JSONSerialization.data(withJSONObject: rewritten(json), options: options),
              out != (try? JSONSerialization.data(withJSONObject: json, options: options)) else { return }
        do {
            try out.write(to: file, options: .atomic)
            AppLog.updates.info("Pointed settings.json at the renamed folders")
        } catch {
            AppLog.updates.error("Could not update settings.json: \(error.localizedDescription)")
        }
    }

    private func rewritten(_ value: Any) -> Any {
        switch value {
        case let string as String:
            return renamedPath(string)
        case let list as [Any]:
            return list.map(rewritten)
        case let object as [String: Any]:
            return Dictionary(object.map { (renamedPath($0.key), rewritten($0.value)) }, uniquingKeysWith: { first, _ in first })
        default:
            return value
        }
    }

    func renamedPath(_ string: String) -> String {
        for rename in Self.renames {
            for root in [home.path, "~"] {
                let old = "\(root)/\(rename.old)"
                let new = "\(root)/\(rename.new)"
                if string == old { return new }
                if string.hasPrefix(old + "/") { return new + string.dropFirst(old.count) }
            }
        }
        return string
    }

    /// True for anything at the path, a dangling link included.
    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private static func isLink(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }
}
