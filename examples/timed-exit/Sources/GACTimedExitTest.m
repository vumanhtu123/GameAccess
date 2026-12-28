#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <stdlib.h>
#if !GAC_HOST_TEST
#import <UIKit/UIKit.h>
#endif

// An explicit self-exit test for an owner-authorized app. No network, hooks,
// memory faults, or changes outside this app's own Application Support folder.
@interface GACTimedExitEngine : NSObject
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic,copy) NSString *testID;
@property(nonatomic,strong) NSURL *stateURL;
@property(nonatomic,strong) dispatch_queue_t queue;
@property(nonatomic,strong) dispatch_source_t timer;
@property(nonatomic) BOOL latched;
@property(nonatomic) BOOL stopping;
- (instancetype)initWithConfig:(NSDictionary *)config directory:(NSURL *)directory;
- (void)start;
@end

@implementation GACTimedExitEngine
- (instancetype)initWithConfig:(NSDictionary *)config directory:(NSURL *)directory {
    self=[super init]; if(!self)return nil;
    id value=config[@"ExpiresAtUnix"],identifier=config[@"TestID"];
    if(![config[@"Enabled"] boolValue] || ![value isKindOfClass:NSNumber.class] ||
       !isfinite([value doubleValue]) || [value doubleValue]<=0 || [value doubleValue]>4102444800.0 ||
       ![identifier isKindOfClass:NSString.class] || ![identifier length] || [identifier length]>80)return nil;
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"];
    if([identifier rangeOfCharacterFromSet:allowed.invertedSet].location!=NSNotFound)return nil;
    _deadline=[value doubleValue]; _testID=[identifier copy];
    _queue=dispatch_queue_create("com.gameaccess.timed-exit-test",DISPATCH_QUEUE_SERIAL);
    _stateURL=[directory URLByAppendingPathComponent:[_testID stringByAppendingString:@".plist"]];
    NSDictionary *saved=[NSDictionary dictionaryWithContentsOfURL:_stateURL];
    _latched=[saved[@"TestID"] isEqualToString:_testID] && [saved[@"Expired"] boolValue];
    return self;
}
- (BOOL)saveState:(BOOL)expired {
    NSError *error=nil;
    NSURL *directory=[self.stateURL URLByDeletingLastPathComponent];
    if(![[NSFileManager defaultManager] createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&error]){
        NSLog(@"[GACTimedExitTest] Cannot create state directory: %@",error.localizedDescription);return NO;
    }
    NSDictionary *state=@{@"TestID":self.testID,@"DeadlineUnix":@(self.deadline),@"Expired":@(expired),@"UpdatedAtUnix":@([NSDate date].timeIntervalSince1970)};
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:state format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    BOOL ok=data && [data writeToURL:self.stateURL options:NSDataWritingAtomic error:&error];
    if(!ok)NSLog(@"[GACTimedExitTest] Cannot persist state: %@",error.localizedDescription);
    return ok;
}
- (void)evaluateAndArm {
    if(self.stopping)return;
    NSTimeInterval now=[NSDate date].timeIntervalSince1970;
    if(self.latched || now>=self.deadline){
        self.stopping=YES;self.latched=YES;
        [self saveState:YES]; // Synchronous atomic write before exiting.
        NSLog(@"[GACTimedExitTest] Deadline reached; ending this app process.");
        _Exit(EXIT_SUCCESS);
    }
    [self saveState:NO];
    if(self.timer){dispatch_source_cancel(self.timer);self.timer=nil;}
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,self.queue);
    self.timer=timer;
    __weak GACTimedExitEngine *weakSelf=self;
    dispatch_source_set_event_handler(timer,^{[weakSelf evaluateAndArm];});
    struct timespec when;
    when.tv_sec=(time_t)floor(self.deadline);
    when.tv_nsec=(long)((self.deadline-floor(self.deadline))*NSEC_PER_SEC);
    dispatch_source_set_timer(timer,dispatch_walltime(&when,0),DISPATCH_TIME_FOREVER,10*NSEC_PER_MSEC);
    dispatch_resume(timer);
}
- (void)start {
    dispatch_async(self.queue,^{@autoreleasepool{[self evaluateAndArm];}});
}
@end

#if !GAC_HOST_TEST
__attribute__((constructor)) static void GACLoadTimedExitTest(void) {
    @autoreleasepool {
        NSURL *url=[[NSBundle mainBundle] URLForResource:@"GACTimedExitTest" withExtension:@"plist"];
        NSDictionary *config=url?[NSDictionary dictionaryWithContentsOfURL:url]:nil;
        if(!config)return;
        dispatch_async(dispatch_get_main_queue(),^{
            static GACTimedExitEngine *engine;
            NSURL *support=[[[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
            if(!support)return;
            engine=[[GACTimedExitEngine alloc] initWithConfig:config directory:[support URLByAppendingPathComponent:@"GameAccessTimedExitTest" isDirectory:YES]];
            if(!engine)return;
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *notification){[engine start];}];
            [engine start];
        });
    }
}
#endif
