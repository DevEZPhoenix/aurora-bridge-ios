import SwiftUI
import AVKit
import Photos
import UniformTypeIdentifiers

@main
struct WallpaperEngineApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct RemoteVideo: Decodable, Identifiable {
    let id: String
    let name: String
    let size: Int64
    let ext: String
}

struct LocalVideo: Identifiable {
    let url: URL
    let name: String
    var id: String { url.lastPathComponent }
}

struct BridgeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class Library: ObservableObject {
    @Published var remote: [RemoteVideo] = []
    @Published var local: [LocalVideo] = []
    @Published var busy = false
    @Published var message: String?
    @Published var connectedName: String?
    @Published var playlist: [String] = UserDefaults.standard.stringArray(forKey: "playlist") ?? []
    private var names: [String: String] = UserDefaults.standard.dictionary(forKey: "videoNames") as? [String: String] ?? [:]
    private let limit: Int64 = 1_073_741_824
    private var connection: (URL, String)?
    private let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Videos", isDirectory: true)

    init() { refresh() }

    @discardableResult
    func acceptTransferredVideo(_ url: URL, title: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(UUID().uuidString + ".mp4")
        try FileManager.default.copyItem(at: url, to: destination)
        names[destination.lastPathComponent] = title
        UserDefaults.standard.set(names, forKey: "videoNames")
        refresh()
        return destination
    }

    func saveLivePhoto(from videoURL: URL, title: String) async throws {
        let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard permission == .authorized || permission == .limited else {
            throw BridgeError(message: "Permite acceso a Fotos en Ajustes → Apps → Wallpaper Engine para fondos automáticos.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pair = try await LivePhotoBuilder.build(video: videoURL, start: 0, directory: folder)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let photoOpts = PHAssetResourceCreationOptions()
            photoOpts.uniformTypeIdentifier = UTType.jpeg.identifier
            let videoOpts = PHAssetResourceCreationOptions()
            videoOpts.uniformTypeIdentifier = UTType.quickTimeMovie.identifier
            request.addResource(with: .photo, fileURL: pair.photo, options: photoOpts)
            request.addResource(with: .pairedVideo, fileURL: pair.movie, options: videoOpts)
        }
    }

    func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            local = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { ["mp4", "mov", "m4v"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }.map {
                    LocalVideo(url: $0, name: names[$0.lastPathComponent] ?? "Vídeo importado")
                }
        } catch { message = error.localizedDescription }
    }

