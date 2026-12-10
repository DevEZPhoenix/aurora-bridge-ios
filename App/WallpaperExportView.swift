import SwiftUI
import Photos
import AVFoundation

@MainActor final class WallpaperExporter: ObservableObject {
    @Published var busy = false
    @Published var message: String?
    @Published var saved = false

    func save(_ video: URL, start: Double, live: Bool) async {
        busy = true; saved = false; message = nil
        defer { busy = false }
        let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard permission == .authorized || permission == .limited else {
            message = "Permite añadir fotos para guardar el fondo. Puedes cambiarlo en Ajustes → Apps → Aurora Bridge → Fotos."; return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if live {
                let pair = try await LivePhotoBuilder.build(video: video, start: start, directory: folder)
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: pair.photo, options: nil)
                    request.addResource(with: .pairedVideo, fileURL: pair.movie, options: nil)
                }
                message = "Live Photo guardada. Ve a Ajustes → Fondo de pantalla → Añadir nuevo fondo → Live Photo. Elige la recién creada. Si iOS no permite movimiento, usa la opción Foto fija."
            } else {
                let photo = folder.appendingPathComponent("wallpaper.jpg")
                try await LivePhotoBuilder.still(video: video, seconds: start, to: photo)
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: photo, options: nil)
                }
                message = "Foto guardada. Ve a Ajustes → Fondo de pantalla → Añadir nuevo fondo → Fotos y elige la recién creada."
            }
            saved = true
        } catch { message = "No se pudo preparar el fondo: " + error.localizedDescription }
    }
}

struct WallpaperExportView: View {
    let video: LocalVideo
    @Environment(\.dismiss) private var dismiss
    @StateObject private var exporter = WallpaperExporter()
    @State private var duration = 0.0
    @State private var start = 0.0
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(video.name).font(.title3.bold())
                    Text("Guarda una foto o un fragmento de hasta 3 segundos como Live Photo. Después elige el fondo en Ajustes del iPhone.")
                    if duration > 3 {
                        Text("Inicio del fragmento: \(start, specifier: "%.1f") s")
                        Slider(value: $start, in: 0...(duration - 3), step: 0.1).disabled(exporter.busy)
                    }
                    Button("Guardar Live Photo") { Task { await exporter.save(video.url, start: start, live: true) } }
                        .buttonStyle(BlueButton(compact: true)).disabled(exporter.busy || duration < 0.6)
                    Text("Se recorta al centro en formato vertical. La animación funciona en la pantalla bloqueada solo si iOS considera la Live Photo compatible; no es un fondo en bucle permanente.")
                        .font(.footnote).foregroundStyle(Theme.secondary)
                    Button("Guardar foto fija") { Task { await exporter.save(video.url, start: start, live: false) } }
                        .buttonStyle(BlueButton(compact: true)).disabled(exporter.busy || duration <= 0)
                    if exporter.busy { ProgressView("Preparando fondo… Mantén la app abierta.") }
                    if let message = exporter.message {
                        Label(message, systemImage: exporter.saved ? "checkmark.circle.fill" : "exclamationmark.triangle")
                            .foregroundStyle(exporter.saved ? Color.green : Color.orange)
                    }
                    Link("Ver los pasos de Apple", destination: URL(string: "https://support.apple.com/es-mx/120734")!)
                }.padding(24)
            }.background(Theme.background).navigationTitle("Preparar fondo").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cerrar") { dismiss() }.disabled(exporter.busy) }
        }.preferredColorScheme(.dark).tint(Theme.blue).interactiveDismissDisabled(exporter.busy)
            .task {
                do {
                    let value = try await AVURLAsset(url: video.url).load(.duration).seconds
                    if value.isFinite { duration = value }
                } catch { exporter.message = error.localizedDescription }
            }
    }
}
