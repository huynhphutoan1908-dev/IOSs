#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static BOOL (*orig_isAuthorized)(id, SEL) = NULL;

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

__attribute__((constructor))
static void init_mindze_bypass(void) {
    @autoreleasepool {
        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mAuth = class_getClassMethod(apiClient, sel_registerName("isAuthorized"));
            if (mAuth) {
                orig_isAuthorized = (BOOL (*)(id, SEL))method_getImplementation(mAuth);
                method_setImplementation(mAuth, (IMP)hook_isAuthorized);
            }

            Method mProtect = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtect) {
                method_setImplementation(mProtect, (IMP)hook_protectHostFunction);
            }

            Method mPerform = class_getClassMethod(apiClient, sel_registerName("performAuthorized:work:denied:"));
            if (mPerform) {
                method_setImplementation(mPerform, (IMP)hook_performAuthorized);
            }
        }
    }
}
