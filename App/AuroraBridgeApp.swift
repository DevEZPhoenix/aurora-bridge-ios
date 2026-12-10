import SwiftUI
import AVKit
import UniformTypeIdentifiers

@main
struct AuroraBridgeApp: App {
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
    private let limit: Int64 = 1_073_741_824
    private var connection: (URL, String)?
    private let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Videos", isDirectory: true)

    init() { refresh() }

    func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            local = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { ["mp4", "mov", "m4v"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }.map { LocalVideo(url: $0) }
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

    func connect(address: String, token: String) async {
        busy = true
        remote = []
        connection = nil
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
            refresh()
            message = "Vídeo guardado. Ábrelo en la pestaña Mi biblioteca."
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
            refresh()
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

struct ContentView: View {
    @StateObject private var library = Library()
    @AppStorage("bridgeAddress") private var address = ""
    @State private var token = ""
    @State private var importing = false
    @State private var selected: LocalVideo?

    var body: some View {
        TabView {
            NavigationStack {
                Form {
                    Section("Conectar con Windows") {
                        TextField("http://192.168.1.20:8765", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Código del puente", text: $token)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Conectar / actualizar") { Task { await library.connect(address: address, token: token) } }
                            .disabled(library.busy)
                    }
                    Section("Vídeos del PC") {
                        if library.busy { ProgressView("Procesando…") }
                        ForEach(library.remote) { item in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.name).lineLimit(2)
                                    Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button { Task { await library.download(item) } } label: {
                                    Image(systemName: "arrow.down.circle.fill").font(.title2)
                                }.disabled(library.busy).accessibilityLabel("Descargar " + item.name)
                            }
                        }
                    }
                    Section {
                        Text("Comparte vídeos desde tu PC usando el puente incluido. Ambos dispositivos deben estar en la misma red Wi-Fi privada.")
                    }
                }.navigationTitle("Aurora Bridge")
            }.tabItem { Label("Mi PC", systemImage: "desktopcomputer") }
            NavigationStack {
                List {
                    if library.local.isEmpty {
                        ContentUnavailableView("Tu biblioteca está vacía", systemImage: "film", description: Text("Descarga un vídeo del PC o impórtalo desde Archivos."))
                    }
                    ForEach(Array(library.local.enumerated()), id: \.element.id) { index, item in
                        Button { selected = item } label: { Label("Vídeo \(index + 1)", systemImage: "play.rectangle") }
                    }.onDelete(perform: library.delete)
                }.navigationTitle("Mi biblioteca")
                    .toolbar { Button("Importar") { importing = true } }
            }.tabItem { Label("Mi biblioteca", systemImage: "film.stack") }
            NavigationStack {
                Form {
                    Section("Prototipo 0.1") {
                        Text("Transferencia local y reproducción de vídeos dentro de esta app. No establece fondos de pantalla de iOS.")
                        Text("Proyecto independiente, sin afiliación con Wallpaper Engine o Steam. No usa el emparejamiento oficial ni interpreta escenas de Workshop.")
                    }
                    Section("Formatos") {
                        Text("MP4, MOV y M4V con un códec compatible con el iPhone. Recomendado: H.264 o HEVC. Máximo 1 GB por archivo.")
                    }
                }.navigationTitle("Acerca de")
            }.tabItem { Label("Información", systemImage: "info.circle") }
        }.tint(.indigo)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.movie]) { result in
                switch result {
                case .success(let url): library.importFile(url)
                case .failure(let error): library.message = error.localizedDescription
                }
            }
            .sheet(item: $selected) { item in PlayerView(url: item.url) }
            .alert("Aurora Bridge", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
                Button("Aceptar") { library.message = nil }
            } message: { Text(library.message ?? "") }
    }
}

struct PlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack {
                if let error { Text(error).padding() }
                else { VideoPlayer(player: player) }
            }.background(.black)
                .navigationTitle("Vista previa").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { ShareLink(item: url) { Image(systemName: "square.and.arrow.up") } }
                }
        }.task {
            do {
                let asset = AVURLAsset(url: url)
                guard try await asset.load(.isPlayable) else { throw BridgeError(message: "Este códec no es compatible con el iPhone.") }
                guard !Task.isCancelled else { return }
                let queue = AVQueuePlayer()
                queue.isMuted = true
                looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(asset: asset))
                player = queue
                queue.play()
            } catch { self.error = error.localizedDescription }
        }.onDisappear { player?.pause(); looper = nil; player = nil }
    }
}
