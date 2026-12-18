import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Ownership is recorded from the private unpacking directory before the app installs a ZIP.
/// Neither extension guesses nor a recursive folder delete are used on an installed package.
enum ResourcePackageRemoval {
    static let installedName = "java-resources-26.3"
    static let recoveryName = ".java-resources-26.3-old"
    private static let manifestName = "horizon-resources.json"
    private static let receiptName = ".horizon-pe-owned-resources-v1.json"
    private static let required = [
        manifestName, "facts.json", "block-tags.json", "items.json", "registries.json",
        "cached-collision.nbt", "assets/minecraft/textures/block/stone.png",
        "assets/minecraft/font/default.json", "assets/minecraft/sounds.json",
        "data/minecraft/dimension_type/overworld.json"
    ]
    private static let directories: Set<String> = ["assets","data","worldgen","biome-parameters"]
    private static let extensions: Set<String> = ["json","nbt","png","mcmeta"]
    private static let protected: Set<String> = [
        "saves","mods","horizon-mods","resourcepacks","shaderpacks","screenshots","logs",
        "settings.json","options.json","touch-controls.json","horizon-mods.json"
    ]
    private static let fm = FileManager.default
    private static let maxEntries = 90_000
    private static let maxReceipt = 48 * 1024 * 1024
    private static let keys: Set<URLResourceKey> = [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]

    private struct Identity: Codable, Equatable {
        let inode: UInt64
        let size: UInt64
        let modified: Date
    }

    struct UnsafePackage: LocalizedError {
        var errorDescription: String? { "Нельзя подтвердить, что это папка ресурсов Horizon PE. Данные не удалены." }
    }

    private static func type(_ url: URL, regular: Bool) -> Bool {
        guard let value = try? url.resourceValues(forKeys: keys), value.isSymbolicLink == false else { return false }
        return regular ? value.isRegularFile == true : value.isDirectory == true
    }

