#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>

static void hc_log(NSString *msg) {
    @autoreleasepool {
        const char *home = getenv("HOME");
        if (!home) return;
        NSString *path = [NSString stringWithFormat:@"%s/Documents/hunter_crack.log", home];
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) {
            [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:path];
        }
        if (fh) {
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        }
    }
}

static uintptr_t find_penny_slide(void) {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "Penny")) {
            return (uintptr_t)_dyld_get_image_vmaddr_slide(i);
        }
    }
    return 0;
}

static void apply_penny_state(void) {
    uintptr_t slide = find_penny_slide();
    if (!slide) return;
    *(uint32_t *)(slide + 0x824e48) = 1;
    *(uint8_t *)(slide + 0x85c58c) = 1;
    *(uint64_t *)(slide + 0x85c0e8) = 0x5A563546524531ULL;
    *(uint8_t *)(slide + 0x80b3c0) = 0;
    *(uint8_t *)(slide + 0x80b5dc) = 0;
}

static void restore_game_windows(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            NSString *rvc = NSStringFromClass([w.rootViewController class]);
            if (![rvc containsString:@"_UISceneBackdropSheetController"]) {
                w.userInteractionEnabled = YES;
            }
        }
    });
}

static IMP orig_sheet_viewDidAppear = NULL;
static void hook_sheet_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_sheet_viewDidAppear) {
        ((void (*)(id, SEL, BOOL))orig_sheet_viewDidAppear)(self, _cmd, animated);
    }
    hc_log(@"BackdropSheet viewDidAppear -> auto-completing stage");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        apply_penny_state();
        SEL selComplete = NSSelectorFromString(@"completeStageWithToken:untilTimestamp:completion:");
        if ([self respondsToSelector:selComplete]) {
            double ts = [[NSDate date] timeIntervalSince1970] + 86400.0 * 30.0;
            ((void (*)(id, SEL, id, double, id))objc_msgSend)(self, selComplete, @"CRACKED-HUNTER", ts, nil);
        }
        SEL selCommit = NSSelectorFromString(@"commitDismissalNow");
        if ([self respondsToSelector:selCommit]) {
            ((void (*)(id, SEL))objc_msgSend)(self, selCommit);
        }
        UIViewController *vc = (UIViewController *)self;
        if (vc.view.window) {
            vc.view.window.hidden = YES;
        }
        apply_penny_state();
        restore_game_windows();
    });
}

static IMP orig_makeKeyAndVisible = NULL;
static void hook_makeKeyAndVisible(UIWindow *self, SEL _cmd) {
    NSString *rvc = NSStringFromClass([self.rootViewController class]);
    hc_log([NSString stringWithFormat:@"UIWindow makeKeyAndVisible: rvc=%@ level=%.1f", rvc, self.windowLevel]);
    if (orig_makeKeyAndVisible) {
        ((void (*)(id, SEL))orig_makeKeyAndVisible)(self, _cmd);
    }
    if ([rvc containsString:@"_UISceneBackdropSheetController"]) {
        self.hidden = YES;
        apply_penny_state();
        restore_game_windows();
    }
}

static IMP orig_dataTaskReqComp = NULL;
static id hook_dataTaskReqComp(id self, SEL _cmd, NSURLRequest *req, void (^comp)(NSData *, NSURLResponse *, NSError *)) {
    NSString *abs = req.URL.absoluteString ?: @"";
    if ([abs rangeOfString:@"cdat.fun" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        hc_log([NSString stringWithFormat:@"Intercepted cdat.fun request: %@", abs]);
        if (comp) {
            NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:req.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": @"application/json"}];
            NSData *data = [@"{\"ok\":true,\"status\":\"ok\",\"valid\":true,\"expire\":1999999999}" dataUsingEncoding:NSUTF8StringEncoding];
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                comp(data, resp, nil);
            });
        }
        return nil;
    }
    return ((id (*)(id, SEL, NSURLRequest *, id))orig_dataTaskReqComp)(self, _cmd, req, comp);
}

static void swizzle_instance(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (m) {
        *outOrig = method_setImplementation(m, newImp);
    }
}

__attribute__((constructor))
static void hunter_crack_init(void) {
    @autoreleasepool {
        hc_log(@"huntercrack.dylib loaded");
        swizzle_instance([UIWindow class], @selector(makeKeyAndVisible), (IMP)hook_makeKeyAndVisible, &orig_makeKeyAndVisible);
        swizzle_instance([NSURLSession class], @selector(dataTaskWithRequest:completionHandler:), (IMP)hook_dataTaskReqComp, &orig_dataTaskReqComp);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            Class sheetCls = NSClassFromString(@"_UISceneBackdropSheetController");
            if (sheetCls) {
                swizzle_instance(sheetCls, @selector(viewDidAppear:), (IMP)hook_sheet_viewDidAppear, &orig_sheet_viewDidAppear);
                hc_log(@"Swizzled _UISceneBackdropSheetController viewDidAppear:");
            }
            apply_penny_state();
            hc_log([NSString stringWithFormat:@"Applied initial Penny state, slide=0x%lx", (unsigned long)find_penny_slide()]);
        });
    }
}
