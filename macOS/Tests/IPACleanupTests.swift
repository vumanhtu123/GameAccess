import Foundation

// Test failures exit normally instead of triggering macOS Crash Reporter.
private func precondition(_ value:@autoclosure()->Bool,_ message:@autoclosure()->String="",file:StaticString=#fileID,line:UInt=#line) {
    if !value(){fputs("TEST FAILED: \(file):\(line) \(message())\n",stderr);exit(1)}
}
private func fatalError(_ message:String,file:StaticString=#fileID,line:UInt=#line)->Never {
    fputs("TEST FAILED: \(file):\(line) \(message)\n",stderr);exit(1)
}
struct StudioError:LocalizedError {let message:String;init(_ message:String){self.message=message};var errorDescription:String?{message}}
@main struct CleanupTests {
 static func main()throws {
  let fm=FileManager.default,root=URL(fileURLWithPath:"/private/tmp/gameaccess-cleanup-"+UUID().uuidString).standardizedFileURL
  try fm.createDirectory(at:root,withIntermediateDirectories:true);defer{try? fm.removeItem(at:root)}
  func make(_ path:String,_ text:String="fixture")throws->URL {let u=root.appendingPathComponent(path);try fm.createDirectory(at:u.deletingLastPathComponent(),withIntermediateDirectories:true);try Data(text.utf8).write(to:u);return u.standardizedFileURL}
  func fails(_ body:()throws->Void){do{try body();fatalError("Expected rejection")}catch{}}
  let folder=root.appendingPathComponent("Output")
  let old=try make("Output/old.ipa"),latest=try make("Output/latest.ipa"),input=try make("Output/input.ipa"),nested=try make("Output/Sub/nested.IPA")
  _=try make("Output/keep.txt");_=try make("Output/App.app/embedded.ipa");let hidden=try make("Output/.cache/hidden.ipa")
  let review=try make("Output/Transporter Reviews/id/frozen.ipa"),outside=try make("Outside/escape.ipa")
  try fm.createSymbolicLink(at:folder.appendingPathComponent("link"),withDestinationURL:outside.deletingLastPathComponent())
  try fm.createSymbolicLink(at:folder.appendingPathComponent("alias.ipa"),withDestinationURL:outside)
  try fm.createDirectory(at:folder.appendingPathComponent("fake.ipa"),withIntermediateDirectories:true)
  let paths:Set<String>=[latest.path,input.path],dirs=[review.deletingLastPathComponent().deletingLastPathComponent().path]
  let plan=try IPACleanup.scan(folder,recursive:true,paths:paths,directories:dirs)
  precondition(Set(plan.items.map(\.path))==[old.path,nested.path] && plan.protectedCount==2)
  let shallow=try IPACleanup.scan(folder,recursive:false,paths:paths,directories:dirs)
  precondition(shallow.items.map(\.path)==[old.path])
  print("PASS: scans only IPA files, skips symlinks/packages/hidden folders, protects latest/input/Transporter copies, respects recursion")
  let deep=try IPACleanup.scan(folder,recursive:true,paths:paths,directories:dirs,includeHidden:true)
  precondition(Set(deep.items.map(\.path))==[old.path,nested.path,hidden.path],deep.items.map(\.path).description)
  print("PASS: explicit dedicated-folder mode includes hidden IPA while still skipping packages, symlinks and protected directories")
  _=try make("Output/old.ipa","changed content")
  var touched=0
  fails{_=try IPACleanup.execute(plan,paths:paths,directories:dirs,trash:{_ in touched+=1})};precondition(touched==0)
  let fresh=try IPACleanup.scan(folder,recursive:true,paths:paths,directories:dirs)
  fails{_=try IPACleanup.execute(fresh,paths:paths.union([old.path]),directories:dirs,trash:{_ in touched+=1})};precondition(touched==0)
  print("PASS: changed files and newly protected files reject the full stale preview before any move")
  let new=try make("Output/created-after-preview.ipa"),trash=root.appendingPathComponent("FixtureTrash");try fm.createDirectory(at:trash,withIntermediateDirectories:true)
  let result=try IPACleanup.execute(fresh,paths:paths,directories:dirs,trash:{url in try fm.moveItem(at:url,to:trash.appendingPathComponent(url.lastPathComponent))})
  precondition(result.moved.count==2 && result.errors.isEmpty && fm.fileExists(atPath:new.path) && fm.fileExists(atPath:latest.path) && fm.fileExists(atPath:input.path) && fm.fileExists(atPath:review.path) && fm.fileExists(atPath:outside.path))
  print("PASS: confirmation moves exactly the preview, leaves newly created files and protected data unchanged")
  let a=try make("Partial/a.ipa"),b=try make("Partial/b.ipa")
  let partial=try IPACleanup.scan(a.deletingLastPathComponent(),recursive:false,paths:[],directories:[])
  let handled=try IPACleanup.execute(partial,paths:[],directories:[],trash:{url in if url==a {throw StudioError("simulated move failure")};try fm.moveItem(at:url,to:trash.appendingPathComponent(url.lastPathComponent))})
  precondition(handled.moved==[b.path] && handled.errors.count==1 && fm.fileExists(atPath:a.path))
  print("PASS: partial Trash failures preserve failed files and report accurate moved/error counts")
  let sparse=try make("Large/2gb.ipa"),handle=try FileHandle(forWritingTo:sparse);try handle.truncate(atOffset:2*1024*1024*1024+1);try handle.close()
  let large=try IPACleanup.scan(sparse.deletingLastPathComponent(),recursive:false,paths:[],directories:[]);precondition(large.bytes==2147483649)
  fails{_=try IPACleanup.scan(root.appendingPathComponent("Output/Transporter Reviews"),recursive:true,paths:[],directories:dirs)}
  fails{_=try IPACleanup.scan(folder.appendingPathComponent("link"),recursive:true,paths:[],directories:[])}
  print("PASS: >2GB sizes use Int64 without loading IPA data; protected and symlink roots reject")
  print("IPA cleanup: 6 filesystem groups passed using disposable files and a fixture Trash; no user files touched")
 }
}
