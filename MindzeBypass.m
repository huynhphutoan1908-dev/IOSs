#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static BOOL hook_isAuthorized(id self, SEL _cmd) {
    return YES;
}

static void hook_protectHostFunction(id self, SEL _cmd, id arg) {
    // No-op
}

static void hook_performAuthorized(id self, SEL _cmd, id arg1, void (^work)(void), void (^denied)(void)) {
    if (work) {
        work();
    }
}

static id (*orig_dataTaskWithRequest)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)) = NULL;
static id hook_dataTaskWithRequest(id self, SEL _cmd, NSURLRequest *request, void (^completionHandler)(NSData *, NSURLResponse *, NSError *)) {
    NSString *urlStr = request.URL.absoluteString ?: @"";
    // Let appledb / ipsw.me pass through if needed, mock everything else (auth/license/uid)
    if (![urlStr containsString:@"appledb.dev"] && ![urlStr containsString:@"ipsw.me"]) {
        if (completionHandler) {
            NSDictionary *mockJson = @{
                @"ok": @YES,
                @"success": @YES,
                @"authorized": @YES,
                @"valid": @YES,
                @"status": @"AUTH_OK",
                @"code": @"AUTH_OK",
                @"session_verified": @YES,
                @"license_granted": @YES,
                @"expired": @NO,
                @"msg": @"OK"
            };
            NSData *data = [NSJSONSerialization dataWithJSONObject:mockJson options:0 error:nil];
            NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:request.URL
                                                                  statusCode:200
                                                                 HTTPVersion:@"HTTP/1.1"
                                                                headerFields:@{@"Content-Type": @"application/json"}];
            void (^cb)(NSData *, NSURLResponse *, NSError *) = [completionHandler copy];
            dispatch_async(dispatch_get_main_queue(), ^{
                cb(data, resp, nil);
            });
        }
        // Return a dummy task that responds to resume/cancel safely
        return orig_dataTaskWithRequest(self, _cmd, [NSURLRequest requestWithURL:[NSURL URLWithString:@"about:blank"]], nil);
    }
    return orig_dataTaskWithRequest(self, _cmd, request, completionHandler);
}

__attribute__((constructor))
static void init_mindze_bypass(void) {
    @autoreleasepool {
        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mAuth = class_getClassMethod(apiClient, sel_registerName("isAuthorized"));
            if (mAuth) method_setImplementation(mAuth, (IMP)hook_isAuthorized);

            Method mProtect = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtect) method_setImplementation(mProtect, (IMP)hook_protectHostFunction);

            Method mPerform = class_getClassMethod(apiClient, sel_registerName("performAuthorized:work:denied:"));
            if (mPerform) method_setImplementation(mPerform, (IMP)hook_performAuthorized);
        }

        Class sessionCls = objc_getClass("NSURLSession");
        if (sessionCls) {
            Method mTask = class_getInstanceMethod(sessionCls, sel_registerName("dataTaskWithRequest:completionHandler:"));
            if (mTask) {
                orig_dataTaskWithRequest = (id (*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)))method_getImplementation(mTask);
                method_setImplementation(mTask, (IMP)hook_dataTaskWithRequest);
            }
        }
    }
}
