import Foundation
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers

enum WallpaperDecoder {
    enum Problem: LocalizedError {
        case type, damaged, size
        var errorDescription: String? {
            switch self {
            case .type: "Выберите одно изображение JPEG, HEIC или PNG."
            case .damaged: "Не удалось прочитать изображение. Проверьте файл."
            case .size: "Выберите файл до 64 МБ и 100 мегапикселей."
            }
        }
    }

    static func prepare(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard url.isFileURL, info.isRegularFile == true, let bytes = info.fileSize,
              (1...LocalWallpaper.maxBytes).contains(bytes) else { throw Problem.size }
        let inputOptions = [kCGImageSourceShouldCache:false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, inputOptions) else { throw Problem.damaged }
        return try prepare(source,bytes:bytes)
    }

    static func prepare(_ data: Data) throws -> Data {
        guard (1...LocalWallpaper.maxBytes).contains(data.count) else { throw Problem.size }
        let inputOptions = [kCGImageSourceShouldCache:false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData,inputOptions) else { throw Problem.damaged }
        return try prepare(source,bytes:data.count)
    }

    private static func prepare(_ source: CGImageSource, bytes: Int) throws -> Data {
        guard let uti = CGImageSourceGetType(source),
              [UTType.jpeg, .png, .heic, .heif].contains(where: { $0.identifier == (uti as String) }),
              CGImageSourceGetCount(source) == 1 else { throw Problem.type }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw Problem.damaged }
        guard LocalWallpaper.accepts(bytes:bytes,width:width,height:height) else { throw Problem.size }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:LocalWallpaper.maxSide
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
              CGImageSourceGetStatus(source) == .statusComplete
        else { throw Problem.damaged }
        let jpeg = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(jpeg as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Problem.damaged }
        let propertiesOut: [CFString:Any] = [kCGImageDestinationLossyCompressionQuality:0.89]
        CGImageDestinationAddImage(dest, image, propertiesOut as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Problem.damaged }
        return jpeg as Data
    }
}
#endif
