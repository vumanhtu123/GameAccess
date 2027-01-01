import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision

struct TransporterText:Equatable {
    let text:String
    let rect:CGRect
    var folded:String {Self.fold(text)}
    static func fold(_ value:String)->String {
        value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"vi_VN"))
            .replacingOccurrences(of:"đ",with:"d").components(separatedBy:.whitespacesAndNewlines).joined(separator:" ")
    }
}
struct TransporterRow {
    let version:TransporterText
    let words:[TransporterText]
    var status:String {words.map(\.text).joined(separator:"\n")}
    var folded:String {TransporterText.fold(status)}
    var passed:Bool {folded.contains("da xac minh tren ") || folded.contains("da xac minh voi ") || folded.contains("verified on ") || folded.contains("verified with ")}
    var failed:Bool {folded.contains("xac minh that bai") || folded.contains("verification failed") || folded.contains("verify failed") || folded.contains("khong the xac minh")}
    var warnings:Bool {folded.contains("canh bao") || folded.contains("warning") || folded.contains("da xac minh voi ") || folded.contains("verified with ")}
    var working:Bool {folded.contains("dang xac minh") || folded.contains("verifying") || folded.contains("dang chuan bi") || folded.contains("preparing")}
}
enum TransporterRecognition {
    static func row(_ words:[TransporterText],version:String,build:String)throws->TransporterRow {
        let expected="\(version)(\(build))"
        let candidates=words.filter{$0.text.components(separatedBy:.whitespacesAndNewlines).joined()==expected}
        guard candidates.count==1,let match=candidates.first else{throw StudioError("Không nhận diện duy nhất Version \(version) (\(build)) trong Transporter. Đưa đúng gói vào vùng nhìn thấy; tránh các gói trùng phiên bản.")}
        return TransporterRow(version:match,words:words.filter{$0.rect.midY>=match.rect.minY-24 && $0.rect.midY<=match.rect.maxY+58})
    }
    static func exact(_ words:[TransporterText],_ labels:[String])throws->TransporterText {
        let names=labels.map(TransporterText.fold),matches=words.filter{names.contains($0.folded)}
        guard matches.count==1,let value=matches.first else{throw StudioError("Không nhận diện duy nhất lệnh “\(labels[0])” trong Transporter. Đã dừng thao tác.")};return value
    }
    // Locate the three-dot menu from its actual pixels, anchored to the recognized
    // package row. No fixed screen coordinates or guessed menu offsets.
    static func ellipsis(_ image:CGImage,row:TransporterRow,origin:CGPoint,window:CGRect)throws->CGPoint {
        let width=image.width,height=image.height
        var pixels=[UInt8](repeating:0,count:width*height*4)
        guard let context=CGContext(data:&pixels,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw StudioError("Không đọc được hình Transporter.")}
        context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        let x0=max(0,Int(window.minX+window.width*0.72-origin.x)),x1=min(width,Int(window.maxX-origin.x))
        let y0=max(0,Int(row.version.rect.minY-origin.y)),y1=min(height,Int(row.version.rect.maxY+30-origin.y))
        guard x0<x1,y0<y1 else{throw StudioError("Gói IPA nằm ngoài màn hình Transporter.")}
        var dots:[CGRect]=[]
        var visited=Set<Int>()
        func dark(_ x:Int,_ y:Int)->Bool {
            let i=(y*width+x)*4,r=Int(pixels[i]),g=Int(pixels[i+1]),b=Int(pixels[i+2])
            return ((max(r,g,b)-min(r,g,b)<30 && max(r,g,b)<145) || (r<100 && g<200 && b>150)) && pixels[i+3]>200
        }
        for y in y0..<y1 {for x in x0..<x1 {
            let index=y*width+x
            guard !visited.contains(index),dark(x,y) else{continue}
            var stack=[index],xs=[Int](),ys=[Int]();visited.insert(index)
            while let n=stack.popLast() {
                let px=n%width,py=n/width;xs.append(px);ys.append(py)
                for (nx,ny) in [(px-1,py),(px+1,py),(px,py-1),(px,py+1)] where nx>=x0 && nx<x1 && ny>=y0 && ny<y1 {
                    let next=ny*width+nx;if !visited.contains(next),dark(nx,ny) {visited.insert(next);stack.append(next)}
                }
            }
            let box=CGRect(x:xs.min()!,y:ys.min()!,width:xs.max()!-xs.min()!+1,height:ys.max()!-ys.min()!+1)
            if (2...6).contains(Int(box.width)),(2...6).contains(Int(box.height)),abs(box.width-box.height)<=2 {dots.append(box)}
        }}
        var matches=[CGPoint]()
        let sorted=dots.sorted{$0.midX<$1.midX}
        if sorted.count>=3 {for i in 0..<(sorted.count-2) {
            let a=sorted[i],b=sorted[i+1],c=sorted[i+2],d=b.midX-a.midX,e=c.midX-b.midX
            if (4...10).contains(d),(4...10).contains(e),abs(d-e)<2,abs(a.midY-b.midY)<2,abs(b.midY-c.midY)<2 {
                matches.append(CGPoint(x:origin.x+b.midX,y:origin.y+b.midY))
            }
        }}
        guard matches.count==1,let point=matches.first else{throw StudioError("Không nhận diện chắc chắn nút tùy chọn của gói IPA. Đã dừng, không bấm Chuyển giao.")};return point
    }
}

