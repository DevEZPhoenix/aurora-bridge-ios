import SwiftUI
import AVKit
import Photos
import UniformTypeIdentifiers

enum Theme {
    static let background = Color(red: 0.065, green: 0.065, blue: 0.065)
    static let bar = Color(red: 0.105, green: 0.105, blue: 0.125)
    static let blue = Color(red: 0.08, green: 0.62, blue: 0.86)
    static let secondary = Color(white: 0.70)
}

struct BlueButton: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 15 : 22, weight: .semibold))
            .tracking(compact ? 0.5 : 1.2)
            .foregroundStyle(.white).frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 13 : 30)
            .background(Theme.blue.opacity(configuration.isPressed ? 0.65 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct Playback: Identifiable {
    let id = UUID()
    let videos: [LocalVideo]
}

struct ContentView: View {
    @StateObject private var library = Library()
    @StateObject private var wallpaper = WallpaperConnection()
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 2
    @State private var importing = false
    @State private var connecting = false
    @State private var information = false
    @State private var playback: Playback?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Aurora Bridge").font(.system(size: 25, weight: .bold))
                Spacer()
                if tab == 0 { Text("\(library.local.count + wallpaper.packages.count)").foregroundStyle(Theme.secondary) }
            }.padding(.horizontal, 20).frame(height: 66).background(Theme.bar)
            Button { connecting = true } label: {
                HStack(spacing: 8) {
                    Circle().fill(wallpaper.connected || library.connectedName != nil ? Color.green : Color.gray).frame(width: 7, height: 7)
                    Text(wallpaper.connected ? "Conectado a Wallpaper Engine" : (library.connectedName.map { "Conectado a \($0)" } ?? "Sin conexión"))
                        .font(.system(size: 14))
                }.foregroundStyle(Color(white: 0.85)).frame(maxWidth: .infinity).frame(height: 38)
                    .background(Color(white: 0.20))
            }.buttonStyle(.plain)
            if let fraction = wallpaper.progress {
                VStack(spacing: 4) {
                    Text(wallpaper.status).font(.caption).lineLimit(2)
                    ProgressView(value: fraction).tint(Theme.blue)
                }.padding(10).background(Theme.bar)
            }
            Group {
                switch tab {
                case 0: wallpapers
                case 1: playlist
                default: addScreen
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 0) {
                tabButton("Fondos", icon: "photo.on.rectangle", value: 0)
                tabButton("Playlist", icon: "text.line.first.and.arrowtriangle.forward", value: 1)
                tabButton("Añadir", icon: "plus", value: 2)
            }.padding(.top, 12).padding(.bottom, 8).background(Theme.bar)
        }.background(Theme.background).preferredColorScheme(.dark).tint(Theme.blue)
            .safeAreaInset(edge: .bottom, spacing: 0) { Theme.bar.frame(height: 0) }
            .fullScreenCover(isPresented: $connecting) { ConnectView(library: library, wallpaper: wallpaper) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { wallpaper.suspend() }
                if phase == .active { wallpaper.resume(library: library) }
            }
            .onChange(of: wallpaper.receiptCount) { _, _ in tab = 0 }
            .task {
                await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                await wallpaper.restoreReceived(library: library)
                if !wallpaper.packages.isEmpty { tab = 0 }
                wallpaper.resume(library: library)
            }
            .sheet(isPresented: $information) { informationView }
            .sheet(item: $playback) { PlayerView(videos: $0.videos) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.movie]) { result in
                switch result {
                case .success(let url): library.importFile(url); tab = 0
                case .failure(let error): library.message = error.localizedDescription
                }
            }
            .alert("Aurora Bridge", isPresented: Binding(get: { library.message != nil && !connecting }, set: { if !$0 { library.message = nil } })) {
                Button("Aceptar") { library.message = nil }
            } message: { Text(library.message ?? "") }
            .onAppear {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--show-connect") { connecting = true }
                #endif
            }
    }

    private func tabButton(_ title: String, icon: String, value: Int) -> some View {
        Button { tab = value } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 25, weight: .regular)).frame(height: 28)
                Text(title).font(.system(size: 13, weight: tab == value ? .semibold : .regular))
            }.foregroundStyle(tab == value ? Theme.blue : Theme.secondary).frame(maxWidth: .infinity)
        }.buttonStyle(.plain)
    }

    private var addScreen: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    Button("Vincular con el PC") { connecting = true }.buttonStyle(BlueButton())
                    Text("Vincula Wallpaper Engine de Windows con su PIN y recibe vídeos por Wi-Fi.")
                        .font(.system(size: 16)).foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center).padding(.top, 12)
                    Button("Importar archivo") { importing = true }.buttonStyle(BlueButton()).padding(.top, 30)
                    Text("Elige un vídeo de Archivos y añádelo a tu colección para reproducirlo en la app.")
                        .font(.system(size: 16)).foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center).padding(.top, 12)
                    Button { information = true } label: {
                        Text("Información de Workshop").font(.system(size: 15, weight: .semibold)).tracking(0.8)
                            .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 19)
                            .background(Color(white: 0.38)).clipShape(RoundedRectangle(cornerRadius: 5))
                    }.padding(.top, 42)
                    Spacer(minLength: 28)
                }.padding(.horizontal, 32).frame(minHeight: geometry.size.height)
            }
        }
    }

    private var wallpapers: some View {
        ScrollView {
            if library.local.isEmpty && wallpaper.packages.isEmpty {
                emptyState("Aún no tienes fondos", icon: "photo.on.rectangle.angled", description: "Importa un vídeo o vincula tu PC para comenzar.")
                Button("Añadir un vídeo") { tab = 2 }.buttonStyle(BlueButton(compact: true)).padding(.horizontal, 40)
            } else {
                ForEach(wallpaper.packages) { package in
                    VStack(alignment: .leading, spacing: 12) {
                        Label(package.title, systemImage: "shippingbox.fill").font(.headline)
                        Text(package.record.message ?? "Fondo recibido; revisando el formato…")
                            .font(.subheadline).foregroundStyle(Theme.secondary)
                        Text("En el PC: clic derecho en este fondo → Enviar a dispositivo móvil → Aurora iPhone → Alto rendimiento. Equilibrada y Calidad alta envían una escena que iOS no puede reproducir.")
                            .font(.subheadline)
                        HStack {
                            ShareLink(item: package.url) { Label("Compartir", systemImage: "square.and.arrow.up") }
                            Spacer()
                            Button("Revisar") { Task { await wallpaper.importPackage(package.url, title: package.title, library: library) } }
                                .disabled(wallpaper.importing)
                            Button(role: .destructive) { wallpaper.removePackage(package) } label: { Image(systemName: "trash") }
                                .accessibilityLabel("Eliminar paquete " + package.title)
                        }
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.bar).clipShape(RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 16).padding(.top, 14)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(library.local) { video in
                        Button { playback = Playback(videos: [video]) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                VideoThumbnail(url: video.url).frame(height: 180).clipped()
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "play.circle.fill").font(.title2).padding(9)
                                    }
                                Text(video.name).font(.subheadline).lineLimit(2).padding(.horizontal, 8).padding(.bottom, 10)
                            }.foregroundStyle(.white).background(Theme.bar).clipShape(RoundedRectangle(cornerRadius: 7))
                        }.buttonStyle(.plain).contextMenu {
                            Button("Aplicar como fondo", systemImage: "photo.on.rectangle") {
                                Task {
                                    do {
                                        try await library.saveLivePhoto(from: video.url, title: video.name)
                                        library.message = "\(video.name) guardado como Live Photo. Elige la Live Photo recién creada."
                                        if let url = URL(string: "App-Prefs:root=Wallpaper") { await UIApplication.shared.open(url) }
                                    } catch { library.message = error.localizedDescription }
                                }
                            }
                            Button(library.playlist.contains(video.id) ? "Quitar de Playlist" : "Añadir a Playlist", systemImage: "text.badge.plus") { library.togglePlaylist(video) }
                            ShareLink(item: video.url)
                            Button("Eliminar", systemImage: "trash", role: .destructive) { library.removeVideo(video) }
                        }
                    }
                }.padding(16)
                Text("Mantén pulsado un vídeo para añadirlo a Playlist o eliminarlo.")
                    .font(.caption).foregroundStyle(Theme.secondary).padding()
            }
        }
    }

    private var playlist: some View {
        VStack(spacing: 0) {
            if library.local.isEmpty {
                emptyState("Tu playlist empieza aquí", icon: "text.line.first.and.arrowtriangle.forward", description: "Primero importa vídeos en la pestaña Añadir.")
                Spacer()
            } else {
                Text("Selecciona los vídeos en el orden en que quieres reproducirlos.")
                    .font(.subheadline).foregroundStyle(Theme.secondary).padding(20)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(library.local) { video in
                            Button { library.togglePlaylist(video) } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: library.playlist.contains(video.id) ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(Theme.blue).font(.title2)
                                    Text(video.name).foregroundStyle(.white).lineLimit(2)
                                    Spacer()
                                    if let index = library.playlist.firstIndex(of: video.id) {
                                        Text("\(index + 1)").foregroundStyle(Theme.secondary)
                                    }
                                }.padding(18)
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                Button("Reproducir playlist (\(library.playlistVideos.count))") {
                    playback = Playback(videos: library.playlistVideos)
                }.buttonStyle(BlueButton(compact: true)).disabled(library.playlistVideos.isEmpty)
                    .opacity(library.playlistVideos.isEmpty ? 0.4 : 1).padding(20)
            }
        }
    }

    private func emptyState(_ title: String, icon: String, description: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 48)).foregroundStyle(Theme.blue)
            Text(title).font(.title3.bold())
            Text(description).multilineTextAlignment(.center).foregroundStyle(Theme.secondary)
        }.padding(.horizontal, 32).padding(.top, 75).padding(.bottom, 30)
    }

    private var informationView: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Label("Tus vídeos, desde el PC", systemImage: "desktopcomputer").font(.title2.bold())
                    Text("El puente puede compartir vídeos MP4, MOV y M4V de una carpeta que tú elijas, incluidos vídeos compatibles de tu biblioteca local.")
                    Text("La conexión directa experimental usa el PIN de Wallpaper Engine. Envía escenas con Alto rendimiento para recibir un vídeo prerenderizado. Las escenas interactivas y los fondos web no se reproducen en esta versión.")
                    Text("Al recibir un fondo, Aurora crea automáticamente una Live Photo y la guarda en Fotos. Después se abre Ajustes → Fondo de pantalla para que la apliques. También puedes mantener pulsado un fondo y elegir «Aplicar como fondo». iOS no permite fondos animados continuos; la Live Photo se anima brevemente al despertar la pantalla de bloqueo.")
                    Text("Aurora Bridge 0.5 · Proyecto independiente").font(.footnote).foregroundStyle(Theme.secondary)
                }.padding(24)
            }.background(Theme.background).navigationTitle("Información").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Cerrar") { information = false } }
        }.preferredColorScheme(.dark)
    }
}

struct VideoThumbnail: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.16)
                if let image { Image(uiImage: image).resizable().scaledToFill().frame(width: geometry.size.width, height: geometry.size.height).clipped() }
                else { Image(systemName: "film").font(.largeTitle).foregroundStyle(Theme.secondary) }
            }
        }.task(id: url) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 600)
            if let result = try? await generator.image(at: .zero), !Task.isCancelled { image = UIImage(cgImage: result.image) }
        }
    }
}
