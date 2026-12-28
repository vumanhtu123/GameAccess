#define GAC_HOST_TEST 1
#import "../Sources/GACTimedExitTest.m"
int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if(argc!=4)return 64;
        NSDictionary *config=@{@"Enabled":@YES,@"TestID":[NSString stringWithUTF8String:argv[3]],@"ExpiresAtUnix":@(strtod(argv[2],NULL))};
        static GACTimedExitEngine *engine;
        engine=[[GACTimedExitEngine alloc] initWithConfig:config directory:[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES]];
        if(!engine)return 65;
        [engine start];
    }
    dispatch_main();
}
