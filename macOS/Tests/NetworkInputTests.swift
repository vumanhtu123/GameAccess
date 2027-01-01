import Foundation

@main struct NetworkInputTests {
    static func main() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1]),origin=CommandLine.arguments[2]
        for name in ["fixture.ipa","fixture.deb"] {
            let target=try await InputArchive.download(origin+"/"+name,into:root.appendingPathComponent("Downloads"))
            let metadata=try InputArchive.metadata(target)
            precondition(target.pathExtension==URL(fileURLWithPath:name).pathExtension)
            precondition(metadata.version=="1.0" && metadata.build=="1")
        }
        do {
            _ = try await InputArchive.download(origin+"/missing.ipa",into:root.appendingPathComponent("Failed"))
            fatalError("HTTP 404 accepted")
        }catch{}
        do {
            _ = try await InputArchive.download("file:///tmp/fixture.ipa",into:root.appendingPathComponent("Failed"))
            fatalError("Non-HTTP URL accepted")
        }catch{}
        print("PASS: loopback URL input downloads IPA/deb, reads metadata and rejects HTTP errors/non-HTTP URLs")
        let input=BackendSetupInput(origin:"  "+origin+"  ",adminKey:"fixture-backend-secret-test-only-12345")
        let data=try JSONSerialization.data(withJSONObject:["origin":input.origin,"adminKey":input.adminKey])
        let client=try await BackendSetupInput.decode(data).verifiedClient()
        precondition(client.base.absoluteString==origin)
        for key in ["wrong-backend-secret-test-only-12345","malformed-backend-secret-test-only-12345"] {
            do {_ = try await BackendSetupInput(origin:origin,adminKey:key).verifiedClient();fatalError("Invalid backend accepted")}catch{}
        }
        do {_ = try BackendSetupInput.decode(Data(repeating:0,count:16385));fatalError("Oversized input accepted")}catch{}
        do {_ = try BackendSetupInput.decode(Data("{}".utf8));fatalError("Missing fields accepted")}catch{}
        do {_ = try APIClient(origin:"",secret:input.adminKey);fatalError("Empty origin accepted")}catch{precondition(error.localizedDescription.contains("Chưa kết nối backend"))}
        print("PASS: native backend setup trims origin, verifies credentials/schema and rejects missing/oversized configuration without writing Keychain")
    }
}
