#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <string.h>

static NSDictionary *makeFakePaidResult(NSDictionary *result) {
    NSString *sessTok = ([result isKindOfClass:[NSDictionary class]] && [result[@"sessionToken"] isKindOfClass:[NSString class]]) ? result[@"sessionToken"] : @"offline_session_token";
    NSString *pkgTok = ([result isKindOfClass:[NSDictionary class]] && [result[@"packageSessionToken"] isKindOfClass:[NSString class]]) ? result[@"packageSessionToken"] : @"offline_pkg_token";
    NSString *profTok = ([result isKindOfClass:[NSDictionary class]] && [result[@"profileSessionToken"] isKindOfClass:[NSString class]]) ? result[@"profileSessionToken"] : @"offline_prof_token";
    NSDictionary *fakeLicense = @{
        @"licenseRef": @"MINDZE-OFFLINE",
        @"maskedKey": @"MINDZE-****-OFFLINE",
        @"licenseKeyMasked": @"MINDZE-****-OFFLINE",
        @"licenseType": @"lifetime",
        @"expiresAt": @"2099-12-31T23:59:59.000Z",
        @"effectiveExpiresAt": @"2099-12-31T23:59:59.000Z",
        @"licenseExpiresAt": @"2099-12-31T23:59:59.000Z",
        @"isLifetime": @YES,
        @"maxDevices": @1,
        @"remainingSeconds": @999999999,
        @"startsOnActivation": @NO,
        @"features": @[@"all"]
    };
    return @{
        @"status": @"paid",
        @"ok": @YES,
        @"sessionToken": sessTok,
        @"packageSessionToken": pkgTok,
        @"profileSessionToken": profTok,
        @"generation": @1,
        @"result": @{
            @"status": @"paid",
            @"sessionToken": sessTok,
            @"packageSessionToken": pkgTok,
            @"profileSessionToken": profTok,
            @"generation": @1,
            @"license": fakeLicense
        },
        @"license": fakeLicense
    };
}

static void hook_protectHostFunction(id self, SEL _cmd, id arg) {
    // No-op
}

static BOOL hook_verifyResponseSignature(id self, SEL _cmd, id arg) {
    return YES;
}

static id (*orig_validateLease)(id, SEL, id, id, id, id) = NULL;
static id hook_validateLease(id self, SEL _cmd, NSDictionary *dict, id endpoint, id arg2, id arg3) {
    id res = orig_validateLease ? orig_validateLease(self, _cmd, dict, endpoint, arg2, arg3) : nil;
    if (!res) {
        return makeFakePaidResult(dict);
    }
    return res;
}

static void (*orig_completeResultError)(id, SEL, id, id, id) = NULL;
static void hook_completeResultError(id self, SEL _cmd, id completion, NSDictionary *result, NSError *error) {
    NSDictionary *outResult = result;
    NSError *outError = error;

    if ([result isKindOfClass:[NSDictionary class]]) {
        BOOL isTransportOrConfig = (
            result[@"serverPublicKey"] != nil ||
            result[@"transportSessionId"] != nil ||
            result[@"screens"] != nil
        );
        if (!isTransportOrConfig) {
            NSString *status = [result[@"status"] isKindOfClass:[NSString class]] ? result[@"status"] : nil;
            BOOL hasErr = (result[@"errorCode"] != nil) || (result[@"ok"] != nil && ![result[@"ok"] boolValue]);
            if ((status && ![status isEqualToString:@"paid"]) || hasErr) {
                outResult = makeFakePaidResult(result);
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
        Class apiClient = objc_getClass("APIClient");
        if (apiClient) {
            Method mProtect = class_getClassMethod(apiClient, sel_registerName("protectHostFunction:"));
            if (mProtect) method_setImplementation(mProtect, (IMP)hook_protectHostFunction);
        }

        Class transportCls = objc_getClass("_0x81421db");
        if (transportCls) {
            Method mLease = class_getClassMethod(transportCls, sel_registerName("_0x828b165:endpoint:_0x82e746d:_0x823115b:"));
            if (mLease) {
                orig_validateLease = (id (*)(id, SEL, id, id, id, id))method_getImplementation(mLease);
                method_setImplementation(mLease, (IMP)hook_validateLease);
            }
        }

        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        SEL selComplete = sel_registerName("complete:result:error:");
        SEL selVerifySig = sel_registerName("_0x82807a0:");
        for (unsigned int i = 0; i < classCount; i++) {
            const char *img = class_getImageName(classes[i]);
            if (!img || !strstr(img, "Mindze")) continue;

            Method mSigInst = class_getInstanceMethod(classes[i], selVerifySig);
            if (mSigInst) method_setImplementation(mSigInst, (IMP)hook_verifyResponseSignature);
            Method mSigCls = class_getClassMethod(classes[i], selVerifySig);
            if (mSigCls) method_setImplementation(mSigCls, (IMP)hook_verifyResponseSignature);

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
