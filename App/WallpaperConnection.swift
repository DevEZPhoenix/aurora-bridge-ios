import SwiftUI
import AVFoundation

struct PackageRecord: Codable {
    var title: String
    var message: String?
}
struct ReceivedPackage: Identifiable {
    let url: URL
    let record: PackageRecord
    var id: String { url.lastPathComponent }
    var title: String { record.title }
}

@MainActor final class WallpaperConnection: ObservableObject {
    @Published var connected = false
    @Published var working = false
    @Published var status = "Sin conexión"
    @Published var progress: Double?
    @Published var packages: [ReceivedPackage] = []
    @Published var receiptCount = 0
    @Published var savedHost: String?
    @Published var importing = false
    private var session: WallpaperSession?
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var currentHost = ""
    private var didRecover = false
    private var importQueue: [(URL, String)] = []
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 5
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("WallpaperPackages", isDirectory: true)

    init() {
        let host = UserDefaults.standard.string(forKey: "wallpaperEngineIP") ?? ""
        if PairingStore.read(host) != nil { savedHost = host }
        cleanupPartials()
        reloadPackages()
    }
    private func cleanupPartials() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "partial" {
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func recordURL(_ url: URL) -> URL { url.appendingPathExtension("json") }
    private func record(_ url: URL) -> PackageRecord {
        if let data = try? Data(contentsOf: recordURL(url)), let value = try? JSONDecoder().decode(PackageRecord.self, from: data) { return value }
        return PackageRecord(title: "Fondo recibido", message: nil)
    }
    private func persist(_ record: PackageRecord, for url: URL) {
        do { try JSONEncoder().encode(record).write(to: recordURL(url), options: .atomic) }
        catch { status = "El paquete se conserva, pero no se pudo guardar su descripción." }
        reloadPackages()
    }
    private func reloadPackages() {
        packages = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "mpkg" }.map { ReceivedPackage(url: $0, record: record($0)) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func restoreReceived(library: Library) async {
        guard !didRecover else { return }; didRecover = true
        // Recover packages left by 0.3, including files previously hidden from Fondos.
        for package in packages where package.record.message == nil {
            await importPackage(package.url, title: package.title, library: library)
        }
    }

    func connect(host raw: String, pin: String, library: Library) {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let bytes = parts.compactMap { UInt8($0) }
        let saved = pin.isEmpty ? PairingStore.read(host) : nil
        guard parts.count == 4, bytes.count == 4, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 172 && (16...31).contains(bytes[1])),
              saved != nil || (pin.count == 4 && pin.allSatisfy({ $0.isASCII && $0.isNumber })) else {
            status = "Escribe la IPv4 privada del PC y su PIN, o reconecta un equipo guardado."; return
        }
        suspend()
        let id = UUID(); generation = id; currentHost = host
        UserDefaults.standard.set(host, forKey: "wallpaperEngineIP")
        UserDefaults.standard.set(true, forKey: "wallpaperAutoReconnect")
        let active = WallpaperSession(host: host); session = active
        working = true; status = saved == nil ? "Vinculando con Wallpaper Engine…" : "Reconectando con tu PC…"
        task = Task { [weak self] in
            do {
                try await active.run(pin: pin, pairing: saved, folder: self?.folder ?? folder) { [weak self] event in
                    await self?.handle(event, id: id, host: host, library: library)
                }
            } catch {
                guard let self, generation == id, !Task.isCancelled else { return }
                status = error.localizedDescription
                if saved != nil, reconnectAttempts < maxReconnectAttempts {
                    reconnectAttempts += 1
                    let delay = UInt64(min(2.0 * pow(2.0, Double(reconnectAttempts - 1)), 30.0) * 1_000_000_000)
                    status = "Reconectando en unos segundos… (intento \(reconnectAttempts))"
                    try? await Task.sleep(nanoseconds: delay)
                    if generation == id, !Task.isCancelled {
                        connect(host: host, pin: "", library: library)
                    }
                    return
                }
            }
            if let self, generation == id { connected = false; working = false; progress = nil; session = nil }
        }
    }

    private func handle(_ event: WallpaperEvent, id: UUID, host: String, library: Library) async {
        guard generation == id else { return }
        switch event {
        case .paired(let pairing):
            do { try PairingStore.save(pairing, host: host); savedHost = host }
            catch { library.message = error.localizedDescription }
        case .connected:
            connected = true; working = false; reconnectAttempts = 0
            status = "Conectado. Para escenas, envía con Alto rendimiento desde Windows."
        case .progress(let title, let fraction): status = title; progress = fraction
        case .cancelled: progress = nil; status = "Windows canceló la transferencia."
        case .received(let url, let title):
            progress = nil
            persist(PackageRecord(title: title, message: nil), for: url)
            receiptCount += 1
            await importPackage(url, title: title, library: library)
        }
    }

    func importPackage(_ url: URL, title: String, library: Library) async {
        if importing {
            importQueue.append((url, title))
            return
        }
        importing = true
        defer { importing = false }
        await doImport(url, title: title, library: library)
        while !importQueue.isEmpty {
            let (nextURL, nextTitle) = importQueue.removeFirst()
            await doImport(nextURL, title: nextTitle, library: library)
        }
    }
    private func doImport(_ url: URL, title: String, library: Library) async {
        status = "Revisando \(title)…"
        let video = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: video) }
        do {
            let name = try await Task.detached { try WallpaperPackage.extractVideo(from: url, to: video) }.value
            let asset = AVURLAsset(url: video)
            guard try await asset.load(.isPlayable) else { throw WallpaperError.invalid("El vídeo recibido usa un códec que iOS no puede reproducir.") }
            let savedURL = try library.acceptTransferredVideo(video, title: name ?? title)
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: recordURL(url))
            reloadPackages()
            status = "Creando Live Photo de \(name ?? title)…"
            do {
                try await library.saveLivePhoto(from: savedURL, title: name ?? title)
                status = "\(name ?? title) guardado como Live Photo."
                if let settingsURL = URL(string: "App-Prefs:root=Wallpaper") {
                    await UIApplication.shared.open(settingsURL)
                }
            } catch {
                status = "\(name ?? title) listo en Fondos. \(error.localizedDescription)"
            }
        } catch {
            persist(PackageRecord(title: title, message: error.localizedDescription), for: url)
            status = "Fondo recibido. En Fondos encontrarás su estado y los pasos para usarlo."
        }
    }

    func removePackage(_ package: ReceivedPackage) {
        do {
            try FileManager.default.removeItem(at: package.url)
            try? FileManager.default.removeItem(at: recordURL(package.url))
            reloadPackages()
        } catch { status = error.localizedDescription }
    }
    func resume(library: Library) {
        guard !connected, !working, UserDefaults.standard.bool(forKey: "wallpaperAutoReconnect"), let host = savedHost else { return }
        connect(host: host, pin: "", library: library)
    }
    func suspend() {
        generation = UUID(); task?.cancel(); session?.cancel(); task = nil; session = nil
        connected = false; working = false; progress = nil
    }
    func disconnect() {
        UserDefaults.standard.set(false, forKey: "wallpaperAutoReconnect")
        suspend(); status = "Desconectado. El equipo sigue guardado."
    }
    func forget() {
        disconnect()
        do {
            if let savedHost { try PairingStore.remove(savedHost) }
            savedHost = nil; status = "Equipo olvidado en este iPhone."
        } catch { status = error.localizedDescription }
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
                    Text("La primera vez, abre Dispositivo → Conectar otro dispositivo en Wallpaper Engine de Windows. Después podrás reconectar sin PIN.")
                    Text("Conecta el iPhone y el PC a la misma Wi-Fi. Introduce la IPv4 del PC y el PIN que aparece en Wallpaper Engine.")
                        .foregroundStyle(Theme.secondary)
                    Label("Wallpaper Engine · conexión directa", systemImage: "laptopcomputer").font(.headline)
                    TextField("IP del PC · 192.168.1.20", text: $host)
                        .keyboardType(.decimalPad).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(14).background(Theme.bar).clipShape(RoundedRectangle(cornerRadius: 5))
                        .disabled(wallpaper.working || wallpaper.connected)
                    if wallpaper.savedHost == host && !wallpaper.connected && !wallpaper.working {
                        Button("Reconectar con el equipo guardado") { wallpaper.connect(host: host, pin: "", library: library) }.buttonStyle(BlueButton(compact: true))
                    }
                    VStack(spacing: 12) {
                        Text("PIN para vincular por primera vez").foregroundStyle(Theme.secondary)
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
                    if wallpaper.receiptCount > 0 || !wallpaper.packages.isEmpty {
                        Button("Ver fondos recibidos") { dismiss() }.buttonStyle(BlueButton(compact: true))
                    }
                    if wallpaper.savedHost != nil { Button("Olvidar este PC", role: .destructive) { wallpaper.forget() } }
                    Text("Para escenas, selecciona Enviar a dispositivo móvil → Aurora iPhone → Alto rendimiento en Windows. El vídeo aparecerá en Fondos. Mantén Aurora abierta durante el envío.")
                        .foregroundStyle(Theme.secondary)
                    Text("Los vídeos se pueden preparar como foto o Live Photo para elegirlos en Ajustes → Fondo de pantalla. Las escenas interactivas necesitan reenviarse como vídeo.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                    if !wallpaper.packages.isEmpty {
                        Text("Escenas recibidas · pendientes de vídeo").font(.headline)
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
