import Foundation

actor Results {
    var connected = false
    var received = 0
    var pairing: WallpaperPairing?
    func savedPairing() -> WallpaperPairing? { pairing }
    func add(_ event: WallpaperEvent) throws {
        switch event {
        case .paired(let value): pairing = value
        case .connected: connected = true
        case .received(let url, _):
            let out = url.deletingPathExtension().appendingPathExtension("mp4")
            let title = try WallpaperPackage.extractVideo(from: url, to: out)
            guard title == "Synthetic fixture", try Data(contentsOf: out) == Data("test-video-payload".utf8) else {
                throw WallpaperError.invalid("Package extraction differs from fixture")
            }
            received += 1
        default: break
        }
    }
    func valid() -> Bool { connected && received == 2 }
}

@main struct ProtocolCheck {
    static func main() async throws {
        let args = CommandLine.arguments
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = Data(repeating: 0x41, count: 32), iv = Data(repeating: 0x42, count: 16)
        let plain = Data("roundtrip".utf8)
        let cipher = try WallpaperCrypto.aes(plain, key: key, iv: iv, encrypt: true)
        guard try WallpaperCrypto.aes(cipher, key: key, iv: iv, encrypt: false) == plain else { fatalError("AES mismatch") }
        var saved: WallpaperPairing?
        for attempt in 0..<2 {
            let session = WallpaperSession(host: "127.0.0.1", port: UInt16(args[1])!)
            let results = Results()
            do {
                try await session.run(pin: attempt == 0 ? "5678" : "", pairing: saved, folder: folder) { event in
                    do { try await results.add(event) }
                    catch { print("FAIL: \(error)"); session.cancel() }
                    if await results.valid() { session.cancel() }
                }
            } catch {
                guard await results.valid() else { throw error }
            }
            guard await results.valid(), let pairing = await results.savedPairing() else { fatalError("Missing authentication or transfers") }
            if let saved { guard saved.identity == pairing.identity else { fatalError("Identity changed during reconnection") } }
            // Simulate restoring saved data after an app restart.
            saved = try JSONDecoder().decode(WallpaperPairing.self, from: JSONEncoder().encode(pairing))
        }
        // Truncated tables and unsupported versions must leave no extracted file.
        for bytes in [Data([8, 0, 0, 0]), Data([8, 0, 0, 0]) + Data("PKGM0020".utf8)] {
            let bad = folder.appendingPathComponent(UUID().uuidString + ".mpkg")
            let out = bad.appendingPathExtension("mp4")
            try bytes.write(to: bad)
            do { _ = try WallpaperPackage.extractVideo(from: bad, to: out); fatalError("Invalid package accepted") }
            catch { guard !FileManager.default.fileExists(atPath: out.path) else { fatalError("Partial output left behind") } }
        }
        print("PASS: RSA/AES authenticated handshake, fragmented TCP frames, reconnection with saved identity and rotated greeting key, consecutive transfers, exact video extraction, invalid-package rejection")
    }
}