    private func endpoint(_ address: String) throws -> URL {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw.contains("://") ? raw : "http://" + raw),
              url.scheme == "http", let host = url.host,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            throw BridgeError(message: "Escribe la dirección local del puente, por ejemplo http://192.168.1.20:8765")
        }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        let ipv4 = parts.count == 4 && parts.allSatisfy { (0...255).contains($0) }
        let isPrivate = ipv4 && (parts[0] == 10 || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16...31).contains(parts[1])))
        guard isPrivate else { throw BridgeError(message: "Usa la IPv4 privada de tu PC (192.168.x.x, 10.x.x o 172.16–31.x.x).") }
        return url
    }

    private func request(_ url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 120
        return request
    }

    private func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw BridgeError(message: status == 401 ? "Código del puente incorrecto." : "El puente respondió con error \(status).")
        }
    }

    func pair(address: String, pin: String, name: String) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let base = try endpoint(address)
            var req = URLRequest(url: base.appendingPathComponent("pair"))
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(["pin": pin])
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 { throw BridgeError(message: "Demasiados intentos. Espera un minuto.") }
            if status == 410 { throw BridgeError(message: "El PIN caducó. Reinicia el puente en Windows.") }
            if status == 401 { throw BridgeError(message: "PIN incorrecto. Revisa los cuatro dígitos del puente de Windows.") }
            try check(response)
            let result = try JSONDecoder().decode([String: String].self, from: data)
            guard let token = result["token"] else { throw BridgeError(message: "Respuesta de emparejamiento no válida.") }
            await connect(address: address, token: token)
            guard connection != nil else { return false }
            connectedName = name
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func reload() async {
        guard let (base, token) = connection else { return }
        let name = connectedName
        await connect(address: base.absoluteString, token: token)
        if connection != nil { connectedName = name }
    }

    func disconnect() { connection = nil; connectedName = nil; remote = [] }

    var playlistVideos: [LocalVideo] { playlist.compactMap { id in local.first { $0.id == id } } }

    func togglePlaylist(_ video: LocalVideo) {
        if playlist.contains(video.id) { playlist.removeAll { $0 == video.id } }
        else { playlist.append(video.id) }
        savePlaylist()
    }

    func savePlaylist() { UserDefaults.standard.set(playlist, forKey: "playlist") }

    func removeVideo(_ video: LocalVideo) {
        do {
            try FileManager.default.removeItem(at: video.url)
            names.removeValue(forKey: video.id)
            UserDefaults.standard.set(names, forKey: "videoNames")
            playlist.removeAll { $0 == video.id }
            savePlaylist()
            refresh()
        } catch { message = error.localizedDescription }
    }

    func connect(address: String, token: String) async {
        busy = true
        remote = []
        connection = nil
        connectedName = nil
        defer { busy = false }
        do {
            let base = try endpoint(address)
            let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !secret.isEmpty else { throw BridgeError(message: "Introduce el código que muestra el puente.") }
            let (data, response) = try await URLSession.shared.data(for: request(base.appendingPathComponent("library"), token: secret))
            try check(response)
            let videos = try JSONDecoder().decode([RemoteVideo].self, from: data)
            guard videos.allSatisfy({ $0.id.count == 64 && $0.id.allSatisfy { "0123456789abcdef".contains($0) }
                && ["mp4", "mov", "m4v"].contains($0.ext) && $0.size >= 0 && $0.size <= limit }) else {
                throw BridgeError(message: "El catálogo del puente contiene datos no válidos.")
            }
            remote = videos
            connection = (base, secret)
            if remote.isEmpty { message = "Conectado. No hay vídeos MP4, MOV o M4V en la carpeta compartida." }
        } catch { message = error.localizedDescription }
    }

    func download(_ item: RemoteVideo) async {
        guard let (base, token) = connection else { return }
        busy = true
        defer { busy = false }
        do {
            let (temp, response) = try await URLSession.shared.download(for:
                request(base.appendingPathComponent("video").appendingPathComponent(item.id), token: token))
            defer { try? FileManager.default.removeItem(at: temp) }
            try check(response)
            let size = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard Int64(size) == item.size, Int64(size) <= limit else {
                throw BridgeError(message: "La transferencia no coincide con el archivo anunciado. Actualiza el catálogo.")
            }
            let dest = directory.appendingPathComponent(item.id + "." + item.ext)
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.moveItem(at: temp, to: dest)
            names[dest.lastPathComponent] = item.name
            UserDefaults.standard.set(names, forKey: "videoNames")
            refresh()
            do {
                try await saveLivePhoto(from: dest, title: item.name)
                message = "\(item.name) guardado como Live Photo. Aplícalo en Ajustes → Fondo de pantalla."
                if let url = URL(string: "App-Prefs:root=Wallpaper") { await UIApplication.shared.open(url) }
            } catch {
                message = "Vídeo guardado. \(error.localizedDescription)"
            }
        } catch { message = error.localizedDescription }
    }

    func importFile(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let ext = url.pathExtension.lowercased()
            guard ["mp4", "mov", "m4v"].contains(ext),
                  Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= limit else {
                throw BridgeError(message: "Importa un MP4, MOV o M4V de hasta 1 GB.")
            }
            let dest = directory.appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: url, to: dest)
            let videoTitle = url.deletingPathExtension().lastPathComponent
            names[dest.lastPathComponent] = videoTitle
            UserDefaults.standard.set(names, forKey: "videoNames")
            refresh()
            let savedDest = dest
            Task {
                do {
                    try await self.saveLivePhoto(from: savedDest, title: videoTitle)
                    self.message = "\(videoTitle) guardado como Live Photo. Aplícalo en Ajustes → Fondo de pantalla."
                    if let url = URL(string: "App-Prefs:root=Wallpaper") { await UIApplication.shared.open(url) }
                } catch {
                    self.message = "Vídeo importado. \(error.localizedDescription)"
                }
            }
        } catch { message = error.localizedDescription }
    }

    func delete(_ offsets: IndexSet) {
        for offset in offsets {
            do { try FileManager.default.removeItem(at: local[offset].url) }
            catch { message = error.localizedDescription }
        }
        refresh()
    }
}

