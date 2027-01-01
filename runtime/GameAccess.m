// GameAccess runtime. The client uses a per-game credential, never the admin key.
#import <UIKit/UIKit.h>
#import "GACCheckPolicy.h"
#import "GACLaunchPolicy.h"
#import <mach/mach_time.h>
static NSDictionary *GACConfig;
static UIWindow *GACWindow;
static GACCheckPolicy GACPolicy;
static GACLaunchPolicy GACLaunch;
static UILabel *GACMessage;
static UIButton *GACRetry;
static NSTimer *GACCountdown;
static NSTimer *GACExpiryTimer;
static BOOL GACRetryAutomatically;
static NSString *GACLastMessage;
static void GACCheck(void);
static void GACRefreshRetry(void);
static void GACHandleActive(void);
static double GACNow(void){return NSDate.date.timeIntervalSinceReferenceDate;}
static double GACSessionNow(void){
    static mach_timebase_info_data_t scale;static dispatch_once_t once;
    dispatch_once(&once,^{mach_timebase_info(&scale);});
    return (double)mach_continuous_time()*(double)scale.numer/(double)scale.denom/1e9;
}
static BOOL GACIsActive(void){return UIApplication.sharedApplication.applicationState==UIApplicationStateActive;}
static void GACStopCountdown(void){[GACCountdown invalidate];GACCountdown=nil;}

