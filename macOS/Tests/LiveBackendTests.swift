import Foundation
import Darwin

@main struct LiveBackendTests {
    struct Reply {let status:Int;let data:[String:Any]}
    static func main() async {
        do {try await run()}catch{fputs("Production smoke failed: \(error.localizedDescription)\n",stderr);exit(1)}
    }
    static func run() async throws {
        var terminal=termios();let tty=isatty(STDIN_FILENO)==1 && tcgetattr(STDIN_FILENO,&terminal)==0
        if tty {var hidden=terminal;hidden.c_lflag &= ~tcflag_t(ECHO);tcsetattr(STDIN_FILENO,TCSANOW,&hidden)}
        print("Ready for native production test JSON on stdin (input is hidden).");fflush(stdout)
        let line=readLine();if tty {tcsetattr(STDIN_FILENO,TCSANOW,&terminal)}
        guard let line=line else{throw StudioError("Missing stdin configuration")}
        let input=try BackendSetupInput.decode(Data(line.utf8)),client=try APIClient(origin:input.origin,secret:input.adminKey)
        guard client.base.scheme=="https" else{throw StudioError("Live test requires HTTPS")}
        let origin=client.base.absoluteString.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        func call(_ path:String,_ body:[String:Any]?=nil,auth:Bool=true) async throws -> Reply {
            var request=URLRequest(url:URL(string:origin+path)!);request.timeoutInterval=30
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.setValue(origin,forHTTPHeaderField:"Origin");request.setValue("same-origin",forHTTPHeaderField:"X-CSRF-Token")
            if auth {request.setValue("Bearer "+input.adminKey,forHTTPHeaderField:"Authorization")}
            if let body=body {request.httpMethod="POST";request.httpBody=try JSONSerialization.data(withJSONObject:body)}
            let (bytes,response)=try await URLSession.shared.data(for:request)
            guard let response=response as? HTTPURLResponse,response.url?.host==client.base.host,let value=try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else{throw StudioError("Invalid native API response at "+path)}
            return Reply(status:response.statusCode,data:value)
        }
        func expect(_ path:String,_ body:[String:Any]?=nil,status:Int=200,auth:Bool=true) async throws -> [String:Any] {
            let response=try await call(path,body,auth:auth)
            guard response.status==status else{throw StudioError("\(path): expected HTTP \(status), received \(response.status)")}
            return response.data
        }
        func require(_ condition:Bool,_ text:String) throws {guard condition else{throw StudioError(text)}}
        let health=try await expect("/healthz",auth:false);try require(health["storage"] as? String=="durable","Database not durable")
        _ = try await expect("/api/admin/studio/state",status:401,auth:false)
        let initial=try await expect("/api/admin/studio/state")["games"] as! [[String:Any]]
        print("PASS: public HTTPS health, durable database, protected administration without a login session");fflush(stdout)
        let gid=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased().prefix(24).description
        let key=(UUID().uuidString+UUID().uuidString).replacingOccurrences(of:"-",with:"").lowercased()
        let original="vn.gameaccess.smoke.original",changed="vn.gameaccess.smoke.updated"
        let body:[String:Any]=["game_id":gid,"game_token":key,"name":"System smoke test (revoked after verification)","bundle_id":original]
        let endpoint="/api/admin/studio/games/"+gid
        var created=false
        do {
            let cfg=try await expect("/api/admin/studio/games",body);created=true
            try require(cfg["GameID"] as? String==gid && cfg["GameToken"] as? String==key && cfg["APIBaseURL"] as? String==origin,"Unexpected game configuration")
            let check:[String:Any]=["customer_id":cfg["CustomerID"]!,"game_id":gid,"game_token":key,"bundle_id":original]
            let pending=try await expect("/api/v1/check",check,auth:false);try require(pending["reason"] as? String=="pending_release","Unpublished game allowed")
            var update=body;update["bundle_id"]=changed
            let next=try await expect("/api/admin/studio/games",update)
            try require(next["GameID"] as? String==gid && next["GameToken"] as? String==key,"Update changed key/id")
            var wrong=body;wrong["game_token"]=String(repeating:"c",count:64)
            _ = try await expect("/api/admin/studio/games",wrong,status:409)
            wrong=body;wrong["game_id"]=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased().prefix(24).description
            _ = try await expect("/api/admin/studio/games",wrong,status:409)
            print("PASS: fixed key/id across updates; replacement keys and shared keys rejected");fflush(stdout)
            let now=Int(Date().timeIntervalSince1970)
            let a:[String:Any]=["build_id":UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased(),"version":"1.0","build":"1","built_at":now-200]
            var b=a;b["build_id"]=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased();b["version"]="2.0";b["build"]="2";b["built_at"]=now-100
            _ = try await expect(endpoint+"/build",a)
            let active=try await expect("/api/v1/check",check,auth:false);try require(active["allowed"] as? Bool==true,"Published fixture denied")
            _ = try await expect(endpoint+"/lock",[:])
            let locked=try await expect("/api/v1/check",check,auth:false);try require(locked["allowed"] as? Bool==false,"Lock failed")
            _ = try await expect(endpoint+"/build",b)
            let retained=try await expect("/api/v1/check",check,auth:false);try require(retained["allowed"] as? Bool==false,"Update unlocked fixture")
            let state=try await expect("/api/admin/studio/state"),rows=state["games"] as! [[String:Any]],own=rows.filter{$0["id"] as? String==gid}
            try require(rows.count==initial.count+1 && own.count==1 && own[0]["active_release_id"] as? String==b["build_id"] as? String && own[0]["expires_at"] as? Int==(now-100+90*86400),"History/deadline incorrect")
            let rendered=String(decoding:try JSONSerialization.data(withJSONObject:state),as:UTF8.self)
            try require(!rendered.contains(key) && !rendered.contains("key_hash"),"State exposes credentials")
            _ = try await expect(endpoint+"/build",a,status:409)
            let retry=try await expect(endpoint+"/build",b)
            let retried=(retry["games"] as! [[String:Any]]).first{$0["id"] as? String==gid}!
            try require(retried["expires_at"] as? Int==now-100+90*86400,"Retry extended the local build deadline")
            _ = try await expect(endpoint+"/unlock",[:])
            for bundle in [original,changed] {
                var checking=check;checking["bundle_id"]=bundle
                let opened=try await expect("/api/v1/check",checking,auth:false);try require(opened["allowed"] as? Bool==true,"Unlock failed")
            }
            print("PASS: lock/unlock; one history row; successful local build gets exactly 90 days; update/retry preserves one row, lock and key");fflush(stdout)
            _ = try await expect(endpoint+"/delete",[:])
            for bundle in [original,changed] {
                var checking=check;checking["bundle_id"]=bundle
                let revoked=try await expect("/api/v1/check",checking,auth:false);try require(revoked["allowed"] as? Bool==false,"Delete failed to revoke")
            }
            _ = try await expect("/api/admin/studio/games",body,status:410)
            let final=try await expect("/api/admin/studio/state")["games"] as! [[String:Any]]
            try require(!final.contains{$0["id"] as? String==gid},"Deleted fixture remains visible")
            print("PASS: delete revokes all versions and prevents resurrection; fixture removed from history");fflush(stdout)
        }catch {
            if created {_ = try? await call(endpoint+"/delete",[:])}
            throw error
        }
        print("Native production smoke completed. Fixture revoked; original game list preserved.")
    }
}
