#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <mach-o/dyld.h>
#include <stdint.h>

static void hook_protectHostFunction(id self, SEL _cmd, id arg) {
    // No-op
}

static void unlockAuthGlobals(void) {
    uintptr_t base = (uintptr_t)_dyld_get_image_header(0);
    if (!base) return;
    *(volatile uint64_t *)(base + 0x16d6468) = 0x53e7895efaaa31afULL;
    *(volatile uint64_t *)(base + 0x16d6470) = 0x7f75e43b2fc6bdeaULL;
    *(volatile uint64_t *)(base + 0x16d6478) = 0xa021618baeca9ea4ULL;
    *(volatile uint8_t  *)(base + 0x16d6480) = 0xc3;
}

static void (*orig_setActivateBlock)(id, SEL, id) = NULL;
static void hook_setActivateBlock(id self, SEL _cmd, id block) {
    __weak id weakSelf = self;
    void (^wrappedBlock)(id) = ^(id keyArg) {
        unlockAuthGlobals();
        Ivar contIvar = class_getInstanceVariable([weakSelf class], "_continueBlock");
        if (contIvar) {
            void (^contBlock)(void) = object_getIvar(weakSelf, contIvar);
            if (contBlock) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    contBlock();
                });
                return;
            }
        }
        if (block) {
            ((void (^)(id))block)(keyArg);
        }
    };
    if (orig_setActivateBlock) {
        orig_setActivateBlock(self, _cmd, [wrappedBlock copy]);
    }
}

__attribute__((constructor))
static void init_mindze_bypass(void) {
    @autoreleasepool {
        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mProtect = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtect) method_setImplementation(mProtect, (IMP)hook_protectHostFunction);
        }

        Class gateCardCls = objc_getClass("_0x81cb203");
        if (gateCardCls) {
            Method mAct = class_getInstanceMethod(gateCardCls, sel_registerName("setActivateBlock:"));
            if (mAct) {
                orig_setActivateBlock = (void (*)(id, SEL, id))method_getImplementation(mAct);
                method_setImplementation(mAct, (IMP)hook_setActivateBlock);
            }
        }
    }
}
