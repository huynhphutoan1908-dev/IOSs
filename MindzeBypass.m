#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static BOOL hook_isAuthorized(id self, SEL _cmd) {
    NSLog(@"[MindzeBypass] isAuthorized -> YES");
    return YES;
}

static void hook_protectHostFunction(id self, SEL _cmd, id arg) {
    NSLog(@"[MindzeBypass] protectHostFunction bypassed");
}

static void hook_performAuthorized(id self, SEL _cmd, id arg1, void (^work)(void), void (^denied)(void)) {
    NSLog(@"[MindzeBypass] performAuthorized -> running work=%p", work);
    if (work) {
        work();
    }
}

static void hook_startAuthorization2(id self, SEL _cmd, id arg1, id onRevoked) {
    NSLog(@"[MindzeBypass] startAuthorization:onRevoked: arg1=%@ (%p) onRevoked=%p", arg1, arg1, onRevoked);
    if (arg1) {
        void (^cb)(void) = [arg1 copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"[MindzeBypass] invoking arg1()");
            cb();
        });
    }
}

static void hook_startAuthorization3(id self, SEL _cmd, id arg1, id onRevoked, id onTerminal) {
    NSLog(@"[MindzeBypass] startAuthorization:onRevoked:onTerminal: arg1=%@ (%p)", arg1, arg1);
    if (arg1) {
        void (^cb)(void) = [arg1 copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"[MindzeBypass] invoking arg1() 3-arg");
            cb();
        });
    }
}

static void hook_setNeedUUIDBlock(id self, SEL _cmd, id block) {
    NSLog(@"[MindzeBypass] setNeedUUIDBlock: suppressed");
}

static void (*orig_setContinueBlock)(id, SEL, void (^)(void)) = NULL;
static void hook_setContinueBlock(id self, SEL _cmd, void (^block)(void)) {
    NSLog(@"[MindzeBypass] setContinueBlock: self=%@ block=%p", self, block);
    if (orig_setContinueBlock) {
        orig_setContinueBlock(self, _cmd, block);
    }
    if (block) {
        void (^copiedBlock)(void) = [block copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[MindzeBypass] invoking continueBlock()");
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
        NSLog(@"[MindzeBypass] presentVC alert title=%@ msg=%@", ttl, msg);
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
        NSLog(@"[MindzeBypass] init constructor");
        Class apiClient = objc_getClass("APIClient");
        NSLog(@"[MindzeBypass] APIClient=%@", apiClient);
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
        SEL selContBlock = sel_registerName("setContinueBlock:");
        for (unsigned int i = 0; i < classCount; i++) {
            Class cls = classes[i];
            Method mUUID = class_getInstanceMethod(cls, selNeedUUID);
            if (mUUID) {
                NSLog(@"[MindzeBypass] hooked setNeedUUIDBlock: on %s", class_getName(cls));
                method_setImplementation(mUUID, (IMP)hook_setNeedUUIDBlock);
            }
            Method mCont = class_getInstanceMethod(cls, selContBlock);
            if (mCont) {
                NSLog(@"[MindzeBypass] hooked setContinueBlock: on %s", class_getName(cls));
                if (!orig_setContinueBlock) {
                    orig_setContinueBlock = (void (*)(id, SEL, void (^)(void)))method_getImplementation(mCont);
                }
                method_setImplementation(mCont, (IMP)hook_setContinueBlock);
            }
        }
        if (classes) free(classes);
    }
}
