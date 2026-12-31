import CoreServices
import Foundation
import TuckCore

enum Scanner {
    static let types: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff"]

    /// Returns nil when the folder cannot be read, so a missing permission never looks like deleted files.
    static func scan(_ folder: String, onlyScreenshots: Bool, known: Set<String>) -> [Shot]? {
        let root = URL(fileURLWithPath: folder)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey, .fileSizeKey]
        let fm = FileManager.default
        guard (try? fm.contentsOfDirectory(atPath: folder)) != nil,
              let e = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var out: [Shot] = []
        let maxDepth = onlyScreenshots ? 1 : 3
        for case let u as URL in e {
            if e.level >= maxDepth { e.skipDescendants() }
            guard types.contains(u.pathExtension.lowercased()),
                  let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, (v.fileSize ?? 0) > 0 else { continue }
            var st = stat()
            guard stat(u.path, &st) == 0 else { continue }
            let id = "\(st.st_ino)-\(st.st_birthtimespec.tv_sec)"
            // A shot Tuck already knows stays, even after a rename removes the usual name.
            guard !onlyScreenshots || known.contains(id) || isScreenshot(u) else { continue }
            let born = v.creationDate ?? Date(timeIntervalSince1970: Double(st.st_birthtimespec.tv_sec))
            out.append(Shot(id: id, path: u.path, date: born, folder: folder))
        }
        return out
    }

    /// macOS marks its own screenshots, and the mark survives renaming.
    static func isScreenshot(_ u: URL) -> Bool {
        getxattr(u.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
            || Naming.isDefaultName(u.deletingPathExtension().lastPathComponent)
    }
}

/// Wakes only when macOS reports a change in one of the folders.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init(_ folders: [String], onChange: @escaping () -> Void) {
        self.onChange = onChange
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, me, _, _, _, _ in
            Unmanaged<FolderWatcher>.fromOpaque(me!).takeUnretainedValue().onChange()
        }, &ctx, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.15, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        if let stream { FSEventStreamSetDispatchQueue(stream, .main); FSEventStreamStart(stream) }
    }

    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}