@interface GACGate : UIViewController
@end
@implementation GACGate
- (void)retry { GACCheck(); }
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=[UIColor colorWithWhite:0.06 alpha:1];
    UILabel *title=[UILabel new]; title.text=@"GameAccess"; title.textColor=UIColor.whiteColor; title.font=[UIFont boldSystemFontOfSize:28];
    GACMessage=[UILabel new]; GACMessage.textColor=UIColor.lightGrayColor; GACMessage.numberOfLines=0; GACMessage.textAlignment=NSTextAlignmentCenter;
    GACRetry=[UIButton buttonWithType:UIButtonTypeSystem]; [GACRetry setTitle:@"Kiểm tra lại" forState:UIControlStateNormal];
    [GACRetry addTarget:self action:@selector(retry) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[title,GACMessage,GACRetry]];
    stack.axis=UILayoutConstraintAxisVertical;stack.spacing=24;stack.alignment=UIStackViewAlignmentCenter;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],[stack.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:0.8]]];
}
@end
static void GACShow(NSString *message) {
    NSCAssert(NSThread.isMainThread,@"main thread");
    if(!GACWindow){
        if(@available(iOS 13.0,*)){
            for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
                if([scene isKindOfClass:UIWindowScene.class] && scene.activationState==UISceneActivationStateForegroundActive){GACWindow=[[UIWindow alloc] initWithWindowScene:(UIWindowScene*)scene];break;}
            }
        }
        if(!GACWindow)GACWindow=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        GACWindow.windowLevel=UIWindowLevelAlert+100;GACWindow.rootViewController=[GACGate new];
        [GACWindow.rootViewController loadViewIfNeeded];
    }
    GACWindow.hidden=NO;GACMessage.text=message;GACRefreshRetry();
}
static void GACRefreshRetry(void) {
    const NSInteger seconds=(NSInteger)ceil(GACPolicyWait(&GACPolicy,GACNow()));
    GACRetry.enabled=!GACPolicy.inFlight && seconds==0;
    NSString *title=GACPolicy.inFlight ? @"Đang kiểm tra…" : seconds>0 ? [NSString stringWithFormat:@"Thử lại sau %lds",(long)seconds] : @"Kiểm tra lại";
    [GACRetry setTitle:title forState:UIControlStateNormal];
    if(!GACIsActive() || GACWindow.hidden || GACPolicy.inFlight || (seconds==0 && !GACRetryAutomatically)){GACStopCountdown();return;}
    if(!GACCountdown){
        GACCountdown=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
            BOOL retry=GACRetryAutomatically && GACIsActive() && !GACWindow.hidden && GACPolicyWait(&GACPolicy,GACNow())<=0;
            GACRefreshRetry();
            if(retry)GACCheck();
        }];
    }
}
static void GACScheduleExpiry(void) {
    [GACExpiryTimer invalidate];GACExpiryTimer=nil;
    double remaining=fmax(0,GACLaunch.deadline-GACSessionNow());
    GACExpiryTimer=[NSTimer timerWithTimeInterval:fmax(0.01,remaining) repeats:NO block:^(NSTimer *timer){
        GACExpiryTimer=nil;
        if(GACLaunchHasPermission(&GACLaunch,GACSessionNow())){GACScheduleExpiry();return;}
        GACRetryAutomatically=NO;GACStopCountdown();
        GACLastMessage=@"Bản game này đã hết hạn hoặc ngừng phát hành.";
        if(GACIsActive())GACShow(GACLastMessage);
    }];
    [NSRunLoop.mainRunLoop addTimer:GACExpiryTimer forMode:NSRunLoopCommonModes];
}
static void GACHandleActive(void) {
    NSCAssert(NSThread.isMainThread,@"main thread");
    if(!GACIsActive())return;
    switch(GACLaunchOnActive(&GACLaunch,GACSessionNow())) {
        case GACLaunchNoWork:return;
        case GACLaunchStartCheck:GACCheck();return;
        case GACLaunchExpired:
            GACRetryAutomatically=NO;
            GACLastMessage=@"Bản game này đã hết hạn hoặc ngừng phát hành.";
            break;
        case GACLaunchShowGate:break;
    }
    GACShow(GACLastMessage?:@"Đang kiểm tra quyền sử dụng…");
}
static double GACRetryDelay(NSHTTPURLResponse *response,NSDictionary *result) {
    double delay=0;
    id json=result[@"retry_after"];
    if([json isKindOfClass:NSNumber.class])delay=[json doubleValue];
    NSString *header=[response valueForHTTPHeaderField:@"Retry-After"];
    if(header){
        NSScanner *scanner=[NSScanner scannerWithString:header];double seconds;
        if([scanner scanDouble:&seconds] && scanner.isAtEnd)delay=fmax(delay,seconds);
        else {
            NSDateFormatter *formatter=[NSDateFormatter new];formatter.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];formatter.dateFormat=@"EEE, dd MMM yyyy HH:mm:ss z";
            NSDate *date=[formatter dateFromString:header];if(date)delay=fmax(delay,date.timeIntervalSinceNow);
        }
    }
    return isfinite(delay) ? fmax(0,delay) : 0;
}
static void GACCheck(void){
    NSCAssert(NSThread.isMainThread,@"main thread");
    if(!GACIsActive() || GACPolicy.inFlight)return;
    double now=GACNow();
    if(GACLaunchHasPermission(&GACLaunch,GACSessionNow()))return;
    if(!GACPolicyBegin(&GACPolicy,now)){GACRetryAutomatically=YES;GACShow(GACLastMessage?:@"Đang chờ lượt kiểm tra tiếp theo…");return;}
    GACRetryAutomatically=NO;GACShow(@"Đang kiểm tra quyền sử dụng…");
    NSString *origin=GACConfig[@"APIBaseURL"];
    NSURL *url=[NSURL URLWithString:[origin stringByAppendingString:@"/api/v1/check"]];
    BOOL local=[url.host isEqualToString:@"127.0.0.1"]||[url.host isEqualToString:@"localhost"];
    if(!url || (![[url scheme] isEqualToString:@"https"] && !local)) {
        GACPolicyFinish(&GACPolicy,GACNow(),false,false,0,0,0);
        GACLastMessage=@"Cấu hình kết nối không hợp lệ. Vui lòng liên hệ Telegram @atus176.";GACShow(GACLastMessage);return;
    }
    NSDictionary *body=@{@"customer_id":GACConfig[@"CustomerID"]?:@"",@"game_id":GACConfig[@"GameID"]?:@"",@"bundle_id":NSBundle.mainBundle.bundleIdentifier?:@"",@"game_token":GACConfig[@"GameToken"]?:@""};
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    req.HTTPMethod=@"POST";[req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];req.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    NSURLSessionConfiguration *sessionConfig=NSURLSessionConfiguration.ephemeralSessionConfiguration;sessionConfig.URLCache=nil;
    NSURLSession *session=[NSURLSession sessionWithConfiguration:sessionConfig];
    double requestStarted=GACSessionNow();
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        id object=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        NSDictionary *result=[object isKindOfClass:NSDictionary.class]?object:nil;
        NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class]?(NSHTTPURLResponse*)response:nil;
        BOOL valid=!error && http.statusCode==200 && [result[@"allowed"] isKindOfClass:NSNumber.class];
        BOOL allowed=valid && [result[@"allowed"] boolValue];
        double serverTime=[result[@"server_time"] isKindOfClass:NSNumber.class]?[result[@"server_time"] doubleValue]:0;
        double expiry=[result[@"expires_at"] isKindOfClass:NSNumber.class]?[result[@"expires_at"] doubleValue]:0;
        double declared=[result[@"lease_seconds"] isKindOfClass:NSNumber.class]?[result[@"lease_seconds"] doubleValue]:0;
        if(allowed && (serverTime<=0 || !isfinite(serverTime) || !isfinite(expiry) || !isfinite(declared) || declared<=0)){valid=NO;allowed=NO;}
        double serverLease=fmin(GACMinimumCheckInterval,fmax(0,fmin(declared,expiry-serverTime)));
        double retry=http.statusCode==429||http.statusCode>=500 ? GACRetryDelay(http,result) : 0;
        dispatch_async(dispatch_get_main_queue(),^{
            double processed=GACNow(),sessionNow=GACSessionNow(),elapsed=fmax(0,sessionNow-requestStarted);
            BOOL expiredInTransit=allowed && expiry-serverTime<=elapsed;
            BOOL stale=allowed && serverLease<=elapsed && !expiredInTransit;
            BOOL transient=!valid || stale;
            double remaining=fmax(0,serverLease-elapsed);
            GACPolicyFinish(&GACPolicy,processed,allowed&&!expiredInTransit&&!stale,transient,remaining,retry,transient?arc4random_uniform(4):0);
            GACRetryAutomatically=transient;
            if(GACPolicyHasPermission(&GACPolicy,processed) && GACLaunchAuthorize(&GACLaunch,sessionNow,fmax(0,expiry-serverTime-elapsed))){
                GACRetryAutomatically=NO;GACLastMessage=nil;GACWindow.hidden=YES;GACStopCountdown();GACScheduleExpiry();return;
            }
            NSString *reason=[result[@"reason"] isKindOfClass:NSString.class]?result[@"reason"]:nil;
            if(http.statusCode==429)GACLastMessage=@"Đã kiểm tra quá nhiều lần. Vui lòng chờ lượt tiếp theo.";
            else if(transient)GACLastMessage=@"Chưa kết nối được máy chủ. App sẽ thử lại sau thời gian chờ.";
            else if(expiredInTransit||[reason isEqualToString:@"expired"]||[reason isEqualToString:@"game_deleted"])GACLastMessage=@"Bản game này đã hết hạn hoặc ngừng phát hành.";
            else if([reason isEqualToString:@"pending_release"])GACLastMessage=@"Bản game đang chờ đồng bộ sau khi build thành công.";
            else GACLastMessage=GACConfig[@"SupportText"]?:@"Game đã bị khóa. Vui lòng liên hệ Telegram @atus176.";
            if(GACIsActive())GACShow(GACLastMessage);
        });[session finishTasksAndInvalidate];
    }] resume];
}
__attribute__((constructor)) static void GACStart(void){
    @autoreleasepool {
        NSString *path=[NSBundle.mainBundle pathForResource:@"GameAccess" ofType:@"plist"];
        GACConfig=[NSDictionary dictionaryWithContentsOfFile:path];if(!GACConfig)return;
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){GACHandleActive();}];
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){GACStopCountdown();}];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){GACStopCountdown();}];
        dispatch_async(dispatch_get_main_queue(),^{GACHandleActive();});
    }
}