    private static func file(_ path: String, in package: URL) -> URL? {
        let parts = path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard !path.contains("\\"), !parts.isEmpty,
              parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !protected.contains($0.lowercased()) }) else { return nil }
        if parts.count == 1 {
            guard extensions.contains((path as NSString).pathExtension) else { return nil }
        } else {
            guard directories.contains(parts[0]) else { return nil }
        }
        var url = package
        for part in parts.dropLast() {
            url = url.appendingPathComponent(part,isDirectory:true)
            guard type(url,regular:false) else { return nil }
        }
        return url.appendingPathComponent(parts[parts.count-1],isDirectory:false)
    }

    private static func identity(_ url: URL) -> Identity? {
        guard type(url,regular:true), let a = try? fm.attributesOfItem(atPath:url.path),
              let inode = a[.systemFileNumber] as? NSNumber, let size = a[.size] as? NSNumber,
              let modified = a[.modificationDate] as? Date else { return nil }
        return Identity(inode:inode.uint64Value,size:size.uint64Value,modified:modified)
    }

    private static func manifestIsValid(_ package: URL) -> Bool {
        guard type(package,regular:false) else { return false }
        let manifest = package.appendingPathComponent(manifestName)
        guard type(manifest,regular:true),
              let size = try? manifest.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= 128*1024,
              let raw = try? Data(contentsOf:manifest),
              let info = (try? JSONSerialization.jsonObject(with:raw)) as? [String:Any] else { return false }
        return info["schema"] as? Int == 7 && info["minecraft"] as? String == "26.3"
            && info["data_version"] as? Int == 5023 && info["voxel_fixture"] == nil
    }

    static func canLaunch(from documents: URL) -> Bool {
        let root = documents.appendingPathComponent(installedName,isDirectory:true)
        let backup = documents.appendingPathComponent(recoveryName,isDirectory:true)
        // The engine consults the recovery package only when the primary path is absent.
        let package = pathExists(root) ? root : backup
        guard manifestIsValid(package),
              required.allSatisfy({ path in
                  guard let url = file(path,in:package) else { return false }
                  return identity(url).map { $0.size > 0 } ?? false
              }) else { return false }
        let worldgen = package.appendingPathComponent("worldgen",isDirectory:true)
        guard type(worldgen,regular:false),
              let files = fm.enumerator(at:worldgen,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]) else { return false }
        for case let file as URL in files {
            if type(file,regular:true) { return true }
            if !type(file,regular:false) { files.skipDescendants() }
        }
        return false
    }

    static func hasRemovablePackage(in documents: URL) -> Bool {
        [installedName,recoveryName].contains { name in
            let package = documents.appendingPathComponent(name,isDirectory:true)
            return manifestIsValid(package) || receipt(in:package) != nil
        }
    }

    @discardableResult
    static func recordOwnedFiles(in package: URL) throws -> Int {
        guard type(package,regular:false) else { throw UnsafePackage() }
        var entries: [String: Identity] = [:]
        var traversalError: Error?
        guard let children = fm.enumerator(at:package,includingPropertiesForKeys:Array(keys),
                                           errorHandler:{ _,error in traversalError = error; return false }) else {
            throw UnsafePackage()
        }
        let prefix = package.standardizedFileURL.path + "/"
        for case let child as URL in children {
            let path = child.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { throw UnsafePackage() }
            if type(child,regular:false) { continue }
            let relative = String(path.dropFirst(prefix.count))
            // A ZIP may have included protected names inside its payload. Never treat them as removable.
            guard file(relative,in:package) != nil else { continue }
            guard let value = identity(child), entries.count < maxEntries else { throw UnsafePackage() }
            entries[relative] = value
        }
        if let traversalError { throw traversalError }
        let data = try JSONEncoder().encode(entries)
        guard data.count <= maxReceipt else { throw UnsafePackage() }
        try data.write(to:package.appendingPathComponent(receiptName),options:.atomic)
        return entries.count
    }

    private static func receipt(in package: URL) -> [String:Identity]? {
        // Do not probe a receipt through a symlinked root.
        guard type(package,regular:false) else { return nil }
        let url = package.appendingPathComponent(receiptName)
        guard let meta = identity(url), meta.size <= UInt64(maxReceipt),
              let data = try? Data(contentsOf:url),
              let entries = try? JSONDecoder().decode([String:Identity].self,from:data),
              !entries.isEmpty, entries.count <= maxEntries, entries[manifestName] != nil else { return nil }
        return entries
    }

    private static func pathExists(_ url: URL) -> Bool {
        // Unlike fileExists, also sees dangling symbolic links.
        (try? fm.attributesOfItem(atPath:url.path)) != nil
    }

    /// Returns true if unrelated files were left in a resource folder.
    @discardableResult
    static func remove(in documents: URL) throws -> Bool {
        var kept = false
        var processed = false
        for name in [installedName,recoveryName] {
            let package = documents.appendingPathComponent(name,isDirectory:true)
            guard pathExists(package) else { continue }
            guard type(package,regular:false),
                  manifestIsValid(package) || receipt(in:package) != nil else {
                kept = true
                continue
            }
            processed = true
            kept = try removeContents(of:package) || kept
        }
        if kept && !processed { throw UnsafePackage() }
        return kept
    }

    /// Retire a replaced package without recursively throwing away unknown user files.
    /// Any leftovers are put in a clearly named Documents folder, outside active/recovery paths.
    static func retireRecovery(in documents: URL) throws {
        let package = documents.appendingPathComponent(recoveryName,isDirectory:true)
        guard pathExists(package) else { return }
        guard type(package,regular:false) else { throw UnsafePackage() }
        if manifestIsValid(package) || receipt(in:package) != nil {
            _ = try removeContents(of:package)
        }
        guard pathExists(package) else { return }
        try fm.moveItem(at:package,to:documents.appendingPathComponent("Сохранённые файлы ресурсов-"+UUID().uuidString,
                                                                      isDirectory:true))
    }

    private static func removeContents(of package: URL) throws -> Bool {
        let manifest = package.appendingPathComponent(manifestName)
        guard let entries = receipt(in:package) else {
            // Previous releases did not record provenance. Disable that package by
            // removing its recognized manifest, but do not guess which other files are owned.
            guard manifestIsValid(package) else { throw UnsafePackage() }
            try fm.removeItem(at:manifest)
            return try !removeEmptyDirectory(package)
        }
        var parents: Set<URL> = []
        for (path, expected) in entries where path != manifestName {
            guard let url = file(path,in:package), identity(url) == expected else { continue }
            try fm.removeItem(at:url)
            var parent = url.deletingLastPathComponent()
            while parent.path != package.path { parents.insert(parent); parent = parent.deletingLastPathComponent() }
        }
        // The manifest is launcher metadata, not content: removing a recognized
        // manifest also deactivates packages whose assets were locally replaced.
        if manifestIsValid(package) || (identity(manifest).map { $0 == entries[manifestName] } ?? false) {
            try fm.removeItem(at:manifest)
        }
        let receiptURL = package.appendingPathComponent(receiptName)
        if type(receiptURL,regular:true) { try fm.removeItem(at:receiptURL) }
        for directory in parents.sorted(by: { $0.path.count > $1.path.count }) {
            _ = try removeEmptyDirectory(directory)
        }
        return try !removeEmptyDirectory(package)
    }

    private static func removeEmptyDirectory(_ directory: URL) throws -> Bool {
        // rmdir is atomic and refuses directories containing anything, including
        // hidden files added between our observations and the removal.
        guard type(directory,regular:false) else { return false }
        let result = directory.path.withCString { rmdir($0) }
        if result == 0 { return true }
        let reason = errno
        if reason == ENOTEMPTY || reason == EEXIST { return false }
        if reason == ENOENT { return true }
        throw NSError(domain:NSPOSIXErrorDomain,code:Int(reason))
    }
}
