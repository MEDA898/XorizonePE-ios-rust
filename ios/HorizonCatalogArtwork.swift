import SwiftUI
import UIKit
import ImageIO

struct HorizonArtworkSource: Hashable {
    let url: URL
    let icon: Bool

    /// Only asset paths published by the official Horizon Pages workflow,
    /// scoped to the same project in the signature-verified index.
    static func verifiedProject(id: String, icon: String?, screenshots: [String]?) -> [Self] {
        func allowed(_ raw: String, icon: Bool) -> Self? {
            guard raw.utf8.count <= 350, let c=URLComponents(string:raw),
                  c.scheme == "https", c.host == "horizon-rust.github.io", c.port == nil,
                  c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
                  c.path == c.percentEncodedPath, let url=c.url else { return nil }
            let prefix="/horizon-mods/"
            if icon {
                guard c.path == prefix+"icons/"+id+".png" else { return nil }
            } else {
                let folder=prefix+"screenshots/"+id+"/"
                guard c.path.hasPrefix(folder) else { return nil }
                let filename=String(c.path.dropFirst(folder.count))
                guard filename.range(of:#"^[A-Za-z0-9][A-Za-z0-9_.-]{0,100}\.(png|jpe?g)$"#,
                                     options:[.regularExpression,.caseInsensitive]) != nil else { return nil }
            }
            return Self(url:url,icon:icon)
        }

        guard id.range(of:#"^[a-z0-9_]{1,64}$"#,options:.regularExpression) != nil else { return [] }
        var seen=Set<URL>()
        var output=(screenshots ?? []).prefix(8).compactMap { allowed($0,icon:false) }
            .filter { seen.insert($0.url).inserted }
        output=Array(output.prefix(2))
        if let icon, let source=allowed(icon,icon:true) { output.append(source) }
        return output
    }
}

private final class HorizonArtworkRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct HorizonArtworkView<Fallback: View>: View {
    let sources: [HorizonArtworkSource]
    @ViewBuilder var fallback: () -> Fallback
    @State private var displayed: (HorizonArtworkSource,UIImage)?

    var body: some View {
        ZStack {
            fallback()
            if let (source,image)=displayed, sources.contains(source) {
                if source.icon {
                    Image(uiImage:image).resizable().scaledToFit().padding(15)
                } else {
                    Image(uiImage:image).resizable().scaledToFill()
                }
            }
        }
        .task(id:sources) {
            displayed=nil
            for source in sources {
                guard !Task.isCancelled else { return }
                if let image=try? await HorizonArtworkLoader.load(source), !Task.isCancelled {
                    displayed=(source,image)
                    return
                }
            }
        }
    }

}

private enum HorizonArtworkLoader {
    private static let session: URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=8
        config.timeoutIntervalForResource=12
        return URLSession(configuration:config,delegate:HorizonArtworkRedirectGuard(),delegateQueue:nil)
    }()

    static func load(_ source: HorizonArtworkSource) async throws -> UIImage {
        let cap=source.icon ? 256*1024 : 2*1024*1024
        let (bytes,response)=try await session.bytes(from:source.url)
        guard let http=response as? HTTPURLResponse, http.statusCode == 200,
              http.url == source.url, response.expectedContentLength <= Int64(cap),
              ["image/png","image/jpeg"].contains(response.mimeType?.lowercased() ?? "")
        else { throw URLError(.badServerResponse) }
        var data=Data()
        for try await byte in bytes {
            guard data.count < cap else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let file=CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetCount(file) == 1,
              let info=CGImageSourceCopyPropertiesAtIndex(file,0,nil) as? [CFString:Any],
              let w=info[kCGImagePropertyPixelWidth] as? Int, let h=info[kCGImagePropertyPixelHeight] as? Int,
              w>0,h>0,w<=4096,h<=4096,
              let image=CGImageSourceCreateThumbnailAtIndex(file,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:source.icon ? 256 : 1200,
                kCGImageSourceCreateThumbnailWithTransform:true
              ] as CFDictionary)
        else { throw URLError(.cannotDecodeContentData) }
        return UIImage(cgImage:image)
    }
}
