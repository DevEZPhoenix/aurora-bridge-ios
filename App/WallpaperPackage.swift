import Foundation

enum WallpaperPackage {
    struct Entry { let name: String; let offset: UInt64; let size: UInt64 }

    // PKGM0014 is the uncompressed package produced by the desktop video exporter.
    // Extract only the project's selected video to an app-generated filename.
    static func extractVideo(from package: URL, to destination: URL) throws -> String? {
        let input = try FileHandle(forReadingFrom: package)
        defer { try? input.close() }
        let length = try input.seekToEnd()
        guard length <= 1_073_741_824 else { throw WallpaperError.invalid("Paquete demasiado grande.") }
        try input.seek(toOffset: 0)
        func read(_ n: Int) throws -> Data {
            guard n >= 0, n <= 1_048_576, let bytes = try input.read(upToCount: n), bytes.count == n else {
                throw WallpaperError.invalid("El paquete está incompleto.")
            }
            return bytes
        }
        func number() throws -> UInt64 {
            try read(4).enumerated().reduce(UInt64(0)) { $0 | (UInt64($1.element) << ($1.offset * 8)) }
        }
        func string(max: UInt64) throws -> String {
            let count = try number()
            guard count > 0, count <= max, let value = String(data: try read(Int(count)), encoding: .utf8) else {
                throw WallpaperError.invalid("La tabla del paquete no es válida.")
            }
            return value
        }
        let version = try string(max: 16)
        guard version == "PKGM0014" || version == "PKGM0020" else {
            throw WallpaperError.invalid("Este formato de escena no se reproduce todavía. Reenvíalo usando Alto rendimiento en Windows.")
        }
        let count = try number()
        guard count > 0, count <= 4096 else { throw WallpaperError.invalid("La tabla del paquete no es válida.") }
        var entries: [Entry] = []
        var names = Set<String>()
        for _ in 0..<count {
            let name = try string(max: 1024)
            guard names.insert(name).inserted else { throw WallpaperError.invalid("El paquete contiene entradas duplicadas.") }
            entries.append(Entry(name: name, offset: try number(), size: try number()))
        }
        let base = try input.offset()
        guard base <= length, entries.allSatisfy({ $0.offset <= length - base && $0.size <= length - base - $0.offset }) else {
            throw WallpaperError.invalid("El paquete declara archivos fuera de sus límites.")
        }
        guard let project = entries.first(where: { $0.name == "project.json" }), project.size <= 1_048_576 else {
            throw WallpaperError.invalid("No se encontró la información del fondo.")
        }
        try input.seek(toOffset: base + project.offset)
        guard let metadata = try JSONSerialization.jsonObject(with: read(Int(project.size))) as? [String: Any],
              let name = metadata["file"] as? String,
              ["mp4", "m4v", "mov"].contains((name as NSString).pathExtension.lowercased()),
              let video = entries.first(where: { $0.name == name }), video.size > 0 else {
            throw WallpaperError.invalid("Fondo recibido, pero no contiene un vídeo compatible. Reenvíalo con Alto rendimiento en Windows.")
        }
        guard !FileManager.default.fileExists(atPath: destination.path),
              FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw WallpaperError.invalid("No se pudo guardar el vídeo.")
        }
        let output = try FileHandle(forWritingTo: destination)
        var completed = false
        defer { try? output.close(); if !completed { try? FileManager.default.removeItem(at: destination) } }
        try input.seek(toOffset: base + video.offset)
        var remaining = video.size
        while remaining > 0 {
            let block = try read(Int(min(remaining, 1_048_576)))
            try output.write(contentsOf: block)
            remaining -= UInt64(block.count)
        }
        try output.close(); completed = true
        return (metadata["title"] as? String).map { String($0.prefix(200)) }
    }
}
