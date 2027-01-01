import Foundation

@main struct IPAReviewTests {
    static func main() throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1]).resolvingSymlinksInPath()
        let source=root.appendingPathComponent("signed-fixture.ipa")
        let package=try IPAPackage.extract(source,into:root.appendingPathComponent("Expected"))
        var game=StudioGame.make(name:"Review Fixture",bundleID:package.bundle)
        game.recordSuccessfulBuild(version:package.version,build:package.build,output:source.path)
        game.locked=true
        let before=game,store=try CatalogStore(directory:root.appendingPathComponent("Catalog"))
        let review=try IPAReviewService.prepare(game,root:store.directory)
        precondition(review.version==package.version && review.build==package.build && review.bundleID==package.bundle && review.bytes>0)
        var catalog=Catalog();catalog.games=[game];catalog.ipaReview=review;try store.save(catalog)
        let saved=try store.load();precondition(saved.ipaReview==review && saved.games.count==1)
        precondition(saved.games[0].id==before.id && saved.games[0].builtAt==before.builtAt && saved.games[0].expiresAt==before.expiresAt && saved.games[0].locked)
        print("PASS: signed IPA metadata/signature verified; review survives restart without changing game ID, lock or 90-day expiry")
        let frozen=try IPAReviewService.validate(review,game:game,root:store.directory)
        let original=try Data(contentsOf:source)
        try Data("different source after review".utf8).write(to:source)
        let stillFrozen=try IPAReviewService.validate(review,game:game,root:store.directory)
        precondition(stillFrozen==frozen && (try? Data(contentsOf:frozen))==original)
        try original.write(to:source)
        print("PASS: replacing the output path cannot change the separate reviewed IPA sent to Transporter")
        let folders=try FileManager.default.contentsOfDirectory(at:store.directory.appendingPathComponent("Transporter Reviews"),includingPropertiesForKeys:nil).count
        for field in ["version","build","bundle"] {
            var wrong=game
            if field=="version" {wrong.signedVersion="99.0"}
            if field=="build" {wrong.signedBuild="999"}
            if field=="bundle" {wrong.bundleID="vn.gameaccess.wrong"}
            do {_ = try IPAReviewService.prepare(wrong,root:store.directory);fatalError("mismatch accepted")}catch{}
        }
        let remaining=try FileManager.default.contentsOfDirectory(at:store.directory.appendingPathComponent("Transporter Reviews"),includingPropertiesForKeys:nil).count
        precondition(remaining==folders)
        print("PASS: mismatched Version, Build and Bundle ID rejected; incomplete review copies cleaned up")
        var changed=game;changed.recordSuccessfulBuild(version:game.signedVersion,build:game.signedBuild,output:game.outputPath,at:game.builtAt!)
        do {_ = try IPAReviewService.validate(review,game:changed,root:store.directory);fatalError("stale build accepted")}catch{}
        changed=game;changed.deleted=true
        do {_ = try IPAReviewService.validate(review,game:changed,root:store.directory);fatalError("deleted game accepted")}catch{}
        changed=game;changed.expiresAt=Date().addingTimeInterval(-1)
        do {_ = try IPAReviewService.validate(review,game:changed,root:store.directory);fatalError("expired game accepted")}catch{}
        print("PASS: Update, deletion and expiry invalidate old upload confirmations")
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:frozen.path)
        try Data("tampered reviewed IPA".utf8).write(to:frozen)
        do {_ = try IPAReviewService.validate(review,game:game,root:store.directory);fatalError("tampered copy accepted")}catch{}
        var unsafe=review;unsafe.fileName="../../elsewhere.ipa"
        do {_ = try IPAReviewService.file(unsafe,root:store.directory);fatalError("unsafe path accepted")}catch{}
        print("PASS: altered review contents and path traversal rejected before handoff")
        print("IPA review: 5 groups passed; no Transporter launch or upload performed")
    }
}
