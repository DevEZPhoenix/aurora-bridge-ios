import SwiftUI
import AVKit

@MainActor
final class PlaybackController: ObservableObject {
    let player = AVPlayer()
    @Published var title = "Vista previa"
    @Published var error: String?
    @Published var currentIndex = 0
    private var videos: [LocalVideo] = []
    private var index = 0
    private var observer: NSObjectProtocol?
    private var generation = UUID()

    func start(_ videos: [LocalVideo]) async {
        self.videos = videos
        index = 0
        player.isMuted = true
        await load()
    }

    func next() async {
        guard !videos.isEmpty else { return }
        index = (index + 1) % videos.count
        await load()
    }

    private func load() async {
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        guard !videos.isEmpty else { return }
        let ticket = UUID()
        generation = ticket
        error = nil
        let video = videos[index]
        currentIndex = index
        title = video.name
        do {
            let asset = AVURLAsset(url: video.url)
            guard try await asset.load(.isPlayable) else { throw BridgeError(message: "Este vídeo utiliza un códec no compatible.") }
            guard !Task.isCancelled, generation == ticket else { return }
            let item = AVPlayerItem(asset: asset)
            player.replaceCurrentItem(with: item)
            observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.next() }
            }
            player.play()
        } catch { self.error = error.localizedDescription }
    }

    func stop() {
        generation = UUID()
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
    }
}

struct PlayerView: View {
    let videos: [LocalVideo]
    @StateObject private var playback = PlaybackController()
    @State private var exporting = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let error = playback.error { Text(error).padding() }
                else { VideoPlayer(player: playback.player) }
                Button("Preparar fondo para el iPhone") { playback.player.pause(); exporting = true }
                    .buttonStyle(BlueButton(compact: true)).padding(.horizontal, 16).padding(.top, 10)
                if videos.count > 1 {
                    Button { Task { await playback.next() } } label: { Label("Siguiente vídeo", systemImage: "forward.end.fill") }
                        .padding(.horizontal, 20).padding(.bottom, 10)
                }
            }.background(.black).navigationTitle(playback.title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { ShareLink(item: videos[min(playback.currentIndex, videos.count - 1)].url) { Image(systemName: "square.and.arrow.up") } }
                }
        }.preferredColorScheme(.dark).tint(Theme.blue)
            .sheet(isPresented: $exporting) { WallpaperExportView(video: videos[min(playback.currentIndex, videos.count - 1)]) }
            .task { await playback.start(videos) }.onDisappear { playback.stop() }
    }
}
