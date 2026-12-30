#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <string.h>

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

static void hook_start1(id self, SEL _cmd, id arg1) {
    if (arg1) {
        void (^cb)(void) = [arg1 copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            cb();
        });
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

            Method mStart1 = class_getClassMethod(apiClient, sel_registerName("start:"));
            if (mStart1) method_setImplementation(mStart1, (IMP)hook_start1);

            Method mStart2 = class_getClassMethod(apiClient, sel_registerName("startAuthorization:onRevoked:"));
            if (mStart2) method_setImplementation(mStart2, (IMP)hook_startAuthorization2);

            Method mStart3 = class_getClassMethod(apiClient, sel_registerName("startAuthorization:onRevoked:onTerminal:"));
            if (mStart3) method_setImplementation(mStart3, (IMP)hook_startAuthorization3);
        }

        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        SEL selIsAuth = sel_registerName("isAuthorized");
        for (unsigned int i = 0; i < classCount; i++) {
            const char *img = class_getImageName(classes[i]);
            if (!img || !strstr(img, "Mindze")) continue;
            Method mInstAuth = class_getInstanceMethod(classes[i], selIsAuth);
            if (mInstAuth) {
                method_setImplementation(mInstAuth, (IMP)hook_isAuthorized);
            }
        }
        if (classes) free(classes);
    }
}
