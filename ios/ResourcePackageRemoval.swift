import Foundation

/// Only removes the two directories written by the game-resource ZIP installer.
/// Never accepts a package path supplied by a caller or by the ZIP.
enum ResourcePackageRemoval {
    static let installedName = "java-resources-26.3"
    static let recoveryName = ".java-resources-26.3-old"
    private static let manifestName = "horizon-resources.json"
    private static let directories: Set<String> = ["assets","data","worldgen","biome-parameters"]
    private static let extensions: Set<String> = ["json","nbt","png","mcmeta"]
    private static let keys: Set<URLResourceKey> = [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]

    struct UnsafePackage: LocalizedError {
        var errorDescription: String? { "В папке пакета найдены неизвестные данные или ссылки. Для безопасности пакет не удалён." }
    }

    static func remove(in documents: URL) throws {
        let fm = FileManager.default
        let names = Set(try fm.contentsOfDirectory(atPath:documents.path))
        let packages = [installedName,recoveryName].filter { names.contains($0) }.map {
            documents.appendingPathComponent($0,isDirectory:true)
        }
        guard !packages.isEmpty else { return }
        // Check the entire tree of both directories before moving anything.
        for package in packages { try verify(package,using:fm) }

        let staging = documents.appendingPathComponent(".horizon-remove-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
        var moved: [(original: URL, temporary: URL)] = []
        do {
            for package in packages {
                let destination = staging.appendingPathComponent(package.lastPathComponent,isDirectory:true)
                try fm.moveItem(at:package,to:destination)
                moved.append((package,destination))
            }
        } catch {
            for item in moved.reversed() { try? fm.moveItem(at:item.temporary,to:item.original) }
            // Never remove a nonempty staging folder if rollback itself failed.
            if (try? fm.contentsOfDirectory(atPath:staging.path).isEmpty) == true {
                try? fm.removeItem(at:staging)
            }
            throw error
        }
        try fm.removeItem(at:staging)
    }

    private static func verify(_ package: URL, using fm: FileManager) throws {
        let root = try package.resourceValues(forKeys:keys)
        guard root.isSymbolicLink == false, root.isDirectory == true else { throw UnsafePackage() }
        let manifest = package.appendingPathComponent(manifestName)
        let attributes = try manifest.resourceValues(forKeys:keys)
        guard attributes.isSymbolicLink == false, attributes.isRegularFile == true,
              let bytes = attributes.fileSize, bytes > 0, bytes <= 128*1024,
              let info = try JSONSerialization.jsonObject(with:Data(contentsOf:manifest)) as? [String:Any],
              info["schema"] as? Int == 7, info["minecraft"] as? String == "26.3",
              info["data_version"] as? Int == 5023 else { throw UnsafePackage() }

        for item in try fm.contentsOfDirectory(at:package,includingPropertiesForKeys:Array(keys)) {
            let itemInfo = try item.resourceValues(forKeys:keys)
            guard itemInfo.isSymbolicLink == false else { throw UnsafePackage() }
            if itemInfo.isDirectory == true {
                guard directories.contains(item.lastPathComponent) else { throw UnsafePackage() }
                var enumerationError: Error?
                guard let entries = fm.enumerator(at:item,includingPropertiesForKeys:Array(keys),
                                                  errorHandler:{ _, error in enumerationError = error; return false }) else {
                    throw UnsafePackage()
                }
                for case let child as URL in entries {
                    let childInfo = try child.resourceValues(forKeys:keys)
                    guard childInfo.isSymbolicLink == false,
                          childInfo.isRegularFile == true || childInfo.isDirectory == true else { throw UnsafePackage() }
                }
                if let enumerationError { throw enumerationError }
            } else {
                guard itemInfo.isRegularFile == true, extensions.contains(item.pathExtension),
                      !item.lastPathComponent.hasPrefix("."),
                      !["options.json","settings.json","touch-controls.json","horizon-mods.json"].contains(item.lastPathComponent) else {
                    throw UnsafePackage()
                }
            }
        }
    }
}
