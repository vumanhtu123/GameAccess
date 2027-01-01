import SwiftUI
import AppKit

private let accent = Color(red:0.04,green:0.48,blue:0.43)
private let ink = Color(red:0.10,green:0.16,blue:0.20)
struct StudioView: View {
    @ObservedObject var state: StudioState
    @State private var renamingGame: StudioGame?
    @State private var reviewToUpload:IPAReview?
    @State private var reviewToDeliver:IPAReview?
    @State private var warningsAccepted=false
    var body: some View {
        HStack(spacing:0) {
            sidebar
            VStack(spacing:0) {
                HStack {
                    VStack(alignment:.leading,spacing:5) {
                        Text(state.section=="games" ? "Game của tôi" : state.section=="sign" ? (state.editingID==nil ? "Ký IPA mới" : "Cập nhật game") : state.section=="telegram" ? "Telegram trên Mac" : state.section=="progress" ? "Tiến độ & dọn IPA" : "Cài đặt").font(.system(size:27,weight:.bold))
                        Text(state.section=="games" ? "Một game · một key · xuyên suốt mọi bản cập nhật" : state.section=="sign" ? "Chọn IPA, thiết lập một lần và để app xử lý." : "Thiết lập trên Mac này. Không cần tài khoản đăng nhập.").foregroundColor(.secondary)
                    }
                    Spacer()
                    if state.section=="sign" { Button {state.runJob()} label: {Label(state.injectMode ? "Tiêm file và ký" : "Ký IPA",systemImage:"signature")}.buttonStyle(.borderedProminent).disabled(state.busy || state.readingIPA) }
                    if state.section=="games" {
                        Button {state.refreshRemote()} label: {Label("Đồng bộ",systemImage:"arrow.triangle.2.circlepath")}.disabled(!state.readyAPI||state.busy)
                        Button {state.newJob()} label: {Label("Ký IPA mới",systemImage:"plus")}.buttonStyle(.borderedProminent).disabled(state.busy)
                    }
                }.padding(28)
                Divider()
                if state.section=="games" {gamesView}
                if state.section=="sign" {signView}
                if state.section=="settings" {settingsView}
                if state.section=="progress" {maintenanceView}
                if state.section=="telegram" {TelegramPane(telegram:state.telegram,use:{id in do{try state.useTelegramFile(id)}catch{state.error=error.localizedDescription}},updateName:state.editingID==nil ? nil:state.gameName).disabled(state.busy)}
                Divider()
                HStack(spacing:10) {
                    if state.busy {ProgressView().controlSize(.small)} else {Image(systemName:"checkmark.circle.fill").foregroundColor(accent)}
                    Text(state.status).lineLimit(1).font(.system(size:12))
                    Spacer()
                    if !state.logs.isEmpty {Button("Xem tiến độ") {showLog()}.buttonStyle(.plain).foregroundColor(accent);Button("Log đầy đủ"){state.openFullLog()}.buttonStyle(.plain).foregroundColor(accent);Button("Xuất log"){state.exportLog()}.buttonStyle(.plain).foregroundColor(accent)}
                }.padding(.horizontal,24).frame(height:42).background(Color.white)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color(red:0.96,green:0.97,blue:0.98))
        }.foregroundColor(ink).tint(accent).preferredColorScheme(.light)
        .frame(minWidth:1080,minHeight:720)
        .alert("Chưa thể hoàn tất",isPresented:Binding(get:{state.error != nil},set:{if !$0{state.error=nil}})) {Button("Đã hiểu"){state.error=nil}} message:{Text(state.error ?? "")}
        .sheet(item:$renamingGame) {game in
            HistoryRenameSheet(name:game.name) {name in try state.renameGame(id:game.id,to:name)}
        }
        .sheet(item:$reviewToUpload) {review in
            VStack(alignment:.leading,spacing:15) {
                Text("Xác minh IPA bằng Transporter?").font(.title2.bold())
                Text("\(review.fileName)\nVersion \(review.version) · Build \(review.build)\nBundle ID: \(review.bundleID)").textSelection(.enabled)
                Text("Mac Verify bằng Transporter, hiển thị lỗi/cảnh báo rồi chờ bạn xác nhận riêng trước khi Chuyển giao.").foregroundColor(.secondary)
                HStack{Button("Hủy"){reviewToUpload=nil};Spacer();Button("Bắt đầu Verify") {
                    do {try state.verifyReviewedIPA(id:review.id,confirmed:true);reviewToUpload=nil}
                    catch{state.error=error.localizedDescription}
                }.buttonStyle(.borderedProminent).disabled(state.busy)}
            }.padding(25).frame(width:560)
        }
        .sheet(item:$reviewToDeliver) {review in
            VStack(alignment:.leading,spacing:15) {
                Text("Gửi IPA lên Apple qua Transporter?").font(.title2.bold())
                Text("\(review.fileName)\nVersion \(review.version) · Build \(review.build)\nBundle ID: \(review.bundleID)\nSHA-256: \(review.sha256)").font(.system(size:12)).textSelection(.enabled)
                if let verification=review.verification,!verification.warnings.isEmpty {
                    ScrollView{Text(verification.warnings.joined(separator:"\n\n")).font(.system(size:12)).textSelection(.enabled)}.frame(maxHeight:180)
                    Toggle("Tôi đã đọc và chấp nhận các cảnh báo.",isOn:$warningsAccepted)
                }
                Text("Chỉ bấm Chuyển giao sau khi đối chiếu lại đúng IPA. Lệnh gửi không tự thử lại.").foregroundColor(.secondary)
                HStack{Button("Hủy"){reviewToDeliver=nil};Spacer();Button("Xác nhận gửi") {
                    do{try state.deliverReviewedIPA(id:review.id,verificationID:review.verification?.id ?? "",sha256:review.sha256,confirmed:true,warningsAccepted:warningsAccepted);reviewToDeliver=nil}catch{state.error=error.localizedDescription}
                }.buttonStyle(.borderedProminent).disabled(state.busy || (review.verification?.warnings.isEmpty==false && !warningsAccepted))}
            }.padding(25).frame(width:600)
        }
        .onAppear {state.refreshIdentities();state.refreshProfiles()}
    }
    var sidebar: some View {
        VStack(alignment:.leading,spacing:28) {
            HStack(spacing:12) {
                Image(systemName:"gamecontroller.fill").font(.system(size:25)).foregroundColor(.white).frame(width:45,height:45).background(accent).cornerRadius(13)
                VStack(alignment:.leading,spacing:3){Text("GameAccess").font(.system(size:19,weight:.bold)).lineLimit(1);Text("STUDIO FOR MAC").font(.system(size:9,weight:.semibold,design:.monospaced)).tracking(1.5).foregroundColor(.white.opacity(0.45))}
            }.padding(.top,10)
            VStack(spacing:7) {
                nav("games","Game của tôi","square.grid.2x2")
                nav("sign","Ký IPA","signature")
                nav("telegram","Telegram","arrow.down.document")
                nav("progress","Tiến độ & dọn IPA","list.bullet.rectangle")
                nav("settings","Cài đặt","slider.horizontal.3")
            }
            Spacer()
            VStack(alignment:.leading,spacing:9) {
                Label("Làm việc trên Mac",systemImage:"desktopcomputer").font(.system(size:12,weight:.medium))
                Text("Preset được lưu tự động sau khi ký. Key của game luôn được giữ nguyên.").font(.system(size:11)).foregroundColor(.white.opacity(0.5)).lineSpacing(3)
            }.padding(15).background(.white.opacity(0.05)).cornerRadius(12)
            Text("Powered by iOS App Signer\nGameAccess Studio · 0.6.6").font(.system(size:10)).foregroundColor(.white.opacity(0.35)).lineSpacing(4)
        }.padding(20).frame(width:230).frame(maxHeight:.infinity).foregroundColor(.white).background(Color(red:0.075,green:0.12,blue:0.15))
    }
    func nav(_ id:String,_ title:String,_ symbol:String)->some View {
        Button{state.section=id}label:{HStack(spacing:12){Image(systemName:symbol).frame(width:20);Text(title).font(.system(size:13,weight:.medium));Spacer()}.padding(12).background(state.section==id ? Color.white.opacity(0.12) : .clear).cornerRadius(9)}.buttonStyle(.plain)
    }
    var gamesView: some View {
        VStack(spacing:18) {
            if let review=state.catalog.ipaReview,let reviewedGame=state.catalog.games.first(where:{$0.id==review.gameID}),review.matches(reviewedGame) {
                VStack(alignment:.leading,spacing:9) {
                    Label("Kiểm tra IPA · Verify · Xác nhận gửi",systemImage:"checkmark.seal").font(.headline)
                    Text("\(review.fileName) · Version \(review.version) · Build \(review.build)").font(.system(size:12))
                    Text(review.bundleID).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                    Text(review.deliveryState=="ready" ? "Xem thông tin rồi Verify bằng Transporter." : review.deliveryMessage).font(.system(size:11)).foregroundColor(.secondary)
                    Text(state.transporterAvailable() ? state.transporterMode().message : "Chưa cài Transporter trên Mac.").font(.system(size:11)).foregroundColor(.secondary)
                    if let verification=review.verification {
                        Text(verification.summary).font(.system(size:12,weight:.medium))
                        ForEach(Array(verification.errors.enumerated()),id:\.offset){_,issue in Text(issue).font(.system(size:11)).foregroundColor(.red).textSelection(.enabled)}
                        ForEach(Array(verification.warnings.enumerated()),id:\.offset){_,issue in Text(issue).font(.system(size:11)).foregroundColor(.orange).textSelection(.enabled)}
                    }
                    if let game=state.catalog.games.first(where:{$0.id==review.gameID}),review.matches(game) {
                        HStack {
                            if ["ready","verify_failed","verify_attention","verified","in_transporter"].contains(review.deliveryState) {
                                Button("Verify trong Transporter…"){reviewToUpload=review}.disabled(state.busy || !state.transporterAvailable())
                            }
                            if review.deliveryState=="verified",review.verification?.allowsUpload==true {
                                Button("Xem và xác nhận gửi…"){warningsAccepted=false;reviewToDeliver=review}.buttonStyle(.borderedProminent).disabled(state.busy)
                            }
                        }
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.white).cornerRadius(12)
            }
            HStack(spacing:14) {
                metric("Game đang quản lý",String(state.games.count),"gamecontroller",accent)
                metric("Đang mở",String(state.games.filter{$0.managed && !$0.locked && $0.releaseID != nil}.count),"checkmark.shield",.blue)
                metric("Đã khóa",String(state.games.filter{$0.locked}.count),"lock",.orange)
            }
            ForEach(state.catalog.games.filter{!$0.hasSuccessfulBuild && !$0.deleted && !$0.isExpired}.sorted{$0.createdAt>$1.createdAt}) {draft in
                HStack {Label("Bản nháp chưa hoàn tất: \(draft.name)",systemImage:"clock.arrow.circlepath").font(.system(size:12));Spacer();Button("Đổi tên"){renamingGame=draft};Button("Tiếp tục"){state.updateJob(draft)};Button(role:.destructive){confirmDelete(draft)}label:{Image(systemName:"trash")}.help("Xóa bản nháp khỏi history")}.disabled(state.busy).padding(12).background(accent.opacity(0.06)).cornerRadius(10)
            }
            if state.catalog.games.filter({$0.visible}).isEmpty {
                Spacer()
                Image(systemName:"shippingbox").font(.system(size:56,weight:.light)).foregroundColor(accent.opacity(0.7))
                Text("Game đầu tiên bắt đầu từ đây").font(.system(size:22,weight:.semibold))
                Text("Ký IPA mới hoặc nhúng GameAccess để quản lý\nkhóa, mở và thời hạn 90 ngày ngay trong app.").multilineTextAlignment(.center).foregroundColor(.secondary).lineSpacing(5)
                Button("Chọn IPA đầu tiên") {state.newJob();state.chooseIPA()}.buttonStyle(.borderedProminent).controlSize(.large).disabled(state.busy)
                Spacer()
            } else {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundColor(.secondary)
                    TextField("Tìm theo tên game hoặc Bundle ID",text:$state.search).textFieldStyle(.plain)
                    Spacer();Text("\(state.games.count) game").font(.caption).foregroundColor(.secondary)
                }.padding(12).background(.white).cornerRadius(10)
                HStack(alignment:.top,spacing:18) {
                    ScrollView {
                        LazyVStack(spacing:10) {ForEach(state.games){game in gameRow(game)}}
                    }.frame(maxWidth:.infinity)
                    if let game=state.selected, game.visible {ScrollView {gameDetail(game)}.frame(width:280)}
                }
            }
        }.padding(24)
    }
    func metric(_ title:String,_ value:String,_ symbol:String,_ color:Color)->some View {
        HStack{VStack(alignment:.leading,spacing:8){Text(title).font(.system(size:11)).foregroundColor(.secondary);Text(value).font(.system(size:25,weight:.semibold))};Spacer();Image(systemName:symbol).font(.system(size:22)).foregroundColor(color).padding(12).background(color.opacity(0.08)).cornerRadius(12)}.padding(18).frame(maxWidth:.infinity).background(.white).cornerRadius(13)
    }
    func gameRow(_ game:StudioGame)->some View {
        HStack(spacing:0) {
        Button{state.selectedID=game.id}label:{
            HStack(spacing:13) {
                Image(systemName:"gamecontroller.fill").foregroundColor(accent).font(.system(size:23)).frame(width:48,height:48).background(accent.opacity(0.08)).cornerRadius(12)
                VStack(alignment:.leading,spacing:5){Text(game.name).font(.system(size:14,weight:.semibold));Text(game.bundleID).font(.system(size:10,design:.monospaced)).foregroundColor(.secondary)}
                Spacer()
                VStack(alignment:.trailing,spacing:6){Text(game.version.isEmpty ? (game.signedVersion.isEmpty ? "Chưa ký" : "IPA \(game.signedVersion) (\(game.signedBuild))") : "\(game.version) (\(game.build))").font(.system(size:12,weight:.medium));Text(game.status).font(.system(size:10,weight:.semibold)).foregroundColor(game.locked ? .orange : accent)}
            }.padding(14).contentShape(Rectangle())
        }.buttonStyle(.plain)
        Button(role:.destructive){confirmDelete(game)}label:{Image(systemName:"trash").frame(width:30,height:44)}.buttonStyle(.plain).foregroundColor(.red).padding(.trailing,9).disabled(state.busy).help("Xóa \(game.name) khỏi history").accessibilityLabel("Xóa \(game.name) khỏi history")
        }.background(.white).cornerRadius(12).overlay(RoundedRectangle(cornerRadius:12).stroke(state.selectedID==game.id ? accent : .clear,lineWidth:1.5))
        .contextMenu {
            Button("Đổi tên…"){renamingGame=game}.disabled(state.busy)
            Divider()
            Button("Xóa khỏi history…",role:.destructive){confirmDelete(game)}.disabled(state.busy)
        }
    }
    func gameDetail(_ game:StudioGame)->some View {
        VStack(alignment:.leading,spacing:17) {
            Text(game.name).font(.system(size:19,weight:.bold))
            Button {renamingGame=game} label:{Label("Đổi tên",systemImage:"pencil")}
            Label(game.status,systemImage:game.locked ? "lock.fill" : "checkmark.circle").foregroundColor(game.locked ? .orange : accent).font(.system(size:12,weight:.medium))
            Divider()
            detail("GAME ID",game.id)
            if game.hasSuccessfulBuild {detail("IPA ĐÃ KÝ", "\(game.signedVersion) (\(game.signedBuild))")}
            HStack{Text("KEY CỐ ĐỊNH").font(.system(size:9,weight:.bold)).foregroundColor(.secondary);Spacer();Button("Sao chép") {do{let key=try Secrets.gameKey(game.id,create:false);NSPasteboard.general.clearContents();NSPasteboard.general.setString(key,forType:.string)}catch{state.error=error.localizedDescription}}.font(.system(size:10))}
            Text("•••• •••• •••• ••••").font(.system(size:13,design:.monospaced)).foregroundColor(.secondary)
            if let date=game.builtAt {detail("NGÀY BUILD",date.formatted(date:.abbreviated,time:.shortened))}
            if let date=game.expiresAt {detail("HẾT HẠN · 90 NGÀY",date.formatted(date:.abbreviated,time:.shortened))}
            else {detail("THỜI HẠN",game.managed ? "Chờ đồng bộ bản build thành công" : "Chưa build thành công")}
            if game.pendingBuild != nil {Text("IPA đã lưu. Bấm Đồng bộ để xác nhận thời hạn; không cần ký lại.").font(.system(size:11)).foregroundColor(.orange)}
            Button{state.updateJob(game)}label:{Label("Update IPA",systemImage:"arrow.up.doc").frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent).controlSize(.large)
            if game.outputPath.lowercased().hasSuffix(".ipa") {Button{state.reviewIPA(game)}label:{Label("Kiểm tra IPA & Transporter",systemImage:"shippingbox")}}
            if game.managed {
                HStack{Button("Khóa"){state.remoteAction("lock",game:game)}.disabled(game.locked);Button("Mở"){state.remoteAction("unlock",game:game)}.disabled(!game.locked||game.releaseID==nil)}.frame(maxWidth:.infinity)

            }
            if !game.outputPath.isEmpty {Button{NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:game.outputPath)])}label:{Label("Mở kết quả trong Finder",systemImage:"folder")}}
            Divider()
            Button(role:.destructive){confirmDelete(game)}label:{Label("Xóa khỏi history",systemImage:"trash")}
            Text(game.managed ? "Xóa đồng thời khóa mọi bản của game. Key được giữ để ghi nhận thu hồi." : "Chỉ xóa lịch sử ký trên Mac. IPA chưa có quản lý từ xa.").font(.system(size:10)).foregroundColor(.secondary).lineSpacing(3)
        }.padding(20).background(.white).cornerRadius(14).disabled(state.busy)
    }
    func detail(_ label:String,_ value:String)->some View {VStack(alignment:.leading,spacing:5){Text(label).font(.system(size:9,weight:.bold)).foregroundColor(.secondary);Text(value).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}}
    var signView: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                if state.editingID != nil {Label("Update game hiện có · giữ nguyên Game ID và key",systemImage:"arrow.triangle.2.circlepath").font(.system(size:12,weight:.medium)).foregroundColor(accent)}
                card("1", "Đầu vào và thông tin app") {
                    HStack(spacing:15){Image(systemName:"doc.zipper").font(.system(size:30)).foregroundColor(accent);VStack(alignment:.leading,spacing:5){Text(state.ipaPath.isEmpty ? "Chọn hoặc kéo IPA, app, appex, xcarchive, deb vào đây" : URL(fileURLWithPath:state.ipaPath).lastPathComponent).font(.system(size:14,weight:.medium));Text(state.ipaPath.isEmpty ? "File gốc được giữ nguyên trong toàn bộ quá trình." : state.ipaPath).font(.system(size:10)).foregroundColor(.secondary).lineLimit(1)};Spacer();Button("Chọn đầu vào…"){state.chooseIPA()}}.padding(15).frame(maxWidth:.infinity).background(accent.opacity(0.04)).cornerRadius(10)
                    .onDrop(of:["public.file-url","public.url"],isTargeted:nil){providers in
                        guard let p=providers.first else{return false}
                        let type=p.hasItemConformingToTypeIdentifier("public.file-url") ? "public.file-url" : "public.url"
                        p.loadItem(forTypeIdentifier:type,options:nil){item,_ in
                            let dropped: URL?
                            if let url=item as? URL {dropped=url}
                            else if let data=item as? Data {dropped=URL(dataRepresentation:data,relativeTo:nil)}
                            else {dropped=nil}
                            guard let url=dropped else{return}
                            DispatchQueue.main.async{
                                if url.isFileURL {state.selectIPA(url)}
                                else {state.inputURL=url.absoluteString;state.loadURL()}
                            }
                        }
                        return true
                    }
                    HStack{TextField("Hoặc nhập URL http(s) của IPA/deb",text:$state.inputURL).textFieldStyle(.roundedBorder).onSubmit{state.loadURL()};Button("Đọc URL"){state.loadURL()}.disabled(state.readingIPA)}
                    HStack {
                        Text("Tên trong history").frame(width:120,alignment:.leading)
                        TextField("Ví dụ: Game A",text:$state.gameName).textFieldStyle(.roundedBorder).onSubmit{state.saveHistoryName()}
                        if state.editingID != nil {Button("Lưu tên"){state.saveHistoryName()}}
                    }
                    if state.editingID != nil {Text("Bấm Lưu tên để đổi ngay, hoặc tên sẽ được lưu khi bấm ký. Giữ nguyên Game ID, key và hạn sử dụng.").font(.system(size:10)).foregroundColor(.secondary)}
                    HStack{Text("App Display Name").frame(width:120,alignment:.leading);TextField(state.currentDisplayName.isEmpty ? "Để trống để giữ tên hiển thị gốc" : "Giữ nguyên: \(state.currentDisplayName)",text:$state.signingOptions.displayName).textFieldStyle(.roundedBorder)}
                    HStack(spacing:16) {
                        HStack{Text("Version").frame(width:95,alignment:.leading);TextField("Ví dụ: 1.0.0",text:$state.appVersionInput).textFieldStyle(.roundedBorder).help("CFBundleShortVersionString")}
                        HStack{Text("Build");TextField("Ví dụ: 100",text:$state.appBuildInput).textFieldStyle(.roundedBorder).help("CFBundleVersion")}
                    }.disabled(state.readingIPA)
                    Text(state.readingIPA ? "Đang đọc Version và Build từ IPA…" : "Tự điền từ IPA gốc. Bạn có thể sửa; để trống để giữ giá trị gốc.").font(.system(size:10)).foregroundColor(.secondary)
                }
                card("2","Chế độ xử lý") {
                    Picker("",selection:$state.injectMode){Text("Chỉ ký IPA").tag(false);Text("Tiêm file + ký IPA").tag(true)}.pickerStyle(.segmented).labelsHidden()
                    Text(state.injectMode ? "Dylib được đóng gói thành framework; các file được nhúng trước khi ký bằng iOS App Signer." : "Sử dụng luồng ký gốc iOS App Signer. Không tự thêm file vào IPA.").font(.system(size:11)).foregroundColor(.secondary)
                    Text("Kiểm tra framework và SwiftSupport trước/sau khi ký. Dùng IPA nguồn hoặc xcarchive gốc.").font(.system(size:10)).foregroundColor(.secondary)
                    if state.injectMode {
                        HStack{Button{state.addFiles(resource:false)}label:{Label("Thêm dylib / framework",systemImage:"plus")};Button("Thêm resource…"){state.addFiles(resource:true)}}
                        ForEach(state.files){file in HStack{Image(systemName:file.resource ? "doc" : "shippingbox");Text(file.name).font(.system(size:12));Text(file.resource ? "Resource" : "Thư viện").font(.caption).foregroundColor(.secondary);Spacer();Button{state.files.removeAll{$0.id==file.id}}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).foregroundColor(.secondary)}}
                        Divider()
                        Toggle("Nhúng GameAccess để quản lý khóa/mở và hạn 90 ngày",isOn:$state.manageGame)
                        if state.manageGame {Text("Quản lý GameAccess yêu cầu iOS 15 trở lên.").font(.system(size:10)).foregroundColor(.secondary)}
                        if state.manageGame && !state.readyAPI {Label("Thiết lập kết nối GameAccess trong Cài đặt trước khi chạy.",systemImage:"info.circle").font(.system(size:11)).foregroundColor(.orange)}
                    }
                }
                card("3","Chứng chỉ và đầu ra") {
                    HStack{Picker("Chứng chỉ ký",selection:$state.catalog.settings.identity){Text("Chọn chứng chỉ").tag("");ForEach(state.identities,id:\.self){Text(String($0.dropFirst(41))).tag($0)}};Button{state.refreshIdentities()}label:{Image(systemName:"arrow.clockwise")}}
                    HStack {
                        Picker("Provisioning Profile",selection:Binding(get:{state.catalog.settings.profilePath},set:{state.selectProfilePath($0)})) {
                            Text("Re-Sign Only — Dùng profile nhúng").tag("")
                            if !state.catalog.settings.profilePath.isEmpty && !state.installedProfiles.contains(where:{$0.filename==state.catalog.settings.profilePath}) {Text("File: "+URL(fileURLWithPath:state.catalog.settings.profilePath).lastPathComponent).tag(state.catalog.settings.profilePath)}
                            ForEach(state.installedProfiles,id:\.filename) {profile in
                                Text("\(profile.name) · \(profile.appID) · \(profile.expires.formatted(date:.numeric,time:.omitted))").tag(profile.filename).help("Team: \(profile.teamID)")
                            }
                        }
                        Button("Chọn file…"){state.chooseProfile()}
                        Button{state.refreshProfiles()}label:{Image(systemName:"arrow.clockwise")}
                    }
                    HStack(alignment:.top){Text("Bundle ID").frame(width:120,alignment:.leading);Text(state.profileBundleID.isEmpty ? "Tự lấy từ profile nhúng khi ký" : state.profileBundleID).font(.system(size:11,design:.monospaced)).foregroundColor(.secondary).textSelection(.enabled)}
                    if state.profileBundleID.contains("*") {Text("Profile wildcard: giữ Bundle ID của đầu vào nếu phù hợp.").font(.system(size:10)).foregroundColor(.secondary)}
                    HStack{Text("Entitlements Path").frame(width:120,alignment:.leading);TextField("Theo profile nếu để trống",text:$state.signingOptions.entitlementsPath).textFieldStyle(.roundedBorder);Button("Chọn…"){state.chooseEntitlements()};Button("Bỏ"){state.signingOptions.entitlementsPath=""}.disabled(state.signingOptions.entitlementsPath.isEmpty)}
                    HStack(spacing:28){Toggle("Ignore PlugIns folder",isOn:$state.signingOptions.ignorePlugIns);Toggle("No get-task-allow",isOn:$state.signingOptions.noGetTaskAllow)}
                    if !state.signingOptions.entitlementsPath.isEmpty {Text("File entitlements riêng được ưu tiên như iOS App Signer. No get-task-allow chỉ áp dụng entitlements lấy từ profile.").font(.system(size:10)).foregroundColor(.secondary)}
                    Divider()
                    HStack{Text("File đầu ra").frame(width:120,alignment:.leading);TextField("Signed.ipa",text:$state.outputFileName).textFieldStyle(.roundedBorder);Button("Chọn nơi lưu…"){state.chooseDestination()}}
                    HStack{Text("Thư mục").frame(width:120,alignment:.leading);Text(state.catalog.settings.outputDirectory).font(.system(size:11)).foregroundColor(.secondary).lineLimit(1);Spacer();Button("Đổi…"){state.chooseOutput()}}

                }
                HStack{Text("Preset được lưu sau khi ký thành công.").font(.system(size:11)).foregroundColor(.secondary);Spacer();Button{state.runJob()}label:{Label(state.injectMode ? "Tiêm file và ký" : "Ký IPA",systemImage:"signature").padding(.horizontal,18).padding(.vertical,5)}.buttonStyle(.borderedProminent).controlSize(.large).disabled(state.readingIPA)}
            }.padding(25).disabled(state.busy)
        }
    }
    var settingsView: some View {
        ScrollView{VStack(alignment:.leading,spacing:20){
            card("", "Điều khiển qua điện thoại") {
                Text(state.webStatus).font(.system(size:12))
                if !state.webURL.isEmpty {Text(state.webURL).textSelection(.enabled).font(.system(size:12,design:.monospaced))}
                HStack {
                    Button("Kết nối web với Tailscale"){state.remoteControl?.configureTailscale()}
                    Button("Mở web trên Mac"){NSWorkspace.shared.open(URL(string:"http://127.0.0.1:8793")!)}
                }
                Text("Điện thoại bật Tailscale và mở địa chỉ trên. Dùng chung history và bộ ký trên Mac, không cần đăng nhập. Đóng cửa sổ vẫn giữ app chạy; chọn Thoát để dừng web.").font(.system(size:11)).foregroundColor(.secondary)
            }
            card("", "Transporter") {
                Text("Verify trước bằng ứng dụng Transporter, hiện lỗi/cảnh báo rồi chờ xác nhận riêng mới bấm Chuyển giao. Dùng tài khoản đang đăng nhập trong Transporter.").font(.system(size:12)).foregroundColor(.secondary)
                Text(state.transporterAvailable() ? state.transporterMode().message : "Chưa cài Transporter trên Mac.").font(.system(size:12))
                let permissions=state.transporterPermissions()
                Text("Trợ năng: \(permissions["accessibility"] as? Bool==true ? "Đã nhận":"Chưa nhận") · Đọc Transporter: \(permissions["screenRecording"] as? Bool==true ? "Đã nhận":"Chưa nhận")").font(.system(size:12,weight:.medium))
                Text(permissions["captureMessage"] as? String ?? "").font(.system(size:11)).foregroundColor(.secondary)
                Text("App đang chạy: \(Bundle.main.bundleURL.path)").font(.system(size:10,design:.monospaced)).textSelection(.enabled)
                HStack{Button("Mở Transporter"){TransporterBridge.openApplication()}.disabled(!state.transporterAvailable());Button("Tải lại trạng thái"){state.objectWillChange.send()}}
                HStack {
                    Button("Xin quyền Trợ năng"){TransporterGUI.requestPermissions()}
                    Button("Chọn chia sẻ riêng Transporter"){state.chooseTransporterCapture()}.disabled(state.busy)
                    Button("Kiểm tra điều khiển (không mở IPA)"){state.probeTransporter()}.disabled(state.busy)
                }
                HStack {
                    Button("Mở quyền Trợ năng"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)}
                    Button("Mở quyền Ghi màn hình"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)}
                }
                Text("Chọn Chờ lựa chọn hoặc Xác minh ở mục Khi gói được thêm. Cần quyền Trợ năng và quyền đọc Transporter. Nếu không thêm được vào Ghi màn hình, chọn Chia sẻ riêng Transporter trong bộ chọn macOS; quyền này giữ đến khi thoát app. Hình ảnh chỉ được đọc trên Mac. Mac cần mở khóa; để Transporter ở phía trước khi đang thao tác.").font(.system(size:11)).foregroundColor(.secondary)
            }
            card("", "Quyền trên Mac") {
                Text(state.credentialStatus).font(.system(size:12))
                Button("Mở Quyền truy cập ổ đĩa đầy đủ"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)}
                Text("Trong macOS, thêm GameAccess Studio từ thư mục Applications của bạn và bật quyền nếu cần đọc Desktop/Documents/ổ ngoài. Khi Keychain hỏi quyền dùng chứng chỉ, xác nhận trực tiếp trên Mac. App giữ Mac thức trong lúc ký; macOS vẫn kiểm soát các quyền này.").font(.system(size:11)).foregroundColor(.secondary)
            }
            card("", "Kết nối GameAccess") {
                Text("Chỉ cần cấu hình một lần. App mở trực tiếp, không có màn hình đăng nhập.").font(.system(size:12)).foregroundColor(.secondary)
                TextField("https://dia-chi-gameaccess-cua-ban",text:$state.catalog.settings.apiURL).textFieldStyle(.roundedBorder)
                SecureField("Khóa kết nối quản trị",text:$state.apiKey).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Kiểm tra kết nối"){state.verifyBackend()}.disabled(state.checkingBackend || state.busy)
                    if state.checkingBackend {ProgressView().controlSize(.small);Text("Đang kiểm tra server…").font(.system(size:11)).foregroundColor(.secondary)}
                }
                Text("Dùng backend Studio đi kèm phiên bản này. Khóa kết nối được lưu trong Keychain, không nhúng vào game.").font(.system(size:10)).foregroundColor(.secondary)
            }
            card("", "Thời hạn quản lý game") {
                Text("Mỗi bản build/ký thành công có thời hạn 90 ngày từ lúc hoàn tất. Update thành công đặt lại 90 ngày trên cùng Game ID và key; game đang khóa vẫn giữ khóa.").font(.system(size:12)).foregroundColor(.secondary)
                Text("Không cần API key App Store Connect. Ký lỗi hoặc bấm Đồng bộ không cộng thêm ngày.").font(.system(size:11)).foregroundColor(.secondary)
            }
            card("", "Công cụ của iOS App Signer") {
                Button("Update Apple WWDR Certificate…"){state.repairCertificates()}
                Text("Chỉ chạy khi bạn chọn. Công cụ gốc có thể yêu cầu quyền quản trị của macOS.").font(.system(size:11)).foregroundColor(.secondary)
                HStack{Button("Mở log đầy đủ"){state.openFullLog()};Button("Xuất log…"){state.exportLog()}}
            }
            HStack{Button("Lưu cài đặt"){state.saveSettings()}.buttonStyle(.borderedProminent).controlSize(.large);Spacer();Button("Mở thư mục dữ liệu"){NSWorkspace.shared.open(state.store.directory)}}
            Text("GameAccess Studio sử dụng mã ký iOS App Signer của Daniel Radtke (GPL-3.0). Mã nguồn và thông tin phiên bản upstream đi kèm bộ mã nguồn của app.").font(.system(size:10)).foregroundColor(.secondary).lineSpacing(4)
        }.padding(25).disabled(state.busy)}
    }
    func card<Content:View>(_ number:String,_ title:String,@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:16){HStack(spacing:9){if !number.isEmpty{Text(number).font(.system(size:11,weight:.bold)).foregroundColor(accent).frame(width:23,height:23).background(accent.opacity(0.09)).clipShape(Circle())};Text(title).font(.system(size:15,weight:.semibold))};content()}.padding(21).frame(maxWidth:.infinity,alignment:.leading).background(.white).cornerRadius(14)
    }
    func confirmDelete(_ game:StudioGame){let a=NSAlert();a.messageText="Xóa \(game.name) khỏi history?";a.informativeText=game.managed ? "Game sẽ bị khóa trên server cho mọi bản đã phát hành. File IPA trên Mac vẫn được giữ." : "Xóa mục ký local khỏi history. IPA này chưa có quản lý GameAccess.";a.addButton(withTitle:game.managed ? "Xóa và khóa game" : "Xóa history");a.addButton(withTitle:"Hủy");if a.runModal() == .alertFirstButtonReturn{state.remoteAction("delete",game:game)}}
    func showLog(){state.section="progress"}
    var maintenanceView:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Button {do{try state.autoCleanup()}catch{state.error=error.localizedDescription}} label:{Label("Dọn IPA cũ & xóa tiến độ",systemImage:"trash")}.buttonStyle(.borderedProminent).controlSize(.large).disabled(state.maintenanceBlocked)
                Text("Tự dọn thư mục đầu ra, IPA tải từ Telegram và IPA tạm của app; xóa các mục Telegram đã tải xong khỏi tiến độ. Giữ IPA mới nhất của từng game trong history, đầu vào đang dùng và bản riêng cho Transporter. Game ID và key được giữ nguyên.").font(.callout).foregroundColor(.secondary)
                Text("File cũ được chuyển vào Thùng rác để khôi phục khi cần. Ổ đĩa được giải phóng sau khi dọn Thùng rác. Log đầy đủ vẫn được giữ.").font(.caption).foregroundColor(.secondary)
                if state.cleanupWorking {ProgressView().controlSize(.small)}
                Text(state.cleanupMessage).font(.callout).textSelection(.enabled)
                Divider()
                Text("Nhật ký từ Mac").font(.headline)
                Text(state.logs.isEmpty ? "Chưa có tác vụ.":state.logs.joined(separator:"\n")).font(.system(size:11,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(28)
        }
    }
}

private struct HistoryRenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var error: String?
    @FocusState private var nameFocused: Bool
    let save: (String) throws -> Void

    init(name:String,save:@escaping (String) throws -> Void) {
        _name=State(initialValue:name);self.save=save
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Đổi tên trong history").font(.title2.bold())
            TextField("Tên game",text:$name).textFieldStyle(.roundedBorder).focused($nameFocused)
                .onSubmit {submit()}
            Text("Tên chỉ lưu trong history trên Mac. Game ID, key và thời hạn 90 ngày được giữ nguyên.")
                .font(.callout).foregroundColor(.secondary)
            if let error=error {Text(error).font(.callout).foregroundColor(.red)}
            HStack {
                Spacer()
                Button("Hủy"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("Lưu tên"){submit()}.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:410).onAppear {nameFocused=true}
    }
    private func submit() {
        do {try save(name);dismiss()}catch {self.error=error.localizedDescription}
    }
}
