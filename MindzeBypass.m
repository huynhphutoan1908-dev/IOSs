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

static void hook_startAuthorization2(id self, SEL _cmd, id arg1, id onRevoked) {
    if (arg1) {
        void (^cb)(void) = [arg1 copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            cb();
        });
    }
}

static void hook_startAuthorization3(id self, SEL _cmd, id arg1, id onRevoked, id onTerminal) {
    if (arg1) {
        void (^cb)(void) = [arg1 copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            cb();
        });
    }
}

static void hook_setNeedUUIDBlock(id self, SEL _cmd, id block) {
    // No-op
}

static void (*orig_setContinueAuth)(id, SEL, void (^)(void)) = NULL;
static void hook_setContinueAuth(id self, SEL _cmd, void (^block)(void)) {
    if (orig_setContinueAuth) {
        orig_setContinueAuth(self, _cmd, block);
    }
    if (block) {
        void (^copiedBlock)(void) = [block copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            copiedBlock();
        });
    }
}

static void (*orig_presentVC)(id, SEL, UIViewController *, BOOL, void (^)(void)) = NULL;
static void hook_presentVC(id self, SEL _cmd, UIViewController *vc, BOOL animated, void (^completion)(void)) {
    if (!vc) return;
    if ([vc isKindOfClass:[UIAlertController class]]) {
        NSString *msg = ((UIAlertController *)vc).message ?: @"";
        NSString *ttl = ((UIAlertController *)vc).title ?: @"";
        if ([msg containsString:@"UUID"] || [msg containsString:@"key"] || [ttl containsString:@"thiết bị"]) {
            if (completion) completion();
            return;
        }
    }
    if (orig_presentVC) {
        orig_presentVC(self, _cmd, vc, animated, completion);
    }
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

            Method mStart2 = class_getClassMethod(apiClient, sel_registerName("startAuthorization:onRevoked:"));
            if (mStart2) method_setImplementation(mStart2, (IMP)hook_startAuthorization2);

            Method mStart3 = class_getClassMethod(apiClient, sel_registerName("startAuthorization:onRevoked:onTerminal:"));
            if (mStart3) method_setImplementation(mStart3, (IMP)hook_startAuthorization3);
        }

        Class vcCls = objc_getClass("UIViewController");
        if (vcCls) {
            Method mPresent = class_getInstanceMethod(vcCls, sel_registerName("presentViewController:animated:completion:"));
            if (mPresent) {
                orig_presentVC = (void (*)(id, SEL, UIViewController *, BOOL, void (^)(void)))method_getImplementation(mPresent);
                method_setImplementation(mPresent, (IMP)hook_presentVC);
            }
        }

        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        SEL selNeedUUID = sel_registerName("setNeedUUIDBlock:");
        SEL selContAuth = sel_registerName("setContinueAuth:");
        for (unsigned int i = 0; i < classCount; i++) {
            Class cls = classes[i];
            Method mUUID = class_getInstanceMethod(cls, selNeedUUID);
            if (mUUID) {
                method_setImplementation(mUUID, (IMP)hook_setNeedUUIDBlock);
            }
            Method mCont = class_getInstanceMethod(cls, selContAuth);
            if (mCont && !orig_setContinueAuth) {
                orig_setContinueAuth = (void (*)(id, SEL, void (^)(void)))method_getImplementation(mCont);
                method_setImplementation(mCont, (IMP)hook_setContinueAuth);
            }
        }
        if (classes) free(classes);
    }
}
