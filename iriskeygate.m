#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <stdarg.h>
#import <stdio.h>
#import <string.h>
#import <time.h>

static NSString *const kVerifyBase = @"https://iris-key.huynhphutoan1982.workers.dev/verify";
static NSString *const kGetKeyUrl  = @"https://iris-key.huynhphutoan1982.workers.dev/get";

static BOOL g_verified = NO;
static double g_expiresAt = 0.0;
static BOOL g_menuHooked = NO;
static void **g_pSnprintf = NULL;
static void **g_pVsnprintf = NULL;
static UIViewController *g_gateVC = nil;

static void rewrite_sub_time(char *str, size_t size) {
    if (!g_verified || g_expiresAt <= 0.0 || !str || size == 0) return;
    if (strstr(str, "days,") && strstr(str, "hours,") && strstr(str, "minutes,") && strstr(str, "seconds")) {
        long long rem = (long long)(g_expiresAt - (double)time(NULL));
        if (rem < 0) rem = 0;
        long long d = rem / 86400;
        long long h = (rem % 86400) / 3600;
        long long m = (rem % 3600) / 60;
        long long s = rem % 60;
        if (strncmp(str, "Subscription time left: ", 24) == 0) {
            snprintf(str, size, "Subscription time left: %lld days, %lld hours, %lld minutes, %lld seconds", d, h, m, s);
        } else {
            snprintf(str, size, "%lld days, %lld hours, %lld minutes, %lld seconds", d, h, m, s);
        }
    }
}

static int hook_vsnprintf(char *str, size_t size, const char *fmt, va_list ap) {
    int r = vsnprintf(str, size, fmt, ap);
    rewrite_sub_time(str, size);
    return r;
}

static int hook_snprintf(char *str, size_t size, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = vsnprintf(str, size, fmt, ap);
    va_end(ap);
    rewrite_sub_time(str, size);
    return r;
}

static void hook_fluorite_time_ptrs(void) {
    if (!g_pSnprintf) {
        uint32_t count = _dyld_image_count();
        for (uint32_t i = 0; i < count; i++) {
            const char *name = _dyld_get_image_name(i);
            if (name && strstr(name, "libFluorite.dylib")) {
                intptr_t slide = _dyld_get_image_vmaddr_slide(i);
                g_pSnprintf  = (void **)((uintptr_t)slide + 0x5e88e8);
                g_pVsnprintf = (void **)((uintptr_t)slide + 0x5e89f0);
                break;
            }
        }
    }
    if (g_pSnprintf && *g_pSnprintf != (void *)&hook_snprintf) {
        *g_pSnprintf = (void *)&hook_snprintf;
    }
    if (g_pVsnprintf && *g_pVsnprintf != (void *)&hook_vsnprintf) {
        *g_pVsnprintf = (void *)&hook_vsnprintf;
    }
}

static NSString *iris_hwid(void) {
    NSString *idfv = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
    return (idfv && idfv.length > 0) ? idfv : @"IOS-UNKNOWN-HWID";
}

static NSString *normalize_key(NSString *raw) {
    if (!raw) return @"";
    NSString *s = [[raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if (s.length == 16 && [s hasPrefix:@"IRIS"]) {
        return [NSString stringWithFormat:@"IRIS-%@-%@-%@",
                [s substringWithRange:NSMakeRange(4, 4)],
                [s substringWithRange:NSMakeRange(8, 4)],
                [s substringWithRange:NSMakeRange(12, 4)]];
    }
    return s;
}

static UIWindow *active_window(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) return w;
            }
            if (((UIWindowScene *)scene).windows.count > 0) {
                return ((UIWindowScene *)scene).windows.firstObject;
            }
        }
    }
    return [UIApplication sharedApplication].keyWindow;
}

