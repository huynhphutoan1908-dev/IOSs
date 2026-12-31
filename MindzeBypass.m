#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#include <string.h>
#include "fishhook.h"

static void hook_protectHostFunction(id self, SEL _cmd, id arg) {
    // No-op
}

static Boolean (*orig_SecKeyVerifySignature)(SecKeyRef, SecKeyAlgorithm, CFDataRef, CFDataRef, CFErrorRef *) = NULL;
static Boolean hook_SecKeyVerifySignature(SecKeyRef key, SecKeyAlgorithm algorithm, CFDataRef signedData, CFDataRef signature, CFErrorRef *error) {
    return true;
}

static void (*orig_completeResultError)(id, SEL, id, id, id) = NULL;
static void hook_completeResultError(id self, SEL _cmd, id completion, NSDictionary *result, NSError *error) {
    NSDictionary *outResult = result;
    NSError *outError = error;

    if ([result isKindOfClass:[NSDictionary class]]) {
        BOOL isTransportOrConfig = (
            result[@"serverPublicKey"] != nil ||
            result[@"publicKey"] != nil ||
            result[@"transportSessionId"] != nil ||
            result[@"sessionId"] != nil ||
            result[@"config"] != nil ||
            result[@"screens"] != nil ||
            result[@"challenge"] != nil ||
            result[@"nonce"] != nil
        );
        if (!isTransportOrConfig) {
            NSString *status = [result[@"status"] isKindOfClass:[NSString class]] ? result[@"status"] : nil;
            BOOL hasErr = (result[@"errorCode"] != nil) || (result[@"ok"] != nil && ![result[@"ok"] boolValue]);
            if ((status && ![status isEqualToString:@"paid"]) || hasErr) {
                NSDictionary *fakeLicense = @{
                    @"licenseRef": @"MINDZE-OFFLINE",
                    @"maskedKey": @"MINDZE-****-OFFLINE",
                    @"licenseKeyMasked": @"MINDZE-****-OFFLINE",
                    @"licenseType": @"lifetime",
                    @"isLifetime": @YES,
                    @"maxDevices": @1,
                    @"remainingSeconds": @999999999,
                    @"startsOnActivation": @NO,
                    @"features": @[@"all"]
                };
                outResult = @{
                    @"status": @"paid",
                    @"ok": @YES,
                    @"result": @{
                        @"status": @"paid",
                        @"license": fakeLicense
                    },
                    @"license": fakeLicense
                };
                outError = nil;
            }
        }
    }

    if (orig_completeResultError) {
        orig_completeResultError(self, _cmd, completion, outResult, outError);
    }
}

__attribute__((constructor))
static void init_mindze_bypass(void) {
    @autoreleasepool {
        struct rebinding rebindings[] = {
            {"SecKeyVerifySignature", (void *)hook_SecKeyVerifySignature, (void **)&orig_SecKeyVerifySignature}
        };
        rebind_symbols(rebindings, 1);

        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mProtect = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtect) method_setImplementation(mProtect, (IMP)hook_protectHostFunction);
        }

        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        SEL selComplete = sel_registerName("complete:result:error:");
        for (unsigned int i = 0; i < classCount; i++) {
            const char *img = class_getImageName(classes[i]);
            if (!img || !strstr(img, "Mindze")) continue;
            Method mComp = class_getInstanceMethod(classes[i], selComplete);
            if (mComp) {
                if (!orig_completeResultError) {
                    orig_completeResultError = (void (*)(id, SEL, id, id, id))method_getImplementation(mComp);
                }
                method_setImplementation(mComp, (IMP)hook_completeResultError);
            }
            Method mClassComp = class_getClassMethod(classes[i], selComplete);
            if (mClassComp) {
                if (!orig_completeResultError) {
                    orig_completeResultError = (void (*)(id, SEL, id, id, id))method_getImplementation(mClassComp);
                }
                method_setImplementation(mClassComp, (IMP)hook_completeResultError);
            }
        }
        if (classes) free(classes);
    }
}
