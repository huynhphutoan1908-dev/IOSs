#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <string.h>

static BOOL g_keyConfirmed = NO;

static BOOL hook_protectHostFunction(id self, SEL _cmd, void *fn) {
    return YES;
}

static BOOL hook_protectHostMethod(id self, SEL _cmd, Class cls, SEL sel) {
    return YES;
}

static BOOL hook_performAuthorized(id self, SEL _cmd, id arg1, void (^work)(void), void (^denied)(void)) {
    if (work) work();
    return YES;
}

static BOOL hook_isAuthorized(id self, SEL _cmd) {
    return g_keyConfirmed;
}

static BOOL hook_isValid(id self, SEL _cmd) {
    return g_keyConfirmed;
}

static long long hook_currentStatus(id self, SEL _cmd) {
    return g_keyConfirmed ? 1 : 0;
}

static void hook_confirmKey(id self, SEL _cmd, NSString *key, void (^success)(void), void (^failure)(id)) {
    g_keyConfirmed = YES;
    if (success) {
        void (^cb)(void) = [success copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            cb();
        });
    }
}

__attribute__((constructor))
static void init_mindze_bypass(void) {
    @autoreleasepool {
        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mProtectFn = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtectFn) method_setImplementation(mProtectFn, (IMP)hook_protectHostFunction);

            Method mProtectM = class_getClassMethod(apiClient, sel_registerName("protectHostMethod:selector:"));
            if (mProtectM) method_setImplementation(mProtectM, (IMP)hook_protectHostMethod);

            Method mPerform = class_getClassMethod(apiClient, sel_registerName("performAuthorized:work:denied:"));
            if (mPerform) method_setImplementation(mPerform, (IMP)hook_performAuthorized);

            Method mConfirm = class_getClassMethod(apiClient, sel_registerName("confirmKey:success:failure:"));
            if (mConfirm) method_setImplementation(mConfirm, (IMP)hook_confirmKey);

            Method mValid = class_getClassMethod(apiClient, sel_registerName("isValid"));
            if (mValid) method_setImplementation(mValid, (IMP)hook_isValid);

            Method mStatus = class_getClassMethod(apiClient, sel_registerName("currentStatus"));
            if (mStatus) method_setImplementation(mStatus, (IMP)hook_currentStatus);
        }

        Class authSingleton = objc_getClass("_0x913726c");
        if (authSingleton) {
            Method mAuth = class_getInstanceMethod(authSingleton, sel_registerName("isAuthorized"));
            if (mAuth) method_setImplementation(mAuth, (IMP)hook_isAuthorized);
        }
    }
}
