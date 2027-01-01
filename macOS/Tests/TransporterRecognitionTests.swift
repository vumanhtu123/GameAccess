import AppKit

@main struct TransporterRecognitionTests {
    static func main() throws {
        func word(_ text:String,_ x:Double=120,_ y:Double=140)->TransporterText {TransporterText(text:text,rect:CGRect(x:x,y:y,width:130,height:12))}
        let version=word("1.2.3 (45)")
        let ready=[version,word("CHUYỂN GIAO",600,150),word("Các mục sau đây đã sẵn sàng để chuyển giao trực tiếp lên App Store Connect.",100,80)]
        let notVerified=try TransporterRecognition.row(ready,version:"1.2.3",build:"45");precondition(!notVerified.passed)
        let passed=try TransporterRecognition.row([version,word("Đã xác minh trên 31/12/2026",120,168)],version:"1.2.3",build:"45")
        precondition(passed.passed && !passed.failed && !passed.warnings)
        let warnings=try TransporterRecognition.row([version,word("Đã xác minh với 2 cảnh báo trên 31/12/2026",120,168)],version:"1.2.3",build:"45")
        precondition(warnings.passed && warnings.warnings)
        let failed=try TransporterRecognition.row([version,word("Xác minh thất bại lúc 12:00",120,168)],version:"1.2.3",build:"45")
        precondition(failed.failed && !failed.passed)
        let working=try TransporterRecognition.row([version,word("ĐANG XÁC MINH ỨNG DỤNG",120,168)],version:"1.2.3",build:"45")
        precondition(working.working && !working.passed)
        print("PASS: real localized status formats distinguish unverified, working, passed, warnings and failure")
        do{_=try TransporterRecognition.row([version,word("1.2.3 (45)",120,300)],version:"1.2.3",build:"45");fatalError("duplicate accepted")}catch{}
        do{_=try TransporterRecognition.row([version],version:"1.2.3",build:"46");fatalError("wrong build accepted")}catch{}
        do{_=try TransporterRecognition.exact([word("DELIVER"),word("DELIVER",120,400)],["DELIVER"]);fatalError("ambiguous delivery accepted")}catch{}
        let reveal=try TransporterRecognition.exact([word("Hiển thị trong Finder")],["Hiển thị trong Finder","Show in Finder"]);precondition(reveal.text=="Hiển thị trong Finder")
        print("PASS: wrong or duplicate builds and ambiguous menu/delivery targets fail closed")
        let width=840,height=640
        func bitmap(_ centers:[CGPoint],blue:Bool=false)->CGImage {
            var data=[UInt8](repeating:255,count:width*height*4)
            for center in centers {for y in Int(center.y)-2...Int(center.y)+2 {for x in Int(center.x)-2...Int(center.x)+2 where hypot(Double(x)-center.x,Double(y)-center.y)<=2 {
                let i=(y*width+x)*4;data[i]=blue ? 10:50;data[i+1]=blue ? 135:50;data[i+2]=blue ? 245:50
            }}}
            return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),provider:CGDataProvider(data:Data(data) as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
        }
        for blue in [false,true] {
            let image=bitmap([CGPoint(x:770,y:151),CGPoint(x:778,y:151),CGPoint(x:786,y:151)],blue:blue)
            let point=try TransporterRecognition.ellipsis(image,row:passed,origin:.zero,window:CGRect(x:0,y:0,width:840,height:640))
            precondition(abs(point.x-778)<1 && abs(point.y-151)<1)
        }
        do{_=try TransporterRecognition.ellipsis(bitmap([]),row:passed,origin:.zero,window:CGRect(x:0,y:0,width:840,height:640));fatalError("missing dots accepted")}catch{}
        print("PASS: menu location comes from pixels of the identified row, supports hover blue, and rejects missing targets")
        precondition(TransporterCapturePolicy.permits(applicationStyle:true,bundleIDs:["com.apple.TransporterApp"]))
        for ids in [[],["vn.gameaccess.studio"],["com.apple.finder"],["com.apple.TransporterApp","com.apple.finder"],["com.apple.TransporterApp","com.apple.TransporterApp"]] {
            precondition(!TransporterCapturePolicy.permits(applicationStyle:true,bundleIDs:ids))
        }
        precondition(!TransporterCapturePolicy.permits(applicationStyle:false,bundleIDs:["com.apple.TransporterApp"]))
        print("PASS: picker grants accept only one Transporter application, rejecting display/window modes, self, Finder, duplicates and other apps")
        print("Transporter recognition: 4 groups passed; no GUI events or Apple requests")
    }
}