static void show_toast(NSString *text) {
    UIWindow *win = active_window();
    if (!win) return;
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = [NSString stringWithFormat:@"  %@  ", text];
    lbl.textColor = [UIColor whiteColor];
    lbl.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:0.95];
    lbl.font = [UIFont boldSystemFontOfSize:13];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.layer.cornerRadius = 14;
    lbl.clipsToBounds = YES;
    [lbl sizeToFit];
    CGFloat w = lbl.bounds.size.width + 24;
    CGFloat h = 30;
    lbl.frame = CGRectMake((win.bounds.size.width - w) * 0.5, 48, w, h);
    lbl.alpha = 0;
    [win addSubview:lbl];
    [UIView animateWithDuration:0.25 animations:^{ lbl.alpha = 1.0; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ lbl.alpha = 0; } completion:^(BOOL f) { [lbl removeFromSuperview]; }];
    });
}

@interface IrisGateVC : UIViewController
@property (nonatomic, strong) UITextField *keyField;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *activateBtn;
@end

@implementation IrisGateVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.03 green:0.04 blue:0.06 alpha:0.96];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor colorWithRed:0.06 green:0.08 blue:0.12 alpha:1.0];
    card.layer.cornerRadius = 16;
    card.layer.borderWidth = 1.2;
    card.layer.borderColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:0.65].CGColor;
    [self.view addSubview:card];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"IRIS KEY SYSTEM";
    title.textColor = [UIColor colorWithRed:0.22 green:0.65 blue:1.0 alpha:1.0];
    title.font = [UIFont boldSystemFontOfSize:19];
    title.textAlignment = NSTextAlignmentCenter;
    [card addSubview:title];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.text = @"Kích hoạt key IRIS để mở khóa menu";
    self.statusLabel.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [card addSubview:self.statusLabel];

    self.keyField = [[UITextField alloc] init];
    self.keyField.translatesAutoresizingMaskIntoConstraints = NO;
    self.keyField.placeholder = @"IRIS-XXXX-XXXX-XXXX";
    self.keyField.textColor = [UIColor whiteColor];
    self.keyField.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.17 alpha:1.0];
    self.keyField.layer.cornerRadius = 10;
    self.keyField.layer.borderWidth = 1.0;
    self.keyField.layer.borderColor = [UIColor colorWithWhite:0.25 alpha:1.0].CGColor;
    self.keyField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.keyField.textAlignment = NSTextAlignmentCenter;
    self.keyField.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightBold];
    NSString *clip = [UIPasteboard generalPasteboard].string;
    if (clip && [[clip uppercaseString] hasPrefix:@"IRIS"]) {
        self.keyField.text = normalize_key(clip);
    }
    [card addSubview:self.keyField];

    self.activateBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.activateBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.activateBtn setTitle:@"Kích hoạt Key" forState:UIControlStateNormal];
    [self.activateBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.activateBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    self.activateBtn.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
    self.activateBtn.layer.cornerRadius = 10;
    [self.activateBtn addTarget:self action:@selector(onActivate) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:self.activateBtn];

    UIButton *getBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    getBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [getBtn setTitle:@"Lấy Key / Xem UID" forState:UIControlStateNormal];
    [getBtn setTitleColor:[UIColor colorWithRed:0.35 green:0.72 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    getBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [getBtn addTarget:self action:@selector(onGetKey) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:getBtn];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:320],
        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [self.statusLabel.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [self.keyField.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:14],
        [self.keyField.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [self.keyField.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [self.keyField.heightAnchor constraintEqualToConstant:42],
        [self.activateBtn.topAnchor constraintEqualToAnchor:self.keyField.bottomAnchor constant:12],
        [self.activateBtn.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [self.activateBtn.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [self.activateBtn.heightAnchor constraintEqualToConstant:42],
        [getBtn.topAnchor constraintEqualToAnchor:self.activateBtn.bottomAnchor constant:8],
        [getBtn.centerXAnchor constraintEqualToAnchor:card.centerXAnchor],
        [getBtn.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];
}

- (void)verifyWithKey:(NSString *)rawKey fromSaved:(BOOL)fromSaved {
    NSString *key = normalize_key(rawKey);
    if (key.length == 0) {
        self.statusLabel.text = @"Vui lòng nhập key IRIS.";
        self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
        return;
    }
    self.activateBtn.enabled = NO;
    self.statusLabel.text = @"Đang kiểm tra key...";
    self.statusLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];

    NSString *hwid = iris_hwid();
    NSString *ek = [key stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *eh = [hwid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@?key=%@&hwid=%@", kVerifyBase, ek, eh]];

    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.activateBtn.enabled = YES;
            if (err || !data) {
                self.statusLabel.text = @"Lỗi kết nối server key. Thử lại.";
                self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:[NSDictionary class]] && [json[@"ok"] boolValue]) {
                NSNumber *expNum = json[@"expiresAt"];
                NSNumber *remNum = json[@"remainingSec"];
                if ([expNum isKindOfClass:[NSNumber class]] && [expNum doubleValue] > 0) {
                    g_expiresAt = [expNum doubleValue];
                } else if ([remNum isKindOfClass:[NSNumber class]] && [remNum doubleValue] > 0) {
                    g_expiresAt = [[NSDate date] timeIntervalSince1970] + [remNum doubleValue];
                } else {
                    g_expiresAt = [[NSDate date] timeIntervalSince1970] + 86400.0 * 3650.0;
                }
                hook_fluorite_time_ptrs();
                g_verified = YES;
                [[NSUserDefaults standardUserDefaults] setObject:key forKey:@"iris_saved_key_v1"];
                [[NSUserDefaults standardUserDefaults] synchronize];
                NSString *label = [json[@"label"] isKindOfClass:[NSString class]] ? json[@"label"] : @"Active";
                [self dismissViewControllerAnimated:YES completion:^{
                    g_gateVC = nil;
                    show_toast([NSString stringWithFormat:@"IRIS Active • %@", label]);
                }];
                return;
            }
            if (fromSaved) {
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"iris_saved_key_v1"];
            }
            NSString *st = [json isKindOfClass:[NSDictionary class]] ? (json[@"status"] ?: @"invalid") : @"invalid";
            self.statusLabel.text = [NSString stringWithFormat:@"Key không hợp lệ (%@)", st];
            self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
        });
    }] resume];
}

