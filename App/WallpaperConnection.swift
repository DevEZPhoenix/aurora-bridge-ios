import SwiftUI
import AVFoundation

struct ReceivedPackage: Identifiable {
    let url: URL
    let title: String
    var id: URL { url }
}

@MainActor final class WallpaperConnection: ObservableObject {
    @Published var connected = false
    @Published var working = false
    @Published var status = "Sin conexión"
    @Published var progress: Double?
    @Published var packages: [ReceivedPackage] = []
    private var session: WallpaperSession?
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WallpaperPackages", isDirectory: true)

    init() { reloadPackages() }
    private func reloadPackages() {
        packages = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "mpkg" }.map { ReceivedPackage(url: $0, title: "Paquete de Wallpaper Engine") }
    }

    func connect(host raw: String, pin: String, library: Library) {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        guard parts.count == 4, bytes.count == 4, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 172 && (16...31).contains(bytes[1])),
              pin.count == 4, pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            status = "Escribe la IPv4 privada del PC y su PIN de cuatro dígitos."; return
        }
        disconnect()
        let id = UUID(); generation = id
        let active = WallpaperSession(host: host); session = active
        working = true; status = "Conectando con Wallpaper Engine…"
        task = Task {
            do {
                try await active.run(pin: pin, folder: folder) { [weak self] event in
                    await self?.handle(event, id: id, library: library)
                }
            } catch {
                if generation == id && !Task.isCancelled { status = error.localizedDescription }
            }
            if generation == id { connected = false; working = false; progress = nil; session = nil }
        }
    }

    private func handle(_ event: WallpaperEvent, id: UUID, library: Library) async {
        guard generation == id else { return }
        switch event {
        case .connected:
            connected = true; working = false
            status = "Conectado. Envía un fondo a Aurora iPhone desde Windows."
        case .progress(let title, let fraction): status = title; progress = fraction
        case .cancelled: progress = nil; status = "Windows canceló la transferencia."
        case .received(let url, let title):
            progress = nil; status = "Preparando el vídeo de \(title)…"
            reloadPackages()
            let video = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            do {
                let name = try await Task.detached { try WallpaperPackage.extractVideo(from: url, to: video) }.value
                defer { try? FileManager.default.removeItem(at: video) }
                let asset = AVURLAsset(url: video)
                guard try await asset.load(.isPlayable) else { throw WallpaperError.invalid("El vídeo recibido usa un códec que iOS no puede reproducir.") }
                try library.acceptTransferredVideo(video, title: name ?? title)
                try? FileManager.default.removeItem(at: url)
                reloadPackages()
                status = "\(name ?? title) guardado en Fondos."
            } catch { status = error.localizedDescription }
        }
    }

    func disconnect() {
        generation = UUID(); task?.cancel(); session?.cancel(); task = nil; session = nil
        connected = false; working = false; progress = nil; status = "Sin conexión"
    }
}

struct ConnectView: View {
    @ObservedObject var library: Library
    @ObservedObject var wallpaper: WallpaperConnection
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wallpaperEngineIP") private var host = ""
    @State private var pin = ""
    @State private var bridge = false
    @FocusState private var pinFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Abre Dispositivo → Conectar otro dispositivo en Wallpaper Engine de Windows.")
                    Text("Conecta el iPhone y el PC a la misma Wi-Fi. Introduce la IPv4 del PC y el PIN que aparece en Wallpaper Engine.")
                        .foregroundStyle(Theme.secondary)
                    Label("Wallpaper Engine · conexión directa", systemImage: "laptopcomputer").font(.headline)
                    TextField("IP del PC · 192.168.1.20", text: $host)
                        .keyboardType(.decimalPad).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(14).background(Theme.bar).clipShape(RoundedRectangle(cornerRadius: 5))
                        .disabled(wallpaper.working || wallpaper.connected)
                    VStack(spacing: 12) {
                        Text("PIN de Wallpaper Engine").foregroundStyle(Theme.secondary)
                        ZStack {
                            HStack(spacing: 12) {
                                ForEach(0..<4) { i in
                                    Text(i < pin.count ? String(Array(pin)[i]) : " ")
                                        .font(.system(size: 25, weight: .medium, design: .monospaced))
                                        .frame(width: 48, height: 56)
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.blue, lineWidth: 1))
                                }
                            }.allowsHitTesting(false)
                            TextField("", text: $pin).accessibilityLabel("PIN de Wallpaper Engine")
                                .keyboardType(.numberPad).textContentType(.oneTimeCode).focused($pinFocused)
                                .foregroundStyle(.clear).tint(.clear).opacity(0.025).frame(width: 240, height: 56)
                                .onChange(of: pin) { _, value in pin = String(value.filter { $0.isASCII && $0.isNumber }.prefix(4)) }
                        }.onTapGesture { pinFocused = true }
                    }.frame(maxWidth: .infinity)
                    if wallpaper.connected || wallpaper.working {
                        Button("Desconectar") { wallpaper.disconnect() }.buttonStyle(BlueButton(compact: true))
                    } else {
                        Button("Vincular con Wallpaper Engine") {
                            pinFocused = false
                            wallpaper.connect(host: host, pin: pin, library: library)
                            pin = ""
                        }.buttonStyle(BlueButton(compact: true)).disabled(pin.count != 4 || host.isEmpty)
                    }
                    Label(wallpaper.status, systemImage: wallpaper.connected ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(wallpaper.connected ? .green : Theme.secondary)
                    if let fraction = wallpaper.progress { ProgressView(value: fraction).tint(Theme.blue) }
                    if wallpaper.working { ProgressView() }
                    Text("Para escenas, selecciona Enviar a dispositivo móvil → Aurora iPhone → Alto rendimiento en Windows. El vídeo aparecerá en Fondos. Mantén Aurora abierta durante el envío.")
                        .foregroundStyle(Theme.secondary)
                    Text("Conexión experimental. Las escenas interactivas no se reproducen y esta app no aplica fondos al sistema iOS.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                    if !wallpaper.packages.isEmpty {
                        Text("Paquetes sin convertir").font(.headline)
                        ForEach(wallpaper.packages) { package in ShareLink(item: package.url) { Label(package.title, systemImage: "square.and.arrow.up") } }
                    }
                    Divider()
                    Button("Usar el puente de vídeos de Aurora") { bridge = true }
                        .disabled(wallpaper.connected || wallpaper.working)
                }.font(.system(size: 15)).padding(24)
            }.background(Theme.background).navigationTitle("Conectar con el PC").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { dismiss() } } }
        }.preferredColorScheme(.dark).tint(Theme.blue)
            .sheet(isPresented: $bridge) { BridgeConnectView(library: library) }
    }
}
