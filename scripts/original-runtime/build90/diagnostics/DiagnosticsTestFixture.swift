import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Pure request construction tests; never call send() or a network API.
@main struct InternalDiagnosticsTestFixture {
    static func main() throws {
        let payload = HPEDiagnosticsTestPayload.make(version: "0.24.38", buildText: "90", hardware: "iPhone17,1", systemVersion: "27.3")!
        precondition(payload.version == "0.24.38" && payload.build == 90 && payload.model == "iPhone 16 Pro" && payload.ios == "27.3")
        precondition(HPEDiagnosticsTestPayload.make(version: "0.24.37", buildText: "90", hardware: "iPhone17,1", systemVersion: "27.3") == nil)
        precondition(HPEDiagnosticsTestPayload.make(version: "0.24.38", buildText: "90b", hardware: "iPhone17,1", systemVersion: "27.3") == nil)
        precondition(HPEDiagnosticsTestPayload.make(version: "0.24.38", buildText: "0", hardware: "iPhone17,1", systemVersion: "27.3") == nil)
        precondition(HPEDiagnosticsTestPayload.make(version: "0.24.38", buildText: "90", hardware: "arm64", systemVersion: "27.3") == nil)
        precondition(HPEDiagnosticsTestPayload.make(version: "0.24.38", buildText: "90", hardware: "iPhone17,1", systemVersion: "27.3 (test)") == nil)
        precondition(HPEDiagnosticsTestPayload.model(for: "iPhone12,1") == "iPhone 11")
        precondition(HPEDiagnosticsTestPayload.model(for: "iPhone99,1") == "iPhone99,1")
        precondition(HPEDiagnosticsTestPayload.model(for: "not a device") == nil)
        func config(_ build: Int, _ token: String) throws -> HPEDiagnosticsTestConfiguration? {
            let data = try PropertyListSerialization.data(fromPropertyList: ["build": build, "token": token], format: .xml, options: 0)
            return HPEDiagnosticsTestConfiguration.decode(data)
        }
        // Clearly synthetic test fixture, never a real credential.
        let fake = String(repeating: "X", count: 40)
        let ready = try config(90, fake)
        let wrongBuild = try config(91, fake)
        let empty = try config(90, "")
        let headerInjection = try config(90, fake + "\r\nX-Test: injected")
        precondition(ready != nil && empty == nil && headerInjection == nil)
        precondition(HPEDiagnosticsTestTransport.makeRequest(payload: payload, configuration: nil) == nil)
        precondition(HPEDiagnosticsTestTransport.makeRequest(payload: payload, configuration: wrongBuild) == nil)
        let request = HPEDiagnosticsTestTransport.makeRequest(payload: payload, configuration: ready)!
        precondition(request.url?.absoluteString == "https://horizon-pe-logs.akulicevt.workers.dev/v1/test")
        precondition(request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + fake)
        precondition(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        precondition(request.httpShouldHandleCookies == false)
        let json = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        precondition(Set(json.keys) == Set(["version", "build", "model", "ios"]))
        precondition(json["version"] as? String == "0.24.38" && json["build"] as? Int == 90 && json["model"] as? String == "iPhone 16 Pro" && json["ios"] as? String == "27.3")
        print("HPE_INTERNAL_DIAGNOSTICS_TEST_REQUEST_ONLY_PASS")
    }
}