- (void)onActivate {
    [self.keyField resignFirstResponder];
    [self verifyWithKey:self.keyField.text fromSaved:NO];
}

- (void)onGetKey {
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:kGetKeyUrl] options:@{} completionHandler:nil];
}

@end

static void ensure_gate(NSString *autoVerifyKey) {
    if (g_verified) return;
    UIWindow *win = active_window();
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ensure_gate(autoVerifyKey);
        });
        return;
    }
    if (!g_gateVC) {
        IrisGateVC *gate = [[IrisGateVC alloc] init];
        gate.modalPresentationStyle = UIModalPresentationOverFullScreen;
        gate.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        g_gateVC = gate;
        [vc presentViewController:gate animated:NO completion:^{
            if (autoVerifyKey.length > 0) {
                gate.keyField.text = autoVerifyKey;
                [gate verifyWithKey:autoVerifyKey fromSaved:YES];
            }
        }];
    }
}

static IMP orig_drawInMTKView = NULL;
static void hook_drawInMTKView(id self, SEL _cmd, id view) {
    if (!g_verified) return;
    hook_fluorite_time_ptrs();
    if (g_expiresAt > 0 && [[NSDate date] timeIntervalSince1970] >= g_expiresAt) {
        g_verified = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            ensure_gate(@"");
        });
        return;
    }
    if (orig_drawInMTKView) {
        ((void (*)(id, SEL, id))orig_drawInMTKView)(self, _cmd, view);
    }
}

static void install_menu_hook(void) {
    if (g_menuHooked) return;
    Class mtkCls = NSClassFromString(@"_V8h5zVc");
    if (!mtkCls) return;
    Method m = class_getInstanceMethod(mtkCls, NSSelectorFromString(@"drawInMTKView:"));
    if (m) {
        orig_drawInMTKView = method_setImplementation(m, (IMP)hook_drawInMTKView);
        g_menuHooked = YES;
    }
}

__attribute__((constructor))
static void iris_gate_ctor(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        install_menu_hook();
        if (g_verified || g_gateVC) return;
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"iris_saved_key_v1"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            install_menu_hook();
            ensure_gate(saved ?: @"");
        });
    }];
}
