import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// Creates a short paired JPEG/MOV using public AVFoundation metadata APIs.
// Photos recognition and Lock Screen motion eligibility are separate decisions.
enum LivePhotoBuilder {
    struct Pair { let photo: URL; let movie: URL }

    static func still(video: URL, seconds: Double, to output: URL) async throws {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2532, height: 2532)
        let frame = try await generator.image(at: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        try writeJPEG(frame.image, to: output, identifier: nil)
    }

    private static func writeJPEG(_ image: CGImage, to output: URL, identifier: String?) throws {
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw WallpaperError.invalid("No se pudo crear la foto.")
        }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
        if let identifier { properties[kCGImagePropertyMakerAppleDictionary] = ["17": identifier] }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw WallpaperError.invalid("No se pudo guardar la foto.") }
    }

    static func build(video: URL, start: Double, directory: URL) async throws -> Pair {
        let asset = AVURLAsset(url: video)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration >= 0.6,
              let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw WallpaperError.invalid("El vídeo es demasiado corto o no contiene imagen.")
        }
        let seconds = min(3.0, duration)
        let beginning = max(0, min(start, duration - seconds))
        let startTime = CMTime(seconds: beginning, preferredTimescale: 600)
        let clipDuration = CMTime(seconds: seconds, preferredTimescale: 600)
        let midpoint = CMTimeAdd(startTime, CMTime(seconds: seconds / 2, preferredTimescale: 600))
        let size = try await track.load(.naturalSize)
        let preferred = try await track.load(.preferredTransform)
        let bounds = CGRect(origin: .zero, size: size).applying(preferred)
        guard bounds.width > 0, bounds.height > 0 else { throw WallpaperError.invalid("El tamaño del vídeo no es válido.") }
        let target = CGSize(width: 1170, height: 2532)
        let scale = max(target.width / bounds.width, target.height / bounds.height)
        let transform = preferred
            .concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: (target.width - bounds.width * scale) / 2,
                                            y: (target.height - bounds.height * scale) / 2))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.renderSize = target
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        composition.instructions = [instruction]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pair = Pair(photo: directory.appendingPathComponent("wallpaper.jpg"), movie: directory.appendingPathComponent("wallpaper.mov"))
        let identifier = UUID().uuidString
        let generator = AVAssetImageGenerator(asset: asset)
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: midpoint)
        try writeJPEG(frame.image, to: pair.photo, identifier: identifier)
        try await transcode(asset: asset, track: track, composition: composition, start: startTime,
                            duration: clipDuration, midpoint: midpoint, identifier: identifier, output: pair.movie)
        return pair
    }

    private static func transcode(asset: AVAsset, track: AVAssetTrack, composition: AVVideoComposition,
                                  start: CMTime, duration: CMTime, midpoint: CMTime,
                                  identifier: String, output: URL) async throws {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: start, duration: duration)
        let source = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        source.videoComposition = composition
        source.alwaysCopiesSampleData = false
        guard reader.canAdd(source) else { throw WallpaperError.invalid("No se puede leer este vídeo.") }
        reader.add(source)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let contentID = AVMutableMetadataItem()
        contentID.keySpace = .quickTimeMetadata
        contentID.key = "com.apple.quicktime.content.identifier" as NSString
        contentID.value = identifier as NSString
        contentID.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [contentID]
        let codec: AVVideoCodecType = AVAssetExportSession.allExportPresets().contains(AVAssetExportPresetHEVCHighestQuality) ? .hevc : .h264
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: Int(composition.renderSize.width), AVVideoHeightKey: Int(composition.renderSize.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoExpectedSourceFrameRateKey: 30,
                                              AVVideoProfileLevelKey: codec == .hevc ? "HEVC_Main_AutoLevel" as Any : AVVideoProfileLevelH264HighAutoLevel as Any]])
        input.expectsMediaDataInRealTime = false
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8]
        var format: CMFormatDescription?
        guard CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: kCFAllocatorDefault,
                metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [spec] as CFArray,
                formatDescriptionOut: &format) == noErr else { throw WallpaperError.invalid("No se pudieron crear los metadatos Live Photo.") }
        let metadata = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadata)
        guard writer.canAdd(input), writer.canAdd(metadata) else { throw WallpaperError.invalid("No se pudo configurar el vídeo Live Photo.") }
        writer.add(input); writer.add(metadata)
        guard writer.startWriting(), reader.startReading() else { throw writer.error ?? reader.error ?? WallpaperError.invalid("No se pudo iniciar la conversión.") }
        // Normalize output to start at time zero for maximum iOS wallpaper picker compatibility.
        let timeOffset = start
        let normalizedMidpoint = CMTimeSubtract(midpoint, timeOffset)
        let normalizedDuration = duration
        writer.startSession(atSourceTime: .zero)
        let marker = AVMutableMetadataItem()
        marker.keySpace = .quickTimeMetadata
        marker.key = "com.apple.quicktime.still-image-time" as NSString
        marker.value = NSNumber(value: Int8(0))
        marker.dataType = kCMMetadataBaseDataType_SInt8 as String
        guard adaptor.append(AVTimedMetadataGroup(items: [marker], timeRange: CMTimeRange(start: normalizedMidpoint, duration: CMTime(value: 1, timescale: 30)))) else {
            reader.cancelReading(); writer.cancelWriting()
            throw WallpaperError.invalid("No se pudo asociar el instante de la foto al vídeo.")
        }
        metadata.markAsFinished()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let queue = DispatchQueue(label: "aurora.livephoto.export")
            var finished = false
            input.requestMediaDataWhenReady(on: queue) {
                guard !finished else { return }
                while input.isReadyForMoreMediaData {
                    let appended: Bool? = autoreleasepool {
                        guard let sample = source.copyNextSampleBuffer() else { return nil }
                        // Remap sample timestamps to start at zero.
                        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                        let newPTS = CMTimeSubtract(pts, timeOffset)
                        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sample), presentationTimeStamp: newPTS, decodeTimeStamp: .invalid)
                        var remapped: CMSampleBuffer?
                        guard CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &remapped) == noErr, let output = remapped else {
                            return input.append(sample)
                        }
                        return input.append(output)
                    }
                    if appended == nil {
                        finished = true; input.markAsFinished()
                        if reader.status == .failed {
                            writer.cancelWriting(); continuation.resume(throwing: reader.error ?? WallpaperError.invalid("Falló la lectura del vídeo."))
                        } else {
                            writer.endSession(atSourceTime: normalizedDuration)
                            writer.finishWriting {
                                if writer.status == .completed { continuation.resume() }
                                else { continuation.resume(throwing: writer.error ?? WallpaperError.invalid("No se pudo terminar el vídeo.")) }
                            }
                        }
                        return
                    }
                    if appended == false {
                        finished = true; reader.cancelReading(); writer.cancelWriting()
                        continuation.resume(throwing: writer.error ?? WallpaperError.invalid("Falló la conversión del vídeo.")); return
                    }
                }
            }
        }
    }
}
