import Foundation
import AVFoundation
import ImageIO
import CoreVideo

@main struct LivePhotoCheck {
    static func fixture(_ url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 240, AVVideoHeightKey: 320])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: 240, kCVPixelBufferHeightKey as String: 320])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error! }
        writer.startSession(atSourceTime: .zero)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            var index = 0; var done = false
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "fixture")) {
                guard !done else { return }
                while input.isReadyForMoreMediaData && index < 120 {
                    var buffer: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool!, &buffer)
                    guard let buffer else { fatalError("fixture buffer unavailable") }
                    CVPixelBufferLockBaseAddress(buffer, [])
                    let pixels = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
                    let stride = CVPixelBufferGetBytesPerRow(buffer)
                    for y in 0..<320 { for x in 0..<240 {
                        let offset = y * stride + x * 4
                        pixels[offset] = 255; pixels[offset+1] = UInt8((x + index) % 256)
                        pixels[offset+2] = UInt8(y % 256); pixels[offset+3] = UInt8(index * 2)
                    } }
                    CVPixelBufferUnlockBaseAddress(buffer, [])
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 30)) else { fatalError("fixture append failed") }
                    index += 1
                }
                if index == 120 {
                    done = true; input.markAsFinished()
                    writer.finishWriting {
                        if writer.status == .completed { continuation.resume() }
                        else { continuation.resume(throwing: writer.error!) }
                    }
                }
            }
        }
    }
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let video = folder.appendingPathComponent("fixture.mov")
        try await fixture(video)
        let pair = try await LivePhotoBuilder.build(video: video, start: 0.5, directory: folder.appendingPathComponent("pair"))
        let asset = AVURLAsset(url: pair.movie)
        guard try await asset.load(.isPlayable), abs(try await asset.load(.duration).seconds - 3) < 0.1 else { fatalError("Invalid Live Photo video") }
        let metadata = try await asset.load(.metadata)
        guard let item = metadata.first(where: { $0.key as? String == "com.apple.quicktime.content.identifier" }),
              let identifier = try await item.load(.stringValue) else { fatalError("Missing content identifier") }
        let image = CGImageSourceCreateWithURL(pair.photo as CFURL, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil)! as NSDictionary
        let maker = properties[kCGImagePropertyMakerAppleDictionary] as? NSDictionary
        guard maker?["17"] as? String == identifier else { fatalError("Photo/movie identifiers do not match") }
        guard let timedTrack = try await asset.loadTracks(withMediaType: .metadata).first else { fatalError("Missing still-image metadata track") }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: timedTrack, outputSettings: nil)
        reader.add(output)
        let adaptor = AVAssetReaderOutputMetadataAdaptor(assetReaderTrackOutput: output)
        guard reader.startReading(), let group = adaptor.nextTimedMetadataGroup(),
              group.items.contains(where: { $0.key as? String == "com.apple.quicktime.still-image-time" }),
              abs(group.timeRange.start.seconds - 1.5) < 0.1 else { fatalError("Invalid still-image time") }
        try await LivePhotoBuilder.still(video: video, seconds: 0.5, to: folder.appendingPathComponent("still.jpg"))
        print("PASS: playable 3-second portrait video, matching JPEG/MOV identifiers, midpoint metadata, still photo export")
    }
}
