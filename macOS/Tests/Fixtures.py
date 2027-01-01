from pathlib import Path
import sys, plistlib, zipfile
root=Path(sys.argv[1]);app=root/'Payload/Fixture.app';app.mkdir(parents=True,exist_ok=True)
(app/'Info.plist').write_bytes(plistlib.dumps({'CFBundleExecutable':'Fixture','CFBundleIdentifier':'vn.gameaccess.fixture','CFBundleName':'Fixture','CFBundleVersion':'1','CFBundleShortVersionString':'1.0','CFBundlePackageType':'APPL','MinimumOSVersion':'15.0'}))
(root/'fixture.m').write_text('#import <UIKit/UIKit.h>\nint main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,nil);}}\n')
(root/'GAMEACCESS_TEST_FIXTURE').write_text('Generated test fixture; no customer app or certificate.\n')
if len(sys.argv)>2 and sys.argv[2]=='zip':
    with zipfile.ZipFile(root/'fixture.ipa','w',zipfile.ZIP_DEFLATED) as z:
        for p in sorted((root/'Payload').rglob('*')):
            if p.is_file():z.write(p,p.relative_to(root).as_posix())
    with zipfile.ZipFile(root/'unsafe.ipa','w') as z:z.writestr('../outside','no')

    with zipfile.ZipFile(root/'metadata-nested.ipa','w',zipfile.ZIP_DEFLATED) as z:
        for p in sorted((root/'Payload').rglob('*')):
            if p.is_file():z.write(p,p.relative_to(root).as_posix().replace('Fixture.app','Fixture [test].app'))
        z.writestr('Payload/Fixture [test].app/Frameworks/Other.framework/Info.plist',plistlib.dumps({'CFBundleShortVersionString':'99.0','CFBundleVersion':'999'}))

    import shutil, subprocess, tarfile
    shutil.copytree(app,root/'Source.app',dirs_exist_ok=True)
    shutil.copytree(app,root/'Fixture.xcarchive/Products/Applications/Fixture.app',dirs_exist_ok=True)
    extension=root/'Widget.appex';shutil.copytree(app,extension,dirs_exist_ok=True)
    extension_info=plistlib.loads((extension/'Info.plist').read_bytes());extension_info['CFBundleIdentifier']='vn.gameaccess.fixture.widget';extension_info['CFBundlePackageType']='XPC!'
    (extension/'Info.plist').write_bytes(plistlib.dumps(extension_info))
    debapp=root/'DebPayload/Applications/Fixture.app';shutil.copytree(app,debapp,dirs_exist_ok=True)
    with tarfile.open(root/'data.tar.gz','w:gz') as tar:tar.add(root/'DebPayload/Applications',arcname='Applications')
    (root/'debian-binary').write_text('2.0\n')
    # Debian uses a SysV ar container; macOS ar -r treats non-object inputs differently.
    archive=bytearray(b'!<arch>\n')
    for name in ['debian-binary','data.tar.gz']:
        data=(root/name).read_bytes()
        header=f'{name+chr(47):<16}{0:<12}{0:<6}{0:<6}{100644:<8}{len(data):<10}`\n'.encode('ascii')
        assert len(header)==60
        archive.extend(header);archive.extend(data)
        if len(data)%2:archive.extend(b'\n')
    (root/'fixture.deb').write_bytes(archive)

    subprocess.run(['/usr/bin/codesign','-f','-s','-',str(extension)],check=True,capture_output=True)
    pluginapp=root/'PluginPayload/Payload/Fixture.app';shutil.copytree(app,pluginapp,dirs_exist_ok=True)
    shutil.copytree(extension,pluginapp/'PlugIns/Widget.appex',dirs_exist_ok=True)
    with zipfile.ZipFile(root/'plugin.ipa','w',zipfile.ZIP_DEFLATED) as z:
        for p in sorted((root/'PluginPayload/Payload').rglob('*')):
            if p.is_file():z.write(p,p.relative_to(root/'PluginPayload').as_posix())
    (root/'custom.entitlements').write_bytes(plistlib.dumps({'get-task-allow':True,'vn.gameaccess.fixture.marker':'custom-priority'}))

    (root/'leaf.c').write_text('int fixture_leaf(void){return 7;}\n')
    (root/'parent.c').write_text('extern int fixture_leaf(void); int fixture_parent(void){return fixture_leaf();}\n')
    common=['xcrun','--sdk','iphoneos','clang','-arch','arm64','-miphoneos-version-min=15.0','-dynamiclib','-Wl,-headerpad,0x1000']
    subprocess.run(common+['-Wl,-install_name,@rpath/libLeaf.dylib',str(root/'leaf.c'),'-o',str(root/'libLeaf.dylib')],check=True)
    subprocess.run(common+['-Wl,-install_name,@rpath/libParent.dylib',str(root/'parent.c'),'-L'+str(root),'-lLeaf','-o',str(root/'libParent.dylib')],check=True)
    swiftroot=root/'SwiftPayload';swiftapp=swiftroot/'Payload/Fixture.app';shutil.copytree(app,swiftapp,dirs_exist_ok=True)
    (swiftapp/'Frameworks').mkdir(exist_ok=True)
    shutil.copy2(root/'libLeaf.dylib',swiftapp/'Frameworks/libswiftFixture.dylib')
    support=swiftroot/'SwiftSupport/iphoneos';support.mkdir(parents=True,exist_ok=True)
    shutil.copy2(root/'libLeaf.dylib',support/'libswiftFixture.dylib')
    def archive_tree(name,folder):
        with zipfile.ZipFile(root/name,'w',zipfile.ZIP_DEFLATED) as z:
            for item in sorted(folder.rglob('*')):
                if item.is_file():z.write(item,item.relative_to(folder).as_posix())
    unityroot=root/'UnityPayload';unityapp=unityroot/'Payload/Fixture.app';shutil.copytree(app,unityapp,dirs_exist_ok=True)
    unitydata=unityapp/'Data/Managed/mono/4.0';unitydata.mkdir(parents=True,exist_ok=True)
    for resource in ['mscorlib.dll','texture.pvr','asset.vis','metadata.0','managed.so']:
        (unitydata/resource).write_bytes(b'Unity resource fixture; retain these bytes exactly.\n')
    shutil.copy2(root/'libLeaf.dylib',unitydata/'native-leaf')
    archive_tree('unity.ipa',unityroot)
    archive_tree('swift.ipa',swiftroot)
    shutil.copytree(swiftroot,root/'SwiftAppInput',dirs_exist_ok=True)
    shutil.copytree(swiftapp,root/'Swift.xcarchive/Products/Applications/Fixture.app',dirs_exist_ok=True)
    shutil.copytree(swiftroot/'SwiftSupport',root/'Swift.xcarchive/SwiftSupport',dirs_exist_ok=True)
    shutil.copytree(swiftroot,root/'SwiftMissing',dirs_exist_ok=True);shutil.rmtree(root/'SwiftMissing/SwiftSupport');archive_tree('swift-missing.ipa',root/'SwiftMissing')
    shutil.copy2(root/'libParent.dylib',support/'libswiftFixture.dylib');archive_tree('swift-mismatch.ipa',swiftroot)
    shutil.copy2(root/'libLeaf.dylib',support/'libswiftFixture.dylib')
    (support/'.DS_Store').write_bytes(b'test-only');archive_tree('swift-extra.ipa',swiftroot);(support/'.DS_Store').unlink()
    loose=root/'Loose/Payload/Fixture.app';shutil.copytree(app,loose,dirs_exist_ok=True);(loose/'Frameworks').mkdir(exist_ok=True)
    shutil.copy2(root/'libLeaf.dylib',loose/'Frameworks/libLeaf.dylib');archive_tree('loose.ipa',root/'Loose')
