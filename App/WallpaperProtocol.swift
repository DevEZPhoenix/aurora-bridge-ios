import Foundation
import Network
import Security
import CommonCrypto

// Independent implementation of the observed v4 mobile wire format.
// Requires a PIN issued by the user's Wallpaper Engine desktop application.
enum WallpaperError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let text) = self { return text }; return nil }
}

enum WallpaperCrypto {
    static func random(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else {
            throw WallpaperError.invalid("No se pudo crear una sesión segura.")
        }
        return Data(bytes)
    }

    private static func der(_ tag: UInt8, _ value: Data) -> Data {
        var length = Data()
        if value.count < 128 { length.append(UInt8(value.count)) }
        else {
            var n = value.count; var bytes: [UInt8] = []
            while n > 0 { bytes.insert(UInt8(n & 255), at: 0); n >>= 8 }
            length.append(0x80 | UInt8(bytes.count)); length.append(contentsOf: bytes)
        }
        return Data([tag]) + length + value
    }

    static func publicKey(exponent: Data, modulus: Data) throws -> SecKey {
        func integer(_ input: Data) -> Data {
            var value = Data(input.drop(while: { $0 == 0 }))
            if value.isEmpty { value = Data([0]) }
            if value.first! & 0x80 != 0 { value.insert(0, at: 0) }
            return der(0x02, value)
        }
        guard (128...512).contains(modulus.count), (1...8).contains(exponent.count) else {
            throw WallpaperError.invalid("La clave del PC no es compatible.")
        }
        let data = der(0x30, integer(modulus) + integer(exponent))
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(data as CFData, attributes as CFDictionary, &error) else {
            throw WallpaperError.invalid("No se pudo leer la clave del PC.")
        }
        return key
    }

    static func rsa(_ data: Data, key: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let result = SecKeyCreateEncryptedData(key, .rsaEncryptionOAEPSHA1, data as CFData, &error) else {
            throw WallpaperError.invalid("No se pudo cifrar el emparejamiento.")
        }
        return result as Data
    }

    static func aes(_ input: Data, key: Data, iv: Data, encrypt: Bool) throws -> Data {
        guard key.count == 32, iv.count == 16 else { throw WallpaperError.invalid("Sesión inválida.") }
        var output = [UInt8](repeating: 0, count: input.count + kCCBlockSizeAES128)
        let capacity = output.count
        var written = 0
        let status = key.withUnsafeBytes { k in iv.withUnsafeBytes { v in input.withUnsafeBytes { i in
            CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionPKCS7Padding), k.baseAddress, key.count, v.baseAddress,
                    i.baseAddress, input.count, &output, capacity, &written)
        } } }
        guard status == kCCSuccess else { throw WallpaperError.invalid("El PC envió datos que no se pudieron descifrar.") }
        return Data(output.prefix(written))
    }
}

final class WallpaperWire: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "aurora.wallpaper.network")
    init(host: String, port: UInt16 = 7889) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    }
    func close() { connection.cancel() }

    func open() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                var pending: CheckedContinuation<Void, Error>? = continuation
                let timer = DispatchWorkItem { self.connection.cancel() }
                self.connection.stateUpdateHandler = { state in
                    guard let resume = pending else { return }
                    switch state {
                    case .ready: pending = nil; timer.cancel(); resume.resume()
                    case .failed(let error): pending = nil; timer.cancel(); resume.resume(throwing: error)
                    case .cancelled: pending = nil; timer.cancel(); resume.resume(throwing: WallpaperError.invalid("No se pudo conectar. Comprueba la IP y el permiso de red local."))
                    default: break
                    }
                }
                self.queue.asyncAfter(deadline: .now() + 15, execute: timer)
                self.connection.start(queue: self.queue)
            }
        }
    }

    func send(_ data: Data) async throws {
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func exact(_ count: Int, timeout: Double = 30) async throws -> Data {
        var result = Data()
        while result.count < count {
            try Task.checkCancellation()
            let needed = count - result.count
            let chunk: Data = try await withCheckedThrowingContinuation { continuation in
                let timer = DispatchWorkItem { self.connection.cancel() }
                queue.asyncAfter(deadline: .now() + timeout, execute: timer)
                connection.receive(minimumIncompleteLength: 1, maximumLength: needed) { data, _, _, error in
                    timer.cancel()
                    if let data, !data.isEmpty { continuation.resume(returning: data) }
                    else { continuation.resume(throwing: error ?? WallpaperError.invalid("Se cerró la conexión con el PC.")) }
                }
            }
            result.append(chunk)
        }
        return result
    }

    func frame(limit: Int = 4096) async throws -> Data {
        let header = try await exact(4)
        let count = header.enumerated().reduce(0) { $0 | (Int($1.element) << ($1.offset * 8)) }
        guard count > 0, count <= limit else { throw WallpaperError.invalid("El PC anunció un paquete no válido.") }
        return try await exact(count)
    }

    func sendFrame(_ data: Data) async throws {
        var size = UInt32(data.count).littleEndian
        let header = withUnsafeBytes(of: &size) { Data($0) }
        try await send(header + data)
    }
}

enum WallpaperEvent: Sendable {
    case paired(WallpaperPairing)
    case connected
    case progress(String, Double)
    case received(URL, String)
    case cancelled
}

struct WallpaperPairing: Codable, Sendable {
    let identity: String
    let exponent: Data
    let modulus: Data
    let pin: String
}