/// Drives only Transporter 1.4.5's public GUI, never its credentials/private APIs.
/// All observations stay on the Mac; HTTP exposes only sanitized issue text.
@MainActor final class TransporterGUI {
    struct Frame {let image:CGImage;let origin:CGPoint;let window:CGRect;let words:[TransporterText]}
    static var sessionFilter:SCContentFilter? {
        if #available(macOS 15.2,*){return TransporterCapture.shared.filter};return nil
    }
    static var availability:[String:Any] {
        var supported=false;if #available(macOS 14.0,*){supported=true}
        let global=CGPreflightScreenCaptureAccess(),session=sessionFilter != nil
        var phase="not_shared",message="Chưa có quyền đọc cửa sổ Transporter.",pickerSupported=false
        if #available(macOS 15.2,*) {phase=TransporterCapture.shared.phase;message=TransporterCapture.shared.message;pickerSupported=true}
        return ["accessibility":AXIsProcessTrusted(),"screenRecording":global || session,"captureScope":session ? "transporter_session":global ? "global":"none","supported":supported,"pickerSupported":pickerSupported,"capturePhase":phase,"captureMessage":message]

    }
    static func requestPermissions() {
        // Ask for one clearly named permission. Opening the sharing picker is a
        // separate user action, so two system consent dialogs cannot overlap.
        if !AXIsProcessTrusted() {_=AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary)}
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func probe() async throws -> String {
        try Self.preflight();try await activate()
        let mode=try await liveMode(),view=try await frame()
        guard view.words.count>=2 else{throw StudioError("Được cấp quyền nhưng chưa đọc được nội dung Transporter.")}
        return "Đã kết nối điều khiển Transporter · \(mode == .verify ? "Xác minh":"Chờ lựa chọn"). Chưa mở IPA hoặc gửi file."
    }
    static func preflight()throws {
        guard #available(macOS 14.0,*) else{throw StudioError("Điều khiển Transporter cần macOS 14 trở lên.")}
        guard AXIsProcessTrusted() else{throw StudioError("Trên Mac: Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Trợ năng → bật GameAccess Studio.")}
        guard CGPreflightScreenCaptureAccess() || sessionFilter != nil else{throw StudioError("Trên Mac: Cài đặt GameAccess → Chọn chia sẻ riêng Transporter. Hoặc cấp Ghi màn hình trong macOS. Chưa có quyền đọc kết quả thì không gửi IPA.")}
        if #available(macOS 15.2,*),["selecting","connecting"].contains(TransporterCapture.shared.phase) {throw StudioError("Hoàn tất hoặc hủy bộ chọn chia sẻ trên Mac trước khi kiểm tra/Verify.")}
        guard let application=TransporterBridge.application,Bundle(url:application)?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String=="1.4.5" else{throw StudioError("Bộ điều khiển này hỗ trợ Transporter 1.4.5. Phiên bản khác cần được kiểm tra trước khi tự động gửi.")}
    }
    var app:NSRunningApplication {
        get throws {guard let value=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.TransporterApp").first else{throw StudioError("Transporter chưa chạy.")};return value}
    }
    func ax(_ element:AXUIElement,_ name:String)->AnyObject? {var value:CFTypeRef?;guard AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success else{return nil};return value}
    func elements(_ root:AXUIElement)->[AXUIElement] {
        var found=[AXUIElement](),stack=[root],count=0
        while let element=stack.popLast(),count<3000 {count+=1;found.append(element);stack.append(contentsOf:ax(element,kAXChildrenAttribute) as? [AXUIElement] ?? [])};return found
    }
    func text(_ element:AXUIElement)->String {
        [kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute].compactMap{ax(element,$0) as? String}.first(where:{!$0.isEmpty}) ?? ""
    }
    func foreground()throws {
        guard try app.isActive else{throw StudioError("Transporter không còn ở phía trước. Đã dừng điều khiển; không tự bấm lại.")}
        let root=AXUIElementCreateApplication(try app.processIdentifier)
        let windows=ax(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard !windows.contains(where:{!(ax($0,"AXSheets") as? [AXUIElement] ?? []).isEmpty || (ax($0,kAXSubroleAttribute) as? String)==kAXDialogSubrole}) else{throw StudioError("Transporter đang có hộp thoại cần xử lý trên Mac. Không tự bấm xác nhận hộp thoại.")}
    }
    func pause(_ seconds:Double=0.6) async throws {try await Task.sleep(nanoseconds:UInt64(seconds*1_000_000_000))}
    func activate() async throws {
        if NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.TransporterApp").isEmpty {
            TransporterBridge.openApplication();try await pause(1.5)
        }
        try app.activate(options:[.activateIgnoringOtherApps]);try await pause();try foreground()
    }
    func key(_ key:CGKeyCode,flags:CGEventFlags=[])throws {
        try foreground();let source=CGEventSource(stateID:.hidSystemState)
        for down in [true,false] {let event=CGEvent(keyboardEventSource:source,virtualKey:key,keyDown:down);event?.flags=flags;event?.post(tap:.cghidEventTap)}
    }
    func click(_ point:CGPoint)throws {
        try foreground();let source=CGEventSource(stateID:.hidSystemState)
        for type in [CGEventType.leftMouseDown,.leftMouseUp] {CGEvent(mouseEventSource:source,mouseType:type,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap)}
    }
    func liveMode() async throws -> TransporterMode {
        try await activate();try key(43,flags:.maskCommand);try await pause()
        let root=AXUIElementCreateApplication(try app.processIdentifier)
        let windows=ax(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let preferences=windows.first(where:{let t=TransporterText.fold(text($0));return t=="cai dat" || t=="settings" || t=="preferences"}),
              let setting=elements(preferences).first(where:{let t=TransporterText.fold(ax($0,kAXDescriptionAttribute) as? String ?? "");return t.contains("che do bat dau tu dong") || t.contains("auto start") || t.contains("autostart")}) else{throw StudioError("Không đọc được chế độ Khi gói được thêm trong Cài đặt Transporter. Chưa chuyển IPA.")}
        let value=TransporterText.fold(ax(setting,kAXValueAttribute) as? String ?? "")
        let mode:TransporterMode
        if value=="xac minh" || value=="verify" {mode = .verify}
        else if value=="cho lua chon" || value=="wait for selection" {mode = .wait}
        else if value.contains("chuyen giao") || value.contains("deliver") {mode = .automatic}
        else {mode = .unknown}
        var close:CFTypeRef?
        if AXUIElementCopyAttributeValue(preferences,kAXCloseButtonAttribute as CFString,&close) == .success,let close=close {AXUIElementPerformAction(close as! AXUIElement,kAXPressAction as CFString)}
        try await pause();try foreground()
        guard mode.allowsHandoff else{throw StudioError("Chọn Chờ lựa chọn hoặc Xác minh trong Cài đặt Transporter. Chế độ tự gửi bị chặn.")};return mode
    }
    func frame() async throws -> Frame {
        guard #available(macOS 14.0,*) else{throw StudioError("Cần macOS 14 trở lên.")}
        try foreground()
        let pid=try app.processIdentifier
        let root=AXUIElementCreateApplication(pid)
        let windows=ax(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard !windows.contains(where:{!(ax($0,"AXSheets") as? [AXUIElement] ?? []).isEmpty}) else{throw StudioError("Transporter đang có hộp thoại cần xử lý trên Mac. Đã dừng điều khiển.")}
        let filter:SCContentFilter,viewport:CGRect,mainFrame:CGRect
        if #available(macOS 15.2,*),let selected=Self.sessionFilter {
            guard selected.includedApplications.count==1,selected.includedApplications.first?.bundleIdentifier=="com.apple.TransporterApp",selected.includedApplications.first?.processID==pid else{throw StudioError("Phiên chia sẻ không còn đúng tiến trình Transporter. Chọn lại trên Mac.")}
            let frames=windows.compactMap{window->CGRect? in
                guard let p=ax(window,kAXPositionAttribute),let s=ax(window,kAXSizeAttribute),CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else{return nil}
                var point=CGPoint.zero,size=CGSize.zero
                guard AXValueGetValue(p as! AXValue,.cgPoint,&point),AXValueGetValue(s as! AXValue,.cgSize,&size),size.width>500,size.height>300 else{return nil}
                return CGRect(origin:point,size:size)
            }
            guard let main=frames.max(by:{$0.width*$0.height<$1.width*$1.height}) else{throw StudioError("Mở cửa sổ chính Transporter trên Mac đã mở khóa.")}
            let contentRect=selected.contentRect,displays=selected.includedDisplays
            guard contentRect.width>500,contentRect.height>300,contentRect.width<=10000,contentRect.height<=10000 else{throw StudioError("Vùng chia sẻ Transporter chưa hợp lệ. Chọn lại ứng dụng Transporter trên Mac.")}
            let bounds:CGRect
            if contentRect.contains(main) {bounds=contentRect}
            else if displays.count==1,let display=displays.first,contentRect.origin == .zero,contentRect.size==display.frame.size,display.frame.contains(main) {bounds=display.frame}
            else{throw StudioError("Vùng chia sẻ không khớp vị trí cửa sổ Transporter. Chọn lại ứng dụng trên một màn hình; không tự bấm khi chưa xác định được vị trí.")}
            filter=selected;viewport=bounds;mainFrame=main
        }else{
            let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard let application=content.applications.first(where:{$0.processID==pid}),
                  let main=content.windows.filter({$0.owningApplication?.processID==pid && $0.windowLayer==0 && $0.frame.width>500 && $0.frame.height>300}).max(by:{$0.frame.width*$0.frame.height<$1.frame.width*$1.frame.height}),
                  let display=content.displays.first(where:{$0.frame.contains(CGPoint(x:main.frame.midX,y:main.frame.midY))}) else{throw StudioError("Mở và để cửa sổ chính Transporter trên một màn hình Mac đã mở khóa.")}
            filter=SCContentFilter(display:display,including:[application],exceptingWindows:[]);viewport=display.frame;mainFrame=main.frame
        }
        let configuration=SCStreamConfiguration();configuration.width=Int(viewport.width);configuration.height=Int(viewport.height);configuration.showsCursor=false;configuration.capturesAudio=false
        let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:configuration)
        let words=try await Task.detached {()->[TransporterText] in
            let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate;request.usesLanguageCorrection=false
            let languages=(try? request.supportedRecognitionLanguages()) ?? [];request.recognitionLanguages=languages.contains("vi-VN") ? ["vi-VN","en-US"]:["en-US"]
            try VNImageRequestHandler(cgImage:image).perform([request])
            func recognized(_ value:String,_ b:CGRect)->TransporterText {
                TransporterText(text:value,rect:CGRect(x:viewport.minX+b.minX*Double(image.width),y:viewport.minY+(1-b.maxY)*Double(image.height),width:b.width*Double(image.width),height:b.height*Double(image.height)))
            }
            var words=[TransporterText]()
            let warningPattern=try NSRegularExpression(pattern:"[0-9]+\\s+(?:cảnh\\s+báo|canh\\s+bao|warnings?)",options:[.caseInsensitive])
            for observation in request.results ?? [] {
                guard let candidate=observation.topCandidates(1).first,candidate.confidence>=0.65 else{continue}
                words.append(recognized(candidate.string,observation.boundingBox))
                // The warning count is an inline link. Ask Vision for that actual
                // substring's bounds instead of guessing its location in the line.
                for match in warningPattern.matches(in:candidate.string,range:NSRange(candidate.string.startIndex...,in:candidate.string)) {
                    guard let range=Range(match.range,in:candidate.string),let box=try? candidate.boundingBox(for:range) else{continue}
                    words.append(recognized(String(candidate.string[range]),box.boundingBox))
                }
            }
            return words
        }.value
        try foreground();return Frame(image:image,origin:viewport.origin,window:mainFrame,words:words)
    }
    func row(_ frame:Frame,_ ticket:IPAReview)throws->TransporterRow {try TransporterRecognition.row(frame.words,version:ticket.version,build:ticket.build)}
    func menu(_ ticket:IPAReview) async throws {
        let before=try await frame(),target=try row(before,ticket)
        let point=try TransporterRecognition.ellipsis(before.image,row:target,origin:before.origin,window:before.window)
        try click(point);try await pause()
    }
    func menuItem(_ labels:[String]) async throws {
        let view=try await frame(),item=try TransporterRecognition.exact(view.words,labels)
        try click(CGPoint(x:item.rect.midX,y:item.rect.midY));try await pause()
    }
    func exactSource(_ ticket:IPAReview,file:URL) async throws {
        try await menu(ticket);try await menuItem(["Hiển thị trong Finder","Show in Finder"])
        try await pause()
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier=="com.apple.finder",let finder=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.finder").first else{throw StudioError("Transporter chưa chỉ ra file nguồn trong Finder.")}
        let root=AXUIElementCreateApplication(finder.processIdentifier)
        guard let window=ax(root,kAXFocusedWindowAttribute) else{throw StudioError("Không đọc được file nguồn trong Finder.")}
        let nodes=elements(window as! AXUIElement)
        let selections=nodes.filter{(ax($0,kAXSelectedAttribute) as? Bool)==true}
        let urls=Set(selections.flatMap{elements($0)}.compactMap{ax($0,kAXURLAttribute) as? URL}.filter{$0.pathExtension.lowercased()=="ipa"}.map{$0.resolvingSymlinksInPath().path})
        let digest=try await Task.detached{try IPAReviewService.digest(file)}.value
        guard urls==[file.resolvingSymlinksInPath().path],digest==ticket.sha256 else{throw StudioError("File Transporter đang chọn không trùng chính xác IPA đã duyệt. Đã chặn thao tác.")}
        try await activate()
        _=try row(try await frame(),ticket)
    }
    func issues(_ ticket:IPAReview) async throws -> String {
        let view=try await frame(),current=try row(view,ticket)
        var issueButtons=current.words.filter{$0.folded.range(of:"^[0-9]+\\s*(su\\s*co|issues?).*",options:.regularExpression) != nil}
        if issueButtons.isEmpty {issueButtons=current.words.filter{$0.folded.range(of:"^[0-9]+ (canh bao|warnings?)$",options:.regularExpression) != nil}}
        let unique=Dictionary(grouping:issueButtons,by:{"\($0.rect.midX.rounded()),\($0.rect.midY.rounded())"}).compactMap{$0.value.first}
        guard unique.count==1,let button=unique.first else{throw StudioError("Không đọc được nút số sự cố của gói. Chưa cho phép gửi khi chưa có đủ cảnh báo.")}
        try click(CGPoint(x:button.rect.midX,y:button.rect.midY));try await pause()
        let root=AXUIElementCreateApplication(try app.processIdentifier)
        let windows=ax(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        let nodes=windows.flatMap{elements($0)}
        guard let copy=nodes.first(where:{let t=TransporterText.fold(text($0));return t=="sao chep su co" || t=="sao chep cac su co" || t=="copy issues"}) else{throw StudioError("Không đọc được toàn bộ lỗi/cảnh báo của gói. Chưa cho phép gửi.")}
        let pasteboard=NSPasteboard.general
        let saved=pasteboard.pasteboardItems?.compactMap{item -> NSPasteboardItem? in
            let result=NSPasteboardItem();for type in item.types {if let data=item.data(forType:type){result.setData(data,forType:type)}};return result
        } ?? []
        let previous=pasteboard.changeCount
        guard try app.isActive else{throw StudioError("Đã đổi ứng dụng khi đọc lỗi/cảnh báo; dừng để giữ đúng nội dung.")}
        guard AXUIElementPerformAction(copy,kAXPressAction as CFString) == .success else{throw StudioError("Transporter chưa sao chép được lỗi/cảnh báo.")}
        let owned=pasteboard.changeCount
        defer{if pasteboard.changeCount==owned,owned != previous {pasteboard.clearContents();pasteboard.writeObjects(saved)}}
        guard owned != previous,let value=pasteboard.string(forType:.string),!value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,value.utf8.count<=65536 else{throw StudioError("Không nhận được danh sách lỗi/cảnh báo hoàn chỉnh.")}
        if let done=nodes.first(where:{TransporterText.fold(text($0))=="ok"}) {AXUIElementPerformAction(done,kAXPressAction as CFString)}
        try await pause();return value
    }
    func verify(_ ticket:IPAReview,file:URL,progress:(String)->Void) async throws -> TransporterVerification {
        try Self.preflight();try await activate()
        let mode=try await liveMode()
        var result=TransporterVerification(artifactSHA256:ticket.sha256)
        result.driver="transporter_gui_v1";result.packagePath=file.path
        progress("Đang đối chiếu đúng IPA trong Transporter để xác minh…")
        let initial=try await frame()
        let expected="\(ticket.version)(\(ticket.build))"
        guard initial.words.filter({$0.text.components(separatedBy:.whitespacesAndNewlines).joined()==expected}).count<=1 else{throw StudioError("Có nhiều gói trùng Version/Build trong Transporter. Đã dừng để tránh chọn nhầm.")}
        let existing=try? row(initial,ticket)
        var observedWorking=existing?.working ?? false
        if let existing=existing {
            if !existing.working {
                try await exactSource(ticket,file:file)
                try await menu(ticket);try await menuItem(["Xác minh","Verify"])
            }
        }else{
            try await TransporterBridge.open(file,safeModeConfirmed:true)
            var found=false
            for attempt in 0..<180 {
                try await pause(1)
                if attempt>0,attempt%15==0 {progress("Transporter đang chuẩn bị gói và đọc metadata IPA…")}
                if let view=try? await frame(),let detected=try? row(view,ticket) {found=true;observedWorking=detected.working;break}
            }
            guard found else{throw StudioError("Transporter chưa hiển thị đúng Version/Build. Kiểm tra cửa sổ Transporter; chưa có lệnh gửi nào.")}
            if mode == .wait {
                try await exactSource(ticket,file:file)
                try await menu(ticket);try await menuItem(["Xác minh","Verify"])
            }
        }
        progress("Transporter đang xác minh với Apple. Chờ kết quả; chưa gửi bản build.")
        for _ in 0..<600 {
            try await pause(2)
            let current=try row(try await frame(),ticket)
            if current.working {observedWorking=true}
            if current.passed || current.failed {
                // A stale, already-verified row must not authorize the newly opened IPA.
                guard observedWorking || current.failed else{throw StudioError("Chưa quan sát được lượt Verify mới. Kết quả cũ không được dùng để gửi IPA.")}
                try await exactSource(ticket,file:file)
                result.statusText=current.status
                if current.failed || current.warnings {
                    let details=try await issues(ticket)
                    if current.failed {result.errors=[details]}else{result.warnings=[details]}
                }
                result.state=current.failed ? "failed":"passed";result.completedAt=Date()
                result.summary=current.failed ? "Transporter xác minh không thành công. Sửa lỗi trước khi gửi.":"Transporter xác minh thành công. Đang chờ bạn xác nhận gửi."
                return result
            }
        }
        throw StudioError("Transporter chưa trả kết quả sau 20 phút. Có thể vẫn đang xác minh; không tự gửi hoặc tự Verify lại. Kiểm tra Transporter trên Mac.")
    }
    func deliver(_ ticket:IPAReview,file:URL,progress:(String)->Void) async throws {
        try Self.preflight()
        guard let result=ticket.verification,result.allowsUpload,result.artifactSHA256==ticket.sha256,result.packagePath==file.path else{throw StudioError("Thiếu kết quả Verify của đúng IPA này.")}
        try await activate();_=try await liveMode()
        try await exactSource(ticket,file:file)
        let view=try await frame(),current=try row(view,ticket)
        guard current.passed,current.status==result.statusText else{throw StudioError("Kết quả trong Transporter đã thay đổi sau khi duyệt. Cần xác minh lại.")}
        let button=try TransporterRecognition.exact(current.words,["CHUYỂN GIAO","DELIVER"])
        progress("Đã nhận xác nhận. Đang yêu cầu Transporter chuyển giao đúng IPA…")
        // This is the only delivery click. Caller persists the intent before this method.
        try click(CGPoint(x:button.rect.midX,y:button.rect.midY))
        try await pause(1)
        // A GUI click is not proof of a successful upload; caller reports only requested.
    }
}
