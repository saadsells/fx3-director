import AppKit

struct FrameStats: CustomStringConvertible {
    var mean = 0.0, p5 = 0, p50 = 0, p95 = 0, clipped = 0.0, crushed = 0.0, r = 0.0, g = 0.0, b = 0.0
    init?(_ img: CGImage) {
        let w = 192, h = 108
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let buf = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var hist = [Int](repeating: 0, count: 256); let n = Double(w * h)
        for i in 0..<(w * h) {
            let R = Double(buf[i * 4]), G = Double(buf[i * 4 + 1]), B = Double(buf[i * 4 + 2])
            r += R; g += G; b += B
            hist[min(255, Int(0.2126 * R + 0.7152 * G + 0.0722 * B))] += 1
        }
        r /= n; g /= n; b /= n; mean = 0.2126 * r + 0.7152 * g + 0.0722 * b
        func pct(_ q: Double) -> Int { var a = 0; for i in 0..<256 { a += hist[i]; if Double(a) >= q * n { return i } }; return 255 }
        p5 = pct(0.05); p50 = pct(0.5); p95 = pct(0.95)
        clipped = Double(hist[250...].reduce(0, +)) / n * 100; crushed = Double(hist[...4].reduce(0, +)) / n * 100
    }
    var description: String {
        String(format: "luma 0-255: mean %.0f, 5th %d, median %d, 95th %d; clipped %.1f%%, crushed %.1f%%; average RGB %.0f/%.0f/%.0f", mean, p5, p50, p95, clipped, crushed, r, g, b)
    }
}

enum Claude {
    static func jpeg(_ img: CGImage, width: CGFloat = 1280) -> Data? {
        let k = min(1, width / CGFloat(img.width)), w = Int(CGFloat(img.width) * k), h = Int(CGFloat(img.height) * k)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) }
    }

    static var binary: String? {
        let h = NSHomeDirectory()
        return ["\(h)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(h)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// One question to Claude through the Claude Code login on this Mac, answered as JSON in the given shape.
    static func ask<T: Decodable>(_ type: T.Type, system: String, text: String, images: [CGImage] = [], schema: String,
                                  model: String, effort: String) async throws -> T {
        guard let bin = binary else { throw CameraError("Claude Code isn't installed on this Mac.") }
        var content: [[String: Any]] = images.compactMap { jpeg($0) }.map {
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": $0.base64EncodedString()]]
        }
        content.append(["type": "text", "text": text])
        let line = try JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": content]]) + Data("\n".utf8)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: bin)
        // No tools, plugins or saved history: it can only look and answer.
        p.arguments = ["-p", "--model", model, "--effort", effort, "--input-format", "stream-json", "--output-format", "stream-json",
                       "--verbose", "--json-schema", schema, "--tools", "", "--safe-mode", "--strict-mcp-config",
                       "--no-session-persistence", "--system-prompt", system]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["CLAUDECODE"] = nil
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        let i = Pipe(), o = Pipe()
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice

        let out: Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                DispatchQueue.global().async {
                    do { try p.run() } catch { return c.resume(throwing: error) }
                    let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
                    DispatchQueue.global().asyncAfter(deadline: .now() + 150, execute: kill)
                    DispatchQueue.global().async { try? i.fileHandleForWriting.write(contentsOf: line); try? i.fileHandleForWriting.close() }
                    let d = o.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit(); kill.cancel()
                    c.resume(returning: d)
                }
            }
        } onCancel: { if p.isRunning { p.terminate() } }
        try Task.checkCancellation()

        for l in out.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let j = try? JSONSerialization.jsonObject(with: Data(l)) as? [String: Any], j["type"] as? String == "result" else { continue }
            if let s = j["structured_output"] { return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: s)) }
            throw CameraError("Claude couldn't answer: \((j["result"] as? String)?.prefix(200) ?? "no details given")")
        }
        throw CameraError("Claude didn't answer. Open Terminal, run claude, and check you're signed in.")
    }
}
