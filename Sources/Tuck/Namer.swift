import CryptoKit
import Foundation
import Observation
import TuckCore

struct ModelFile { let name, url, sha: String; let bytes: Int64 }

enum Model {
    private static let base = "https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/1abed04b6fe71314d8c446a1371c03d7c332266d/"
    static let main = ModelFile(name: "LFM2.5-VL-450M-Q4_0.gguf", url: base + "LFM2.5-VL-450M-Q4_0.gguf",
                                sha: "6d2757dd0f0b98aea7dc90477bb5b3a0df1089be85ef92943f8cecb05121ccbf", bytes: 219_311_264)
    static let vision = ModelFile(name: "mmproj-LFM2.5-VL-450m-Q8_0.gguf", url: base + "mmproj-LFM2.5-VL-450m-Q8_0.gguf",
                                  sha: "ebfc428baa37efad8bae93864f914b2634a09009f91ad59f974fe1a1565d8561", bytes: 102_815_168)
    static let files = [main, vision]
    static func path(_ f: ModelFile) -> URL { Env.models.appending(path: f.name) }

    static var installed: Bool {
        files.allSatisfy { ((try? FileManager.default.attributesOfItem(atPath: path($0).path))?[.size] as? Int64) == $0.bytes }
    }
}

/// Downloads the model once, checks it is the exact file expected, and only then puts it in place.
@MainActor @Observable final class ModelStore: NSObject {
    static let shared = ModelStore()
    var installed = Model.installed
    var progress: Double?
    var problem: String?
    @ObservationIgnored var onInstalled: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    func download() {
        guard task == nil else { return }
        problem = nil; progress = 0
        task = Task {
            do {
                let total = Double(Model.files.reduce(0) { $0 + $1.bytes })
                var before = 0.0
                for f in Model.files {
                    try await fetch(f) { [weak self] n in Task { @MainActor in if self?.progress != nil { self?.progress = (before + Double(n)) / total } } }
                    before += Double(f.bytes)
                }
                installed = Model.installed
                onInstalled?()
            } catch is CancellationError {
            } catch {
                if (error as? URLError)?.code != .cancelled { problem = error.localizedDescription }
            }
            progress = nil; task = nil
        }
    }

    func cancel() { task?.cancel() }

    private struct Mismatch: LocalizedError { var errorDescription: String? { "The download was damaged. Please try again." } }

    private func fetch(_ f: ModelFile, report: @escaping @Sendable (Int64) -> Void) async throws {
        let dest = Model.path(f)
        if (try? FileManager.default.attributesOfItem(atPath: dest.path))?[.size] as? Int64 == f.bytes { return }
        let watcher = Watcher(report)
        let (tmp, response) = try await URLSession.shared.download(from: URL(string: f.url)!, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let ok = try await Task.detached { try Self.sha(tmp) == f.sha }.value
        guard ok else { throw Mismatch() }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    nonisolated static func sha(_ url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hash = SHA256()
        while let d = try h.read(upToCount: 4 << 20), !d.isEmpty { hash.update(data: d) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let report: @Sendable (Int64) -> Void
        private var seen: NSKeyValueObservation?
        init(_ report: @escaping @Sendable (Int64) -> Void) { self.report = report }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            seen = task.observe(\.countOfBytesReceived) { [report] t, _ in report(t.countOfBytesReceived) }
        }
    }
}

/// Runs the model only while there is something to name, then frees its memory.
actor Namer {
    static let shared = Namer()
    private var process: Process?
    private var lifeline: Pipe?
    private var port = 0
    private let key = UUID().uuidString
    private var idle: Task<Void, Never>?

    static var runner: URL? {
        let u = ProcessInfo.processInfo.environment["TUCK_RUNNER"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.bundleURL.appending(path: "Contents/Helpers/llama/llama-server")
        return FileManager.default.isExecutableFile(atPath: u.path) ? u : nil
    }

    static let prompt = """
    Describe this screenshot in one short phrase of 4 to 8 words, like a search result title. \
    Mention the app or website and the main message, error or heading. Reply with only the phrase.
    """

    func name(_ url: URL, reading: Images.Reading) async -> String? {
        guard Model.installed, let image = Images.load(url, maxPixels: 768), let jpeg = Images.jpeg(image), await start() else { return nil }
        idle?.cancel()
        defer { idle = Task { try? await Task.sleep(for: .seconds(20)); if !Task.isCancelled { self.stop() } } }

        let text = reading.text.split(separator: "\n").filter { $0.count > 2 }.joined(separator: " | ").prefix(900)
        let ask = Self.prompt + (text.isEmpty ? "" : "\n\nText found in it: \(text)")
        let body: [String: Any] = [
            "messages": [["role": "user", "content": [
                ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + jpeg.base64EncodedString()]],
                ["type": "text", "text": ask],
            ]]],
            "max_tokens": 28, "temperature": 0.1,
        ]
        var r = request("v1/chat/completions", timeout: 30)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (d, _) = try? await URLSession.shared.data(for: r),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let m = (j["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
              let raw = m["content"] as? String else { return nil }
        return Naming.clean(raw)
    }

    private func request(_ path: String, timeout: Double) -> URLRequest {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(path)")!, timeoutInterval: timeout)
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return r
    }

    private func start() async -> Bool {
        if process?.isRunning == true { return true }
        stop()
        guard let runner = Self.runner else { return false }
        port = Int.random(in: 49200...64000)
        let p = Process(), pipe = Pipe()
        // The shell waits on our pipe, so the model also stops if Tuck crashes.
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "\"$0\" \"$@\" & m=$!; cat >/dev/null; kill $m", runner.path,
                       "-m", Model.path(Model.main).path, "--mmproj", Model.path(Model.vision).path,
                       "--host", "127.0.0.1", "--port", "\(port)", "-c", "4096", "-np", "1", "-ngl", "99", "--no-webui", "--jinja"]
        var env = ProcessInfo.processInfo.environment
        env["LLAMA_API_KEY"] = key
        p.environment = env
        p.standardInput = pipe; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.qualityOfService = .utility
        guard (try? p.run()) != nil else { return false }
        process = p; lifeline = pipe
        for _ in 0..<200 {
            if let (_, r) = try? await URLSession.shared.data(for: request("health", timeout: 1)), (r as? HTTPURLResponse)?.statusCode == 200 { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        stop()
        return false
    }

    func stop() {
        try? lifeline?.fileHandleForWriting.close()
        lifeline = nil; process = nil
    }
}
