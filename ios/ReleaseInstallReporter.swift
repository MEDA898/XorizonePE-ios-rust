import Foundation

/// Counts cold launcher processes, not worlds opened, downloads, devices or people.
/// Never attach the signed-in chat token to this reporting request.
actor ReleaseInstallReporter {
    static let shared = ReleaseInstallReporter()

    private struct Queue: Codable {
        let installID: UUID
        let installProof: UUID
        var launches: [UUID]
    }

    private struct Report: Encodable {
        let p_install_id: UUID
        let p_install_proof: UUID
        let p_events: [UUID]
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let processLaunch = UUID()
    private var enqueued = false
    private var sending = false
    private let maxPending = 256

    /// Call at launcher startup and again on foreground. Repeated calls in the
    /// same process retry the same durable queue; they do not count as another launch.
    func recordLaunchAndFlush() async {
        guard !sending,let config=LauncherChatConfiguration.load() else { return }
        sending=true
        defer { sending=false }
        do {
            let file=try queueFile()
            var queue=try load(file)
            if !enqueued {
                if !queue.launches.contains(processLaunch) {
                    queue.launches.append(processLaunch)
                    let overflow=queue.launches.count-maxPending
                    if overflow>0 { queue.launches.removeFirst(overflow) }
                }
                try save(queue,to:file)
                enqueued=true
            }
            guard !queue.launches.isEmpty else { return }
            let sessionConfig=URLSessionConfiguration.ephemeral
            sessionConfig.httpShouldSetCookies=false
            sessionConfig.urlCache=nil
            sessionConfig.timeoutIntervalForRequest=8
            sessionConfig.timeoutIntervalForResource=12
            let session=URLSession(configuration:sessionConfig,delegate:NoRedirect(),delegateQueue:nil)
            defer { session.finishTasksAndInvalidate() }

            // Keep each foreground retry bounded. On a network/server failure the
            // original UUIDs remain, including in the case of a lost acknowledgement.
            for _ in 0..<4 {
                let batch=Array(queue.launches.prefix(32))
                guard !batch.isEmpty,!Task.isCancelled else { return }
                let endpoint=config.project.appendingPathComponent("rest/v1/rpc/hpe_release_launch_report")
                var request=URLRequest(url:endpoint)
                request.httpMethod="POST"
                request.setValue(config.publishableKey,forHTTPHeaderField:"apikey")
                request.setValue("application/json",forHTTPHeaderField:"Content-Type")
                request.setValue("HorizonPE-LaunchStats",forHTTPHeaderField:"User-Agent")
                request.httpBody=try JSONEncoder().encode(Report(p_install_id:queue.installID,
                                           p_install_proof:queue.installProof,p_events:batch))
                let (bytes,response)=try await session.bytes(for:request)
                guard let response=response as? HTTPURLResponse,response.statusCode==200,
                      response.url==endpoint else { return }
                var data=Data()
                for try await byte in bytes {
                    guard data.count<32 else { return }
                    data.append(byte)
                }
                guard try JSONDecoder().decode(Bool.self,from:data) else { return }
                queue.launches.removeFirst(batch.count)
                try save(queue,to:file)
            }
        } catch { /* Reporting cannot block gameplay or log identifying data. */ }
    }

    private func queueFile() throws -> URL {
        var dir=URL.applicationSupportDirectory.appendingPathComponent("hpe-release-launch-stats",isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var values=URLResourceValues()
        values.isExcludedFromBackup=true
        try dir.setResourceValues(values)
        return dir.appendingPathComponent("queue.json",isDirectory:false)
    }

    private func load(_ file:URL) throws -> Queue {
        guard FileManager.default.fileExists(atPath:file.path) else {
            return Queue(installID:UUID(),installProof:UUID(),launches:[])
        }
        let info=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,
              let size=info.fileSize,(1...16384).contains(size) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let queue=try JSONDecoder().decode(Queue.self,from:Data(contentsOf:file))
        guard queue.launches.count<=maxPending,Set(queue.launches).count==queue.launches.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return queue
    }

    private func save(_ queue:Queue,to file:URL) throws {
        try JSONEncoder().encode(queue).write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Read only through the authenticated stats RPC, never through the guest reporter.
struct ReleaseLaunchStats: Decodable, Sendable {
    let first_online_installations: Int64
    let active_installations_72h: Int64
    let received_unique_launches: Int64
    let ipa_downloads: Int64?
    let ipa_downloads_available: Bool
}

/// Transient dashboard data; clear on logout and do not persist or log it.
struct ReleaseRegisteredAccount: Decodable, Identifiable, Sendable {
    let id: UUID
    let email: String
    let created_at: String
}