final class WallpaperSession: @unchecked Sendable {
    let wire: WallpaperWire
    init(host: String, port: UInt16 = 7889) { wire = WallpaperWire(host: host, port: port) }
    func cancel() { wire.close() }

    func run(pin: String, pairing: WallpaperPairing? = nil, folder: URL, event: @escaping @Sendable (WallpaperEvent) async -> Void) async throws {
        defer { wire.close() }
        try await wire.open()
        let exponent = try await wire.frame()
        let modulus = try await wire.frame()
        let publicKey = try WallpaperCrypto.publicKey(exponent: exponent, modulus: modulus)
        let iv = try WallpaperCrypto.random(16), key = try WallpaperCrypto.random(32)
        let identity = pairing?.identity ?? UUID().uuidString.lowercased()
        let trustedKey = try pairing.map { try WallpaperCrypto.publicKey(exponent: $0.exponent, modulus: $0.modulus) } ?? publicKey
        // The greeting key identifies this connection. A paired session wraps its
        // AES material with the key trusted during the PIN-authorized first session.
        try await wire.sendFrame(WallpaperCrypto.rsa(Data(identity.utf8), key: publicKey))
        for value in [iv, key] {
            try await wire.sendFrame(WallpaperCrypto.rsa(value, key: trustedKey))
        }
        let request: [String: Any] = ["pin": pairing?.pin ?? pin, "name": "Aurora iPhone", "deviceUserName": "Aurora iPhone",
            "displayWidth": 1170, "displayHeight": 2532, "version": 4, "mpkgVersion": "PKGM0020", "appVersion": "0.4.0"]
        try await wire.sendFrame(WallpaperCrypto.aes(JSONSerialization.data(withJSONObject: request), key: key, iv: iv, encrypt: true))
        func message() async throws -> [String: Any] {
            let data = try await wire.frame()
            let plain = try WallpaperCrypto.aes(data, key: key, iv: iv, encrypt: false)
            guard let json = try JSONSerialization.jsonObject(with: plain) as? [String: Any] else {
                throw WallpaperError.invalid("Respuesta del PC no válida.")
            }
            return json
        }
        let response = try await message()
        guard response["status"] as? String == "AuthOK" else {
            throw WallpaperError.invalid("Wallpaper Engine rechazó el PIN. Abre Dispositivo → Conectar otro dispositivo y usa el PIN nuevo.")
        }
        await event(.paired(pairing ?? WallpaperPairing(identity: identity, exponent: exponent, modulus: modulus, pin: pin)))
        await event(.connected)
        let heartbeat = Task {
            do {
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                    try await wire.send(Data("heartbeat\n".utf8))
                }
            } catch { wire.close() }
        }
        defer { heartbeat.cancel() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var output: FileHandle?
        var temporary: URL?
        var destination: URL?
        var remaining: Int64 = 0, total: Int64 = 0
        var title = "Fondo recibido"
        defer {
            try? output?.close()
            if let temporary { try? FileManager.default.removeItem(at: temporary) }
        }
        while !Task.isCancelled {
            let command = try await message()
            switch command["command"] as? String {
            case "heartbeat": break
            case "beginUpload":
                title = String((command["title"] as? String ?? "Fondo recibido").prefix(200))
                await event(.progress("Preparando \(title)…", 0))
            case "transmissionStart":
                guard output == nil, let name = command["file"] as? String,
                      let size = command["size"] as? NSNumber,
                      size.int64Value > 0, size.int64Value <= 1_073_741_824,
                      !name.isEmpty, name.utf8.count < 200,
                      !name.contains("/"), !name.contains("\\"), !name.contains(":"), !name.contains("\0"),
                      (name as NSString).pathExtension.lowercased() == "mpkg" else {
                    throw WallpaperError.invalid("El envío supera 1 GB o tiene un nombre no compatible.")
                }
                total = size.int64Value; remaining = total
                title = String((command["title"] as? String ?? title).prefix(200))
                let id = UUID().uuidString
                temporary = folder.appendingPathComponent(id + ".partial")
                destination = folder.appendingPathComponent(id + ".mpkg")
                guard FileManager.default.createFile(atPath: temporary!.path, contents: nil) else {
                    throw WallpaperError.invalid("No se pudo reservar espacio para el fondo.")
                }
                output = try FileHandle(forWritingTo: temporary!)
            case "transmissionContinue":
                guard let handle = output, let advertised = command["size"] as? NSNumber, advertised.int64Value > 0 else {
                    throw WallpaperError.invalid("Llegó un fragmento fuera de una transferencia.")
                }
                let encrypted = try await wire.frame(limit: 8 * 1024 * 1024)
                let data = try WallpaperCrypto.aes(encrypted, key: key, iv: iv, encrypt: false)
                guard !data.isEmpty, Int64(data.count) <= remaining else { throw WallpaperError.invalid("La transferencia tiene un tamaño incorrecto.") }
                try handle.write(contentsOf: data)
                remaining -= Int64(data.count)
                await event(.progress(title, Double(total - remaining) / Double(total)))
                if remaining == 0 {
                    try handle.close(); output = nil
                    try FileManager.default.moveItem(at: temporary!, to: destination!)
                    temporary = nil
                    await event(.received(destination!, title))
                }
            case "transmissionCancel":
                try output?.close(); output = nil
                if let temporary { try? FileManager.default.removeItem(at: temporary) }
                temporary = nil; destination = nil; remaining = 0
                await event(.cancelled)
            default: throw WallpaperError.invalid("El PC usa un comando que esta versión todavía no admite.")
            }
        }
    }
}
