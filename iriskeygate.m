#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <string.h>
#import <time.h>
#import "iris_mascot_data.h"
#import "iris_standalone.h"

static NSString *const kVerifyBase    = @"https://iris-key.huynhphutoan1982.workers.dev/verify";
static NSString *const kSavedKeyPref  = @"iris_saved_key_v1";
static NSString *const kSavedCfgPref  = @"iris_flu_config_v1";
static NSString *const kSavedLangPref = @"iris_ui_lang_v1";

// Verified RVAs in Free Fire 1.35.1 libFluorite.dylib
static const uintptr_t kRvaMenuOpen        = 0x5fd8d0; // uint8_t
static const uintptr_t kRvaCfgBase         = 0x5f15d8; // struct base
static const uintptr_t kRvaAimMaster       = 0x5f15d8; // uint8_t
static const uintptr_t kRvaAimWeaponIdx    = 0x5f15e0; // int32_t (0..9)
static const uintptr_t kRvaAimSlotsBase    = 0x5f15e8; // 10 slots * 0x3c bytes
static const uintptr_t kAimSlotStride      = 0x3c;

static const uintptr_t kRvaEspMaster       = 0x5f19a8; // uint8_t
static const uintptr_t kRvaEspLine         = 0x5f19a9; // uint8_t
static const uintptr_t kRvaEspBox          = 0x5f19aa; // uint8_t
static const uintptr_t kRvaEspNickname     = 0x5f19ab; // uint8_t
static const uintptr_t kRvaEspHealth       = 0x5f19ac; // uint8_t
static const uintptr_t kRvaEspDistance     = 0x5f19ad; // uint8_t
static const uintptr_t kRvaEspSkeleton     = 0x5f19ae; // uint8_t
static const uintptr_t kRvaEspCounter      = 0x5f19af; // uint8_t
static const uintptr_t kRvaEspBoneThick    = 0x5f19b0; // float (0.5..5.0)
static const uintptr_t kRvaEspLineCol      = 0x5f19b4; // float[4]
static const uintptr_t kRvaEspBoxVisCol    = 0x5f19d4; // float[4]
static const uintptr_t kRvaEspBoxInvCol    = 0x5f19e4; // float[4]
static const uintptr_t kRvaEspBoneVisCol   = 0x5f19f4; // float[4]
static const uintptr_t kRvaEspBoneInvCol   = 0x5f1a04; // float[4]
static const uintptr_t kRvaEspCounterCol   = 0x5f1a14; // float[4]
static const uintptr_t kRvaEspCounterSize  = 0x5f1a24; // float (8..32)
static const uintptr_t kRvaEspTextCol      = 0x5f1a28; // float[4]
static const uintptr_t kRvaEspTextSize     = 0x5f1a38; // float (8..32)
static const uintptr_t kRvaEspDistCol      = 0x5f1a3c; // float[4] (Distance ESP)
static const uintptr_t kRvaEspDistSize     = 0x5f1a4c; // float (Distance ESP)

static const uintptr_t kRvaMiscNoFog       = 0x5f1a50; // uint8_t
static const uintptr_t kRvaMiscNoSpread    = 0x5f1a51; // uint8_t
static const uintptr_t kRvaMiscInstLoot    = 0x5f1a52; // uint8_t
static const uintptr_t kRvaMiscAspectOn    = 0x5f1a53; // uint8_t
static const uintptr_t kRvaMiscRatio       = 0x5f1a54; // float (1.0..2.5)
static const uintptr_t kRvaMiscSpinbot     = 0x5f1a58; // uint8_t
static const uintptr_t kRvaMiscSpinSpeed   = 0x5f1a5c; // float (180..2160)
static const uintptr_t kRvaMiscBadge       = 0x5f1a60; // uint8_t
static const uintptr_t kRvaMiscAutoFire    = 0x5f1a61; // uint8_t
static const uintptr_t kRvaMiscGhost       = 0x5f1a62; // uint8_t
static const uintptr_t kRvaMiscShotDelay   = 0x5f1a64; // float (0..0.5)

static const uintptr_t kRvaSetStreamproof  = 0x5f1a68; // uint8_t
static const uintptr_t kRvaSetSilentMode   = 0x5f1a69; // uint8_t
static const uintptr_t kRvaSetLanguage     = 0x5f1a6c; // int32_t
static const uintptr_t kRvaSetAccentCol    = 0x5f1aa4; // float[4]
static const uintptr_t kRvaFluMtkView      = 0x5fd8c8; // id (MTKView*)
static const uintptr_t kRvaFnApplyStreamproof = 0x376934; // void fn(id mtkView, BOOL on)

static _Atomic BOOL g_verified = NO;
static _Atomic time_t g_expiresAt = 0;
static NSString *g_activeKey = @"";
static BOOL g_menuHooked = NO;
__weak static id g_fluMtkView = nil;
static uintptr_t g_fluBase = 0;
static NSInteger g_uiLang = 0; // 0=EN, 1=VI, 2=RU, 3=ES, 4=PT, 5=ZH, 6=TH

@class IrisGateVC, IrisBubbleView, IrisMenuOverlay;
static IrisGateVC *g_gateVC = nil;
static IrisBubbleView *g_bubble = nil;
static IrisMenuOverlay *g_menu = nil;

static BOOL flu_is_loaded(void) {
    if (g_fluBase) return YES;
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "libFluorite.dylib")) {
            g_fluBase = (uintptr_t)_dyld_get_image_header(i);
            return YES;
        }
    }
    return NO;
}

static uintptr_t flu_base(void) {
    if (flu_is_loaded()) return g_fluBase;
    return iris_standalone_fake_base();
}

static inline uint8_t flu_get_u8(uintptr_t rva) {
    uintptr_t b = flu_base();
    return b ? *(volatile uint8_t *)(b + rva) : 0;
}
static inline void flu_set_u8(uintptr_t rva, uint8_t v) {
    uintptr_t b = flu_base();
    if (b) *(volatile uint8_t *)(b + rva) = v;
}
static inline int32_t flu_get_i32(uintptr_t rva) {
    uintptr_t b = flu_base();
    return b ? *(volatile int32_t *)(b + rva) : 0;
}
static inline void flu_set_i32(uintptr_t rva, int32_t v) {
    uintptr_t b = flu_base();
    if (b) *(volatile int32_t *)(b + rva) = v;
}
static inline float flu_get_f32(uintptr_t rva) {
    uintptr_t b = flu_base();
    return b ? *(volatile float *)(b + rva) : 0.0f;
}
static inline void flu_set_f32(uintptr_t rva, float v) {
    uintptr_t b = flu_base();
    if (b) *(volatile float *)(b + rva) = v;
}
static inline UIColor *flu_get_col(uintptr_t rva) {
    uintptr_t b = flu_base();
    if (!b) return [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
    volatile float *f = (volatile float *)(b + rva);
    CGFloat r = isfinite(f[0]) ? fmax(0.0, fmin(1.0, f[0])) : 1.0;
    CGFloat g = isfinite(f[1]) ? fmax(0.0, fmin(1.0, f[1])) : 1.0;
    CGFloat bl = isfinite(f[2]) ? fmax(0.0, fmin(1.0, f[2])) : 1.0;
    CGFloat a = isfinite(f[3]) ? fmax(0.0, fmin(1.0, f[3])) : 1.0;
    return [UIColor colorWithRed:r green:g blue:bl alpha:a];
}
static inline void flu_set_col(uintptr_t rva, CGFloat r, CGFloat g, CGFloat bl, CGFloat a) {
    uintptr_t b = flu_base();
    if (!b) return;
    volatile float *f = (volatile float *)(b + rva);
    f[0] = (float)r; f[1] = (float)g; f[2] = (float)bl; f[3] = (float)a;
    if (rva == kRvaEspTextCol) {
        volatile float *df = (volatile float *)(b + kRvaEspDistCol);
        df[0] = (float)r; df[1] = (float)g; df[2] = (float)bl; df[3] = (float)a;
    }
}
static inline void iris_apply_streamproof(BOOL on) {
    flu_set_u8(kRvaSetStreamproof, on ? 1 : 0);
    if (!flu_is_loaded()) {
        iris_standalone_set_streamproof(on);
        return;
    }
    uintptr_t b = flu_base();
    if (!b) return;
    id mtk = g_fluMtkView;
    if (!mtk) {
        void *rawPtr = *(void **)(b + kRvaFluMtkView);
        if (rawPtr) mtk = (__bridge id)rawPtr;
    }
    if (mtk) {
        ((void (*)(id, BOOL))(b + kRvaFnApplyStreamproof))(mtk, on);
    }
}

static UIColor *iris_accent(void) {
    uintptr_t b = flu_base();
    if (b) {
        volatile float *f = (volatile float *)(b + kRvaSetAccentCol);
        if (f[3] > 0.05f) {
            return [UIColor colorWithRed:fmax(0, fmin(1, f[0]))
                                    green:fmax(0, fmin(1, f[1]))
                                     blue:fmax(0, fmin(1, f[2]))
                                    alpha:1.0];
        }
    }
    return [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:1.0];
}

static UIColor *iris_contrast_fg(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGFloat br = r * a + 0.14 * (1.0 - a);
    CGFloat bg = g * a + 0.15 * (1.0 - a);
    CGFloat bb = b * a + 0.17 * (1.0 - a);
    CGFloat lum = 0.299 * br + 0.587 * bg + 0.114 * bb;
    return (lum > 0.56) ? [UIColor colorWithRed:0.04 green:0.05 blue:0.09 alpha:1.0] : [UIColor whiteColor];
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
    return nil;
}

static NSString *format_remaining(BOOL shortForm) {
    if (g_expiresAt <= 0) return @"Active";
    long rem = (long)(g_expiresAt - time(NULL));
    if (rem <= 0) return @"Expired";
    long d = rem / 86400; rem %= 86400;
    long h = rem / 3600;  rem %= 3600;
    long m = rem / 60;    long s = rem % 60;
    if (shortForm) return [NSString stringWithFormat:@"%ldd %ldh %ldm", d, h, m];
    if (g_uiLang == 1) return [NSString stringWithFormat:@"%ld ngày, %ld giờ, %ld phút, %ld giây", d, h, m, s];
    return [NSString stringWithFormat:@"%ld days, %ld hours, %ld minutes, %ld seconds", d, h, m, s];
}

static NSString *tr(NSString *en, NSString *vi) {
    return (g_uiLang == 1) ? vi : en;
}

static UIImage *make_thumb_image(UIColor *accent) {
    CGSize sz = CGSizeMake(16, 16);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(1, 1, 14, 14));
    CGContextSetStrokeColorWithColor(ctx, accent.CGColor);
    CGContextSetLineWidth(ctx, 2.5);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(2, 2, 12, 12));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static void save_flu_settings(void) {
    uintptr_t b = flu_base();
    if (!b) return;
    NSData *blob = [NSData dataWithBytes:(const void *)(b + kRvaCfgBase) length:0x4dc];
    [[NSUserDefaults standardUserDefaults] setObject:blob forKey:kSavedCfgPref];
    [[NSUserDefaults standardUserDefaults] setInteger:g_uiLang forKey:kSavedLangPref];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static void load_flu_settings(void) {
    uintptr_t b = flu_base();
    NSData *blob = [[NSUserDefaults standardUserDefaults] dataForKey:kSavedCfgPref];
    if (b && blob.length == 0x4dc) {
        memcpy((void *)(b + kRvaCfgBase), blob.bytes, 0x4dc);
        flu_set_f32(kRvaEspDistSize, flu_get_f32(kRvaEspTextSize));
        iris_apply_streamproof(flu_get_u8(kRvaSetStreamproof) != 0);
    }
    NSNumber *langNum = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedLangPref];
    if (langNum) g_uiLang = [langNum integerValue];
}

static void show_floating_ui(void);
static void hide_floating_ui(void);
static void ensure_gate(NSString *autoVerifyKey);

#pragma mark - IrisGateVC (Lightweight Dark Charcoal, Zero Blur Stall)

@interface IrisGateVC : UIViewController
@property (nonatomic, strong) UITextField *keyField;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *activateBtn;
@end

@implementation IrisGateVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.02 green:0.02 blue:0.03 alpha:0.84];

    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = [UIColor colorWithRed:0.141 green:0.153 blue:0.173 alpha:0.96]; // #24272C
    card.layer.cornerRadius = 18;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
    [self.view addSubview:card];

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"IRIS MENU";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:16];
    [card addSubview:title];

    UILabel *sub = [[UILabel alloc] init];
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    sub.text = @"Free Fire 1.35.1";
    sub.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    sub.font = [UIFont systemFontOfSize:11.5];
    [card addSubview:sub];

    UILabel *pill = [[UILabel alloc] init];
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    pill.text = @"  KEY GATE  ";
    pill.textColor = [UIColor colorWithRed:0.49 green:0.83 blue:0.99 alpha:1.0];
    pill.backgroundColor = [UIColor colorWithRed:0.04 green:0.52 blue:1.0 alpha:0.2];
    pill.font = [UIFont boldSystemFontOfSize:10];
    pill.layer.cornerRadius = 9;
    pill.clipsToBounds = YES;
    [card addSubview:pill];

    self.keyField = [[UITextField alloc] init];
    self.keyField.translatesAutoresizingMaskIntoConstraints = NO;
    self.keyField.placeholder = @"IRIS-XXXX-XXXX-XXXX";
    self.keyField.textColor = [UIColor whiteColor];
    self.keyField.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
    self.keyField.layer.cornerRadius = 10;
    self.keyField.layer.borderWidth = 1.0;
    self.keyField.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
    self.keyField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.keyField.textAlignment = NSTextAlignmentCenter;
    self.keyField.font = [UIFont monospacedSystemFontOfSize:13.5 weight:UIFontWeightBold];
    NSString *clip = [UIPasteboard generalPasteboard].string;
    if (clip && [[clip uppercaseString] hasPrefix:@"IRIS"]) {
        self.keyField.text = normalize_key(clip);
    }
    [card addSubview:self.keyField];

    self.activateBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.activateBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.activateBtn setTitle:tr(@"Activate Key", @"Kích hoạt Key") forState:UIControlStateNormal];
    [self.activateBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.activateBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    self.activateBtn.backgroundColor = iris_accent();
    self.activateBtn.layer.cornerRadius = 10;
    [self.activateBtn addTarget:self action:@selector(onActivate) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:self.activateBtn];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.text = @"";
    self.statusLabel.textColor = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:1.0];
    self.statusLabel.font = [UIFont systemFontOfSize:11.5];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [card addSubview:self.statusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:340],

        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:2],
        [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],

        [pill.centerYAnchor constraintEqualToAnchor:title.bottomAnchor],
        [pill.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [pill.heightAnchor constraintEqualToConstant:20],

        [self.keyField.topAnchor constraintEqualToAnchor:sub.bottomAnchor constant:14],
        [self.keyField.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.keyField.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [self.keyField.heightAnchor constraintEqualToConstant:42],

        [self.activateBtn.topAnchor constraintEqualToAnchor:self.keyField.bottomAnchor constant:12],
        [self.activateBtn.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.activateBtn.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [self.activateBtn.heightAnchor constraintEqualToConstant:40],

        [self.statusLabel.topAnchor constraintEqualToAnchor:self.activateBtn.bottomAnchor constant:8],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
}

- (void)verifyWithKey:(NSString *)rawKey fromSaved:(BOOL)fromSaved {
    NSString *key = normalize_key(rawKey);
    if (key.length == 0) {
        self.statusLabel.text = tr(@"Please enter IRIS key.", @"Vui lòng nhập key IRIS.");
        self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
        return;
    }
    self.activateBtn.enabled = NO;
    self.statusLabel.text = tr(@"Verifying key...", @"Đang kiểm tra key...");
    self.statusLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];

    NSString *hwid = iris_hwid();
    NSString *ek = [key stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *eh = [hwid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@?key=%@&hwid=%@", kVerifyBase, ek, eh]];

    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.activateBtn.enabled = YES;
            if (err || !data) {
                self.statusLabel.text = tr(@"Network error. Try again.", @"Lỗi kết nối server key. Thử lại.");
                self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:[NSDictionary class]] && [json[@"ok"] boolValue]) {
                NSNumber *expNum = json[@"expiresAt"];
                NSNumber *remNum = json[@"remainingSec"];
                if ([expNum isKindOfClass:[NSNumber class]] && [expNum doubleValue] > 0) {
                    g_expiresAt = (time_t)[expNum doubleValue];
                } else if ([remNum isKindOfClass:[NSNumber class]] && [remNum doubleValue] > 0) {
                    g_expiresAt = time(NULL) + (time_t)[remNum doubleValue];
                } else {
                    g_expiresAt = time(NULL) + 86400 * 3650;
                }
                g_verified = YES;
                g_activeKey = key;
                [[NSUserDefaults standardUserDefaults] setObject:key forKey:kSavedKeyPref];
                [[NSUserDefaults standardUserDefaults] synchronize];
                load_flu_settings();
                [self dismissViewControllerAnimated:NO completion:^{
                    g_gateVC = nil;
                    show_floating_ui();
                }];
                return;
            }
            if (fromSaved) {
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:kSavedKeyPref];
            }
            NSString *st = [json isKindOfClass:[NSDictionary class]] ? (json[@"status"] ?: @"invalid") : @"invalid";
            self.statusLabel.text = [NSString stringWithFormat:@"%@ (%@)", tr(@"Invalid key", @"Key không hợp lệ"), st];
            self.statusLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
        });
    }] resume];
}

- (void)onActivate {
    [self.keyField resignFirstResponder];
    [self verifyWithKey:self.keyField.text fromSaved:NO];
}

@end

#pragma mark - IrisBubbleView (Neon Ring + Mascot, Zero Offscreen Shadow Blur)

@interface IrisBubbleView : UIView
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation IrisBubbleView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];

        CAGradientLayer *grad = [CAGradientLayer layer];
        grad.frame = self.bounds;
        grad.type = kCAGradientLayerConic;
        grad.startPoint = CGPointMake(0.5, 0.5);
        grad.endPoint = CGPointMake(0.5, 0.0);
        grad.colors = @[
            (id)[UIColor colorWithRed:0.00 green:0.96 blue:1.00 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.04 green:0.52 blue:1.00 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.66 green:0.33 blue:0.97 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.93 green:0.28 blue:0.60 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.13 green:0.77 blue:0.37 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.00 green:0.96 blue:1.00 alpha:1.0].CGColor,
        ];
        grad.cornerRadius = self.bounds.size.width * 0.5;
        grad.masksToBounds = YES;
        [self.layer addSublayer:grad];

        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = @(0);
        spin.toValue = @(M_PI * 2.0);
        spin.duration = 2.4;
        spin.repeatCount = HUGE_VALF;
        spin.removedOnCompletion = NO;
        [grad addAnimation:spin forKey:@"neonSpin"];

        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectInset(self.bounds, 3, 3)];
        iv.layer.cornerRadius = (self.bounds.size.width - 6) * 0.5;
        iv.clipsToBounds = YES;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.backgroundColor = [UIColor whiteColor];
        NSData *pngData = [NSData dataWithBytesNoCopy:(void *)kIrisMascotPNG length:kIrisMascotPNGLen freeWhenDone:NO];
        iv.image = [UIImage imageWithData:pngData];
        [self addSubview:iv];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)];
        [self addGestureRecognizer:tap];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];
    }
    return self;
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

- (void)handlePan:(UIPanGestureRecognizer *)gr {
    if (!self.superview) return;
    CGPoint delta = [gr translationInView:self.superview];
    CGPoint c = CGPointMake(self.center.x + delta.x, self.center.y + delta.y);
    CGFloat half = self.bounds.size.width * 0.5;
    CGRect sb = self.superview.bounds;
    c.x = fmax(half + 6, fmin(sb.size.width - half - 6, c.x));
    c.y = fmax(half + 20, fmin(sb.size.height - half - 10, c.y));
    self.center = c;
    [gr setTranslation:CGPointZero inView:self.superview];
}

@end

#pragma mark - IrisMenuOverlay (524x344 Charcoal #24272C, Zero Blur Lag)

@interface IrisMenuOverlay : UIView
@property (nonatomic, strong) UIView *win;
@property (nonatomic, strong) NSMutableArray<UIButton *> *navButtons;
@property (nonatomic, strong) UILabel *topTitleLbl;
@property (nonatomic, strong) UILabel *topSubLbl;
@property (nonatomic, strong) UILabel *sbFootTimeLbl;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, assign) NSInteger activeTab;
@property (nonatomic, strong) NSTimer *countdownTimer;
@property (nonatomic, strong) UILabel *settingsTimeLbl;
@property (nonatomic, strong) UIView *dropdownOverlay;
@property (nonatomic, strong) UIView *pickerOverlay;
@end

@implementation IrisMenuOverlay

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
        self.navButtons = [NSMutableArray array];
        [self buildShell];
        [self selectTab:0];
    }
    return self;
}

- (void)dealloc {
    [self.countdownTimer invalidate];
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview && !self.hidden) {
        [self startTimer];
    } else {
        [self.countdownTimer invalidate];
        self.countdownTimer = nil;
    }
}

- (void)startTimer {
    [self.countdownTimer invalidate];
    __weak typeof(self) ws = self;
    self.countdownTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        if (g_expiresAt > 0 && time(NULL) >= g_expiresAt) {
            g_verified = NO;
            flu_set_u8(kRvaAimMaster, 0);
            flu_set_u8(kRvaEspMaster, 0);
            if (g_fluMtkView && [g_fluMtkView respondsToSelector:@selector(setPaused:)]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(g_fluMtkView, @selector(setPaused:), YES);
            }
            hide_floating_ui();
            ensure_gate(@"");
            return;
        }
        if (!ws || ws.hidden) return;
        ws.sbFootTimeLbl.text = format_remaining(YES);
        if (ws.settingsTimeLbl) {
            ws.settingsTimeLbl.text = [NSString stringWithFormat:@"%@ %@",
                                       tr(@"Subscription time left:", @"Thời hạn Key còn lại:"),
                                       format_remaining(NO)];
        }
    }];
}

- (void)buildShell {
    CGFloat w = fmin(524.0, self.bounds.size.width - 20.0);
    CGFloat h = fmin(344.0, self.bounds.size.height - 20.0);
    UIView *win = [[UIView alloc] initWithFrame:CGRectMake((self.bounds.size.width - w) * 0.5, (self.bounds.size.height - h) * 0.5, w, h)];
    win.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    win.backgroundColor = [UIColor colorWithRed:0.141 green:0.153 blue:0.173 alpha:0.96]; // #24272C
    win.layer.cornerRadius = 18;
    win.layer.borderWidth = 1.0;
    win.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
    win.clipsToBounds = YES;
    [self addSubview:win];
    self.win = win;

    CGFloat sbW = 116.0;
    UIView *sidebar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, sbW, h)];
    sidebar.backgroundColor = [UIColor colorWithRed:0.094 green:0.102 blue:0.118 alpha:0.90];
    [win addSubview:sidebar];

    UIView *sbLine = [[UIView alloc] initWithFrame:CGRectMake(sbW - 1, 0, 1, h)];
    sbLine.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [sidebar addSubview:sbLine];

    NSArray *tabs = @[
        @{@"en": @"Aimbot",   @"vi": @"Aimbot"},
        @{@"en": @"Visuals",  @"vi": @"Hiển thị"},
        @{@"en": @"Misc",     @"vi": @"Khác"},
        @{@"en": @"Settings", @"vi": @"Cài đặt"}
    ];
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(0, 18.0 + i * 44.0, sbW - 1, 40.0);
        btn.tag = i;
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        btn.titleEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 8);
        btn.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        [btn setTitle:(g_uiLang == 1 ? tabs[i][@"vi"] : tabs[i][@"en"]) forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(onTabTap:) forControlEvents:UIControlEventTouchUpInside];

        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 7, 3, 26)];
        bar.tag = 99;
        bar.layer.cornerRadius = 1.5;
        [btn addSubview:bar];

        [sidebar addSubview:btn];
        [self.navButtons addObject:btn];
    }

    UIView *footLine = [[UIView alloc] initWithFrame:CGRectMake(12, h - 44, sbW - 24, 1)];
    footLine.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [sidebar addSubview:footLine];

    UILabel *okLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, h - 38, sbW - 20, 13)];
    okLbl.text = @"KEY ACTIVE";
    okLbl.textColor = [UIColor colorWithRed:0.29 green:0.87 blue:0.50 alpha:1.0];
    okLbl.font = [UIFont boldSystemFontOfSize:10];
    [sidebar addSubview:okLbl];

    self.sbFootTimeLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, h - 24, sbW - 20, 14)];
    self.sbFootTimeLbl.text = format_remaining(YES);
    self.sbFootTimeLbl.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    self.sbFootTimeLbl.font = [UIFont systemFontOfSize:10];
    [sidebar addSubview:self.sbFootTimeLbl];

    CGFloat rx = sbW + 10.0;
    CGFloat rw = w - sbW - 20.0;

    UIView *topbar = [[UIView alloc] initWithFrame:CGRectMake(rx, 8, rw, 34)];
    topbar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.055];
    topbar.layer.cornerRadius = 10;
    topbar.layer.borderWidth = 1.0;
    topbar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    [win addSubview:topbar];

    UIPanGestureRecognizer *winPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleWinPan:)];
    [topbar addGestureRecognizer:winPan];
    UIPanGestureRecognizer *sbPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleWinPan:)];
    [sidebar addGestureRecognizer:sbPan];

    self.topTitleLbl = [[UILabel alloc] initWithFrame:CGRectMake(10, 0, 82, 34)];
    self.topTitleLbl.font = [UIFont boldSystemFontOfSize:12];
    self.topTitleLbl.textColor = iris_accent();
    [topbar addSubview:self.topTitleLbl];

    self.topSubLbl = [[UILabel alloc] initWithFrame:CGRectMake(92, 0, rw - 130, 34)];
    self.topSubLbl.font = [UIFont systemFontOfSize:11];
    self.topSubLbl.textColor = [UIColor colorWithWhite:0.66 alpha:1.0];
    [topbar addSubview:self.topSubLbl];

    UIButton *minBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    minBtn.frame = CGRectMake(rw - 30, 5, 24, 24);
    minBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    minBtn.layer.cornerRadius = 7;
    minBtn.layer.borderWidth = 1.0;
    minBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
    [minBtn setTitle:@"—" forState:UIControlStateNormal];
    [minBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    minBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [minBtn addTarget:self action:@selector(onMinimize) forControlEvents:UIControlEventTouchUpInside];
    [topbar addSubview:minBtn];

    self.scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(rx, 48, rw, h - 56)];
    self.scrollView.showsVerticalScrollIndicator = YES;
    [win addSubview:self.scrollView];

    self.contentStack = [[UIStackView alloc] init];
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.spacing = 6.0;
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.contentStack.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor constant:2],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor constant:-6],
        [self.contentStack.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor],
    ]];
}

- (void)onMinimize {
    self.hidden = YES;
    [self.countdownTimer invalidate];
    self.countdownTimer = nil;
    if (g_bubble) g_bubble.hidden = NO;
}

- (void)handleWinPan:(UIPanGestureRecognizer *)pan {
    CGPoint delta = [pan translationInView:self];
    CGPoint nc = CGPointMake(self.win.center.x + delta.x, self.win.center.y + delta.y);
    CGFloat hw = self.win.bounds.size.width * 0.5;
    CGFloat hh = self.win.bounds.size.height * 0.5;
    nc.x = fmax(hw + 4.0, fmin(self.bounds.size.width - hw - 4.0, nc.x));
    nc.y = fmax(hh + 4.0, fmin(self.bounds.size.height - hh - 4.0, nc.y));
    self.win.center = nc;
    [pan setTranslation:CGPointZero inView:self];
}

- (void)onTabTap:(UIButton *)sender {
    [self selectTab:sender.tag];
}

- (void)refreshSidebarLang {
    NSArray *tabs = @[
        @{@"en": @"Aimbot",   @"vi": @"Aimbot"},
        @{@"en": @"Visuals",  @"vi": @"Hiển thị"},
        @{@"en": @"Misc",     @"vi": @"Khác"},
        @{@"en": @"Settings", @"vi": @"Cài đặt"}
    ];
    for (NSInteger i = 0; i < (NSInteger)self.navButtons.count; i++) {
        [self.navButtons[i] setTitle:(g_uiLang == 1 ? tabs[i][@"vi"] : tabs[i][@"en"]) forState:UIControlStateNormal];
    }
}

- (void)selectTab:(NSInteger)idx {
    self.activeTab = idx;
    UIColor *acc = iris_accent();
    for (NSInteger i = 0; i < (NSInteger)self.navButtons.count; i++) {
        UIButton *b = self.navButtons[i];
        BOOL act = (i == idx);
        [b setTitleColor:(act ? [UIColor whiteColor] : [UIColor colorWithWhite:0.65 alpha:1.0]) forState:UIControlStateNormal];
        b.backgroundColor = act ? [acc colorWithAlphaComponent:0.18] : [UIColor clearColor];
        UIView *bar = [b viewWithTag:99];
        bar.backgroundColor = act ? acc : [UIColor clearColor];
    }
    self.topTitleLbl.textColor = acc;
    if (idx == 0) {
        self.topTitleLbl.text = tr(@"AIMBOT", @"AIMBOT");
        self.topSubLbl.text   = tr(@"Automatically aim at enemies.", @"Tự động ngắm vào kẻ địch.");
    } else if (idx == 1) {
        self.topTitleLbl.text = tr(@"VISUALS", @"HIỂN THỊ");
        self.topSubLbl.text   = tr(@"Visual improvements.", @"Cải thiện hiển thị ESP.");
    } else if (idx == 2) {
        self.topTitleLbl.text = tr(@"MISC", @"KHÁC");
        self.topSubLbl.text   = tr(@"Game enhancements.", @"Tiện ích mở rộng.");
    } else {
        self.topTitleLbl.text = tr(@"SETTINGS", @"CÀI ĐẶT");
        self.topSubLbl.text   = tr(@"Configure options.", @"Tùy chỉnh hệ thống.");
    }
    [self rebuildTabRows];
    [self.scrollView setContentOffset:CGPointZero animated:NO];
}

#pragma mark - Row Builders

- (UIView *)makeRowCard:(CGFloat)minH {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.055];
    card.layer.cornerRadius = 9;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    [card.heightAnchor constraintGreaterThanOrEqualToConstant:minH].active = YES;
    return card;
}

- (void)addToggleRow:(NSString *)title get:(BOOL (^)(void))getter set:(void (^)(BOOL))setter {
    UIView *row = [self makeRowCard:36];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [row addSubview:lbl];

    UISwitch *sw = [[UISwitch alloc] init];
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    sw.transform = CGAffineTransformMakeScale(0.78, 0.78);
    sw.onTintColor = iris_accent();
    sw.on = getter();
    [sw addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        setter(sw.isOn);
    }] forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-6],
        [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-8],
        [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
    ]];
    [self.contentStack addArrangedSubview:row];
}

- (void)addSliderRow:(NSString *)title min:(float)mn max:(float)mx fmt:(NSString *)fmt mult:(float)mult get:(float (^)(void))getter set:(void (^)(float))setter {
    UIView *row = [self makeRowCard:52];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [row addSubview:lbl];

    UILabel *valLbl = [[UILabel alloc] init];
    valLbl.translatesAutoresizingMaskIntoConstraints = NO;
    valLbl.textColor = [UIColor colorWithRed:0.49 green:0.83 blue:0.99 alpha:1.0];
    valLbl.backgroundColor = [iris_accent() colorWithAlphaComponent:0.18];
    valLbl.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightBold];
    valLbl.layer.cornerRadius = 5;
    valLbl.clipsToBounds = YES;
    float cur = fmax(mn, fmin(mx, getter()));
    valLbl.text = [NSString stringWithFormat:fmt, cur * mult];
    [row addSubview:valLbl];

    UISlider *sl = [[UISlider alloc] init];
    sl.translatesAutoresizingMaskIntoConstraints = NO;
    sl.minimumValue = mn;
    sl.maximumValue = mx;
    sl.value = cur;
    UIColor *acc = iris_accent();
    sl.minimumTrackTintColor = acc;
    sl.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.13];
    [sl setThumbImage:make_thumb_image(acc) forState:UIControlStateNormal];
    [sl addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        valLbl.text = [NSString stringWithFormat:fmt, sl.value * mult];
        setter(sl.value);
    }] forControlEvents:UIControlEventValueChanged];
    [row addSubview:sl];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.topAnchor constraintEqualToAnchor:row.topAnchor constant:7],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [valLbl.centerYAnchor constraintEqualToAnchor:lbl.centerYAnchor],
        [valLbl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [sl.topAnchor constraintEqualToAnchor:lbl.bottomAnchor constant:3],
        [sl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [sl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [sl.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-6],
    ]];
    [self.contentStack addArrangedSubview:row];
}

- (void)addColorRow:(NSString *)title rva:(uintptr_t)rva isAccent:(BOOL)isAccent {
    UIView *row = [self makeRowCard:36];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [row addSubview:lbl];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    btn.layer.cornerRadius = 7;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;

    UIView *sw = [[UIView alloc] initWithFrame:CGRectMake(4, 4, 20, 16)];
    sw.layer.cornerRadius = 4;
    sw.layer.borderWidth = 1.0;
    sw.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    sw.userInteractionEnabled = NO;
    UIColor *col = flu_get_col(rva);
    sw.backgroundColor = col;
    [btn addSubview:sw];

    CGFloat r=0, g=0, b=0, a=1;
    [col getRed:&r green:&g blue:&b alpha:&a];
    UILabel *hex = [[UILabel alloc] initWithFrame:CGRectMake(29, 0, 58, 24)];
    hex.text = [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(r*255.0), (int)lround(g*255.0), (int)lround(b*255.0)];
    hex.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    hex.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightMedium];
    [btn addSubview:hex];

    __weak typeof(self) ws = self;
    [btn addAction:[UIAction actionWithHandler:^(__kindof UIAction *act) {
        [ws openColorPickerWithTitle:title rva:rva isAccent:isAccent onUpdate:^(UIColor *nc) {
            sw.backgroundColor = nc;
            CGFloat nr=0, ng=0, nb=0, na=1;
            [nc getRed:&nr green:&ng blue:&nb alpha:&na];
            hex.text = [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(nr*255.0), (int)lround(ng*255.0), (int)lround(nb*255.0)];
        }];
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:btn];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [btn.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.widthAnchor constraintEqualToConstant:92],
        [btn.heightAnchor constraintEqualToConstant:24],
    ]];
    [self.contentStack addArrangedSubview:row];
}

- (void)addDropdownRow:(NSString *)title options:(NSArray<NSString *> *)opts get:(NSInteger (^)(void))getter set:(void (^)(NSInteger))setter {
    UIView *row = [self makeRowCard:36];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [row addSubview:lbl];

    NSInteger curIdx = getter();
    if (curIdx < 0 || curIdx >= (NSInteger)opts.count) curIdx = 0;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    btn.layer.cornerRadius = 7;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
    btn.contentEdgeInsets = UIEdgeInsetsMake(4, 9, 4, 9);
    btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    [btn setTitle:[NSString stringWithFormat:@"%@  ▾", opts[curIdx]] forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];

    __weak typeof(self) ws = self;
    [btn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        [ws openFrostedDropdownFrom:btn options:opts selected:getter() multiMode:NO multiStates:nil onSingle:^(NSInteger idx) {
            setter(idx);
            [btn setTitle:[NSString stringWithFormat:@"%@  ▾", opts[idx]] forState:UIControlStateNormal];
        } onMulti:nil];
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:btn];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [btn.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.heightAnchor constraintEqualToConstant:26],
        [btn.leadingAnchor constraintGreaterThanOrEqualToAnchor:lbl.trailingAnchor constant:8],
    ]];
    [self.contentStack addArrangedSubview:row];
}

- (void)addIgnoreMultiDropdown:(uintptr_t)slotBase {
    UIView *row = [self makeRowCard:36];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = tr(@"Ignore types", @"Bỏ qua mục tiêu");
    lbl.textColor = [UIColor whiteColor];
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    [row addSubview:lbl];

    NSArray *names = @[@"Invisible", @"Knocked", @"Vehicle"];
    NSString *(^summaryFn)(void) = ^NSString * {
        NSMutableArray *on = [NSMutableArray array];
        for (int i = 0; i < 3; i++) {
            if (flu_get_u8(slotBase + 0x1c + i)) [on addObject:names[i]];
        }
        return on.count ? [on componentsJoinedByString:@", "] : @"None";
    };

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
    btn.layer.cornerRadius = 7;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
    btn.contentEdgeInsets = UIEdgeInsetsMake(4, 9, 4, 9);
    btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    [btn setTitle:[NSString stringWithFormat:@"%@  ▾", summaryFn()] forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];

    __weak typeof(self) ws = self;
    [btn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        NSMutableArray *states = [NSMutableArray arrayWithObjects:
                                  @(flu_get_u8(slotBase + 0x1c) != 0),
                                  @(flu_get_u8(slotBase + 0x1d) != 0),
                                  @(flu_get_u8(slotBase + 0x1e) != 0), nil];
        [ws openFrostedDropdownFrom:btn options:names selected:-1 multiMode:YES multiStates:states onSingle:nil onMulti:^(NSInteger idx, BOOL checked) {
            flu_set_u8(slotBase + 0x1c + idx, checked ? 1 : 0);
            [btn setTitle:[NSString stringWithFormat:@"%@  ▾", summaryFn()] forState:UIControlStateNormal];
        }];
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:btn];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [btn.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [btn.heightAnchor constraintEqualToConstant:26],
        [btn.leadingAnchor constraintGreaterThanOrEqualToAnchor:lbl.trailingAnchor constant:8],
    ]];
    [self.contentStack addArrangedSubview:row];
}

#pragma mark - Frosted Dropdown Popover

- (void)closeDropdown {
    [self.dropdownOverlay removeFromSuperview];
    self.dropdownOverlay = nil;
}

- (void)openFrostedDropdownFrom:(UIButton *)anchor
                        options:(NSArray<NSString *> *)opts
                       selected:(NSInteger)selIdx
                      multiMode:(BOOL)multi
                    multiStates:(NSMutableArray<NSNumber *> *)states
                       onSingle:(void (^)(NSInteger))onSingle
                        onMulti:(void (^)(NSInteger, BOOL))onMulti {
    [self closeDropdown];
    UIView *overlay = [[UIView alloc] initWithFrame:self.win.bounds];
    overlay.backgroundColor = [UIColor clearColor];
    UITapGestureRecognizer *bgTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeDropdown)];
    [overlay addGestureRecognizer:bgTap];
    [self.win addSubview:overlay];
    self.dropdownOverlay = overlay;

    CGRect ar = [anchor convertRect:anchor.bounds toView:self.win];
    CGFloat mw = fmax(160.0, ar.size.width + 24.0);
    CGFloat itemH = 30.0;
    CGFloat mh = fmin(168.0, opts.count * itemH + 8.0);
    CGFloat top = (CGRectGetMaxY(ar) + 4 + mh > self.win.bounds.size.height - 8)
                    ? fmax(8.0, ar.origin.y - mh - 4)
                    : CGRectGetMaxY(ar) + 4;
    CGFloat left = fmax(8.0, fmin(self.win.bounds.size.width - mw - 8.0, CGRectGetMaxX(ar) - mw));

    UIView *menu = [[UIView alloc] initWithFrame:CGRectMake(left, top, mw, mh)];
    menu.backgroundColor = [UIColor colorWithRed:0.141 green:0.153 blue:0.173 alpha:0.98];
    menu.layer.cornerRadius = 10;
    menu.layer.borderWidth = 1.0;
    menu.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    menu.clipsToBounds = YES;
    [overlay addSubview:menu];

    UIScrollView *sv = [[UIScrollView alloc] initWithFrame:menu.bounds];
    sv.contentSize = CGSizeMake(mw, opts.count * itemH + 8.0);
    [menu addSubview:sv];

    UIColor *acc = iris_accent();
    __weak typeof(self) ws = self;
    for (NSInteger i = 0; i < (NSInteger)opts.count; i++) {
        UIButton *it = [UIButton buttonWithType:UIButtonTypeCustom];
        it.frame = CGRectMake(4, 4 + i * itemH, mw - 8, itemH);
        it.layer.cornerRadius = 7;
        BOOL active = multi ? [states[i] boolValue] : (i == selIdx);
        it.backgroundColor = active ? [acc colorWithAlphaComponent:0.20] : [UIColor clearColor];
        it.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        it.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 24);
        it.titleLabel.font = [UIFont systemFontOfSize:12 weight:(active ? UIFontWeightSemibold : UIFontWeightRegular)];
        [it setTitle:opts[i] forState:UIControlStateNormal];
        [it setTitleColor:(active ? [UIColor colorWithRed:0.49 green:0.83 blue:0.99 alpha:1.0] : [UIColor whiteColor]) forState:UIControlStateNormal];

        UILabel *chk = [[UILabel alloc] initWithFrame:CGRectMake(mw - 30, 0, 18, itemH)];
        chk.text = active ? @"✓" : @"";
        chk.textColor = acc;
        chk.font = [UIFont boldSystemFontOfSize:12];
        [it addSubview:chk];

        [it addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            if (multi) {
                BOOL nv = ![states[i] boolValue];
                states[i] = @(nv);
                it.backgroundColor = nv ? [acc colorWithAlphaComponent:0.20] : [UIColor clearColor];
                chk.text = nv ? @"✓" : @"";
                if (onMulti) onMulti(i, nv);
            } else {
                if (onSingle) onSingle(i);
                [ws closeDropdown];
            }
        }] forControlEvents:UIControlEventTouchUpInside];
        [sv addSubview:it];
    }
}

#pragma mark - In-Menu RGBA Color Picker

- (void)closePicker {
    [self.pickerOverlay removeFromSuperview];
    self.pickerOverlay = nil;
}

- (void)openColorPickerWithTitle:(NSString *)title rva:(uintptr_t)rva isAccent:(BOOL)isAccent onUpdate:(void (^)(UIColor *))onUpdate {
    [self closePicker];
    UIView *overlay = [[UIView alloc] initWithFrame:self.win.bounds];
    overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    [self.win addSubview:overlay];
    self.pickerOverlay = overlay;

    CGFloat pw = fmin(340.0, overlay.bounds.size.width - 20.0);
    CGFloat ph = fmin(290.0, overlay.bounds.size.height - 16.0);
    UIView *modal = [[UIView alloc] initWithFrame:CGRectMake((overlay.bounds.size.width - pw) * 0.5, (overlay.bounds.size.height - ph) * 0.5, pw, ph)];
    modal.backgroundColor = [UIColor colorWithRed:0.141 green:0.153 blue:0.173 alpha:0.98];
    modal.layer.cornerRadius = 14;
    modal.layer.borderWidth = 1.0;
    modal.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    modal.clipsToBounds = YES;
    [overlay addSubview:modal];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 10, pw - 50, 22)];
    hdr.text = title;
    hdr.textColor = [UIColor whiteColor];
    hdr.font = [UIFont boldSystemFontOfSize:13];
    [modal addSubview:hdr];

    UIButton *xBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    xBtn.frame = CGRectMake(pw - 34, 8, 24, 24);
    xBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.1];
    xBtn.layer.cornerRadius = 7;
    [xBtn setTitle:@"✕" forState:UIControlStateNormal];
    [xBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    xBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [xBtn addTarget:self action:@selector(closePicker) forControlEvents:UIControlEventTouchUpInside];
    [modal addSubview:xBtn];

    __block CGFloat cr = 0, cg = 0, cb = 0, ca = 1;
    [flu_get_col(rva) getRed:&cr green:&cg blue:&cb alpha:&ca];

    UILabel *prev = [[UILabel alloc] initWithFrame:CGRectMake(12, 38, pw - 24, 28)];
    prev.layer.cornerRadius = 8;
    prev.layer.borderWidth = 1.0;
    prev.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.2].CGColor;
    prev.clipsToBounds = YES;
    prev.textAlignment = NSTextAlignmentCenter;
    prev.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightBold];
    [modal addSubview:prev];

    NSMutableArray<UISlider *> *sliders = [NSMutableArray array];
    NSMutableArray<UILabel *> *nums = [NSMutableArray array];
    __weak typeof(self) ws = self;

    void (^refreshFn)(BOOL) = ^(BOOL writeMem) {
        UIColor *curCol = [UIColor colorWithRed:cr green:cg blue:cb alpha:ca];
        if (writeMem) {
            flu_set_col(rva, cr, cg, cb, ca);
            if (onUpdate) onUpdate(curCol);
        }
        prev.backgroundColor = curCol;
        prev.textColor = iris_contrast_fg(cr, cg, cb, ca);
        int ir = (int)lround(cr * 255.0), ig = (int)lround(cg * 255.0), ib = (int)lround(cb * 255.0), ia = (int)lround(ca * 100.0);
        prev.text = [NSString stringWithFormat:@"#%02X%02X%02X • Alpha %d%%", ir, ig, ib, ia];
        if (sliders.count == 4) {
            sliders[0].value = cr * 255.0; sliders[1].value = cg * 255.0;
            sliders[2].value = cb * 255.0; sliders[3].value = ca * 100.0;
            nums[0].text = [NSString stringWithFormat:@"%d", ir];
            nums[1].text = [NSString stringWithFormat:@"%d", ig];
            nums[2].text = [NSString stringWithFormat:@"%d", ib];
            nums[3].text = [NSString stringWithFormat:@"%d%%", ia];
        }
    };

    int pr[14][3] = {
        {255,255,255},{239,68,68},{249,115,22},{250,204,21},{132,204,22},{34,197,94},{6,182,212},
        {56,189,248},{10,132,255},{99,102,241},{168,85,247},{236,72,153},{148,163,184},{15,23,42}
    };
    CGFloat gap = 6.0;
    CGFloat cellW = (pw - 24.0 - gap * 6.0) / 7.0;
    for (int i = 0; i < 14; i++) {
        int row = i / 7, col = i % 7;
        UIButton *pbtn = [UIButton buttonWithType:UIButtonTypeCustom];
        pbtn.frame = CGRectMake(12 + col * (cellW + gap), 74 + row * 26, cellW, 21);
        pbtn.backgroundColor = [UIColor colorWithRed:pr[i][0]/255.0 green:pr[i][1]/255.0 blue:pr[i][2]/255.0 alpha:1.0];
        pbtn.layer.cornerRadius = 6;
        pbtn.layer.borderWidth = 1.0;
        pbtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
        CGFloat nr = pr[i][0]/255.0, ng = pr[i][1]/255.0, nb = pr[i][2]/255.0;
        [pbtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            cr = nr; cg = ng; cb = nb;
            refreshFn(YES);
        }] forControlEvents:UIControlEventTouchUpInside];
        [modal addSubview:pbtn];
    }

    NSArray *chNames = @[@"R", @"G", @"B", @"A"];
    UIColor *acc = iris_accent();
    for (int i = 0; i < 4; i++) {
        CGFloat y = 132 + i * 27;
        UILabel *cl = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 16, 22)];
        cl.text = chNames[i];
        cl.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        cl.font = [UIFont boldSystemFontOfSize:11];
        [modal addSubview:cl];

        UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(30, y, pw - 82, 22)];
        s.minimumValue = (i == 3) ? 10.0 : 0.0;
        s.maximumValue = (i == 3) ? 100.0 : 255.0;
        s.minimumTrackTintColor = acc;
        s.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.13];
        [s setThumbImage:make_thumb_image(acc) forState:UIControlStateNormal];
        [s addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            if (i == 0) cr = s.value / 255.0;
            else if (i == 1) cg = s.value / 255.0;
            else if (i == 2) cb = s.value / 255.0;
            else ca = s.value / 100.0;
            refreshFn(YES);
        }] forControlEvents:UIControlEventValueChanged];
        [modal addSubview:s];
        [sliders addObject:s];

        UILabel *nl = [[UILabel alloc] initWithFrame:CGRectMake(pw - 48, y, 36, 22)];
        nl.textColor = [UIColor colorWithRed:0.49 green:0.83 blue:0.99 alpha:1.0];
        nl.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightBold];
        nl.textAlignment = NSTextAlignmentRight;
        [modal addSubview:nl];
        [nums addObject:nl];
    }

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    doneBtn.frame = CGRectMake(12, ph - 42, pw - 24, 32);
    doneBtn.backgroundColor = acc;
    doneBtn.layer.cornerRadius = 9;
    [doneBtn setTitle:tr(@"Done", @"Xong") forState:UIControlStateNormal];
    CGFloat ar = 0, ag = 0, ab = 0, aa = 1;
    [acc getRed:&ar green:&ag blue:&ab alpha:&aa];
    [doneBtn setTitleColor:iris_contrast_fg(ar, ag, ab, 1.0) forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [doneBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        [ws closePicker];
        if (isAccent) {
            CGPoint savedOff = ws.scrollView.contentOffset;
            [ws selectTab:ws.activeTab];
            [ws.scrollView setContentOffset:savedOff animated:NO];
        }
    }] forControlEvents:UIControlEventTouchUpInside];
    [modal addSubview:doneBtn];

    refreshFn(NO);
}

#pragma mark - Tab Content

- (void)rebuildTabRows {
    for (UIView *v in [self.contentStack.arrangedSubviews copy]) {
        [self.contentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    self.settingsTimeLbl = nil;
    __weak typeof(self) ws = self;

    if (self.activeTab == 0) {
        int32_t cfgIdx = flu_get_i32(kRvaAimWeaponIdx);
        if (cfgIdx < 0 || cfgIdx > 9) cfgIdx = 0;
        uintptr_t slot = kRvaAimSlotsBase + (uintptr_t)cfgIdx * kAimSlotStride;

        [self addToggleRow:tr(@"Master switch", @"Công tắc tổng")
                       get:^BOOL { return flu_get_u8(kRvaAimMaster) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaAimMaster, v ? 1 : 0); }];

        [self addDropdownRow:tr(@"Aimbot config", @"Cấu hình theo súng")
                     options:@[@"Global",@"Fist",@"Rifle",@"Sniper",@"Pistol",@"SMG",@"Shotgun",@"LMG",@"DMR",@"Melee"]
                         get:^NSInteger { return flu_get_i32(kRvaAimWeaponIdx); }
                         set:^(NSInteger i) { flu_set_i32(kRvaAimWeaponIdx, (int32_t)i); [ws rebuildTabRows]; }];

        if (cfgIdx > 0) {
            [self addToggleRow:tr(@"Override global config", @"Ghi đè cấu hình chung")
                           get:^BOOL { return flu_get_u8(slot + 0x00) != 0; }
                           set:^(BOOL v) { flu_set_u8(slot + 0x00, v ? 1 : 0); }];
        }
        [self addToggleRow:tr(@"Enabled", @"Bật Aimbot")
                       get:^BOOL { return flu_get_u8(slot + 0x01) != 0; }
                       set:^(BOOL v) { flu_set_u8(slot + 0x01, v ? 1 : 0); }];

        [self addDropdownRow:tr(@"Aiming method", @"Kiểu ngắm")
                     options:@[@"Camera", @"Silent"]
                         get:^NSInteger { return flu_get_i32(slot + 0x04); }
                         set:^(NSInteger i) { flu_set_i32(slot + 0x04, (int32_t)i); }];

        [self addToggleRow:tr(@"Show FOV circle", @"Hiện vòng FOV")
                       get:^BOOL { return flu_get_u8(slot + 0x08) != 0; }
                       set:^(BOOL v) { flu_set_u8(slot + 0x08, v ? 1 : 0); }];

        [self addColorRow:tr(@"FOV circle color", @"Màu vòng FOV") rva:(slot + 0x0c) isAccent:NO];
        [self addIgnoreMultiDropdown:slot];

        [self addToggleRow:tr(@"Force lock", @"Khóa cứng mục tiêu")
                       get:^BOOL { return flu_get_u8(slot + 0x1f) != 0; }
                       set:^(BOOL v) { flu_set_u8(slot + 0x1f, v ? 1 : 0); }];

        [self addDropdownRow:tr(@"Hitbox", @"Vị trí ngắm (Hitbox)")
                     options:@[@"Head",@"Neck",@"Hips",@"Spine",@"Nearest",@"Randomized",@"Cycle",
                               @"Arm",@"Leg",@"Left arm",@"Right arm",@"Left forearm",@"Right forearm",
                               @"Left hand",@"Right hand",@"Left leg",@"Right leg",@"Left foot",@"Right foot"]
                         get:^NSInteger { return flu_get_i32(slot + 0x20); }
                         set:^(NSInteger i) { flu_set_i32(slot + 0x20, (int32_t)i); }];

        [self addDropdownRow:tr(@"Target priority", @"Ưu tiên mục tiêu")
                     options:@[@"Closest by distance", @"Closest to crosshair", @"Lowest health"]
                         get:^NSInteger { return flu_get_i32(slot + 0x24); }
                         set:^(NSInteger i) { flu_set_i32(slot + 0x24, (int32_t)i); }];

        [self addDropdownRow:tr(@"Trigger on", @"Kích hoạt khi")
                     options:@[@"Always", @"Shooting", @"Aiming", @"Shooting or aiming"]
                         get:^NSInteger { return flu_get_i32(slot + 0x28); }
                         set:^(NSInteger i) { flu_set_i32(slot + 0x28, (int32_t)i); }];

        [self addSliderRow:@"FOV" min:0 max:360 fmt:@"%.0f°" mult:1.0f
                       get:^float { return flu_get_f32(slot + 0x2c); }
                       set:^(float v) { flu_set_f32(slot + 0x2c, v); }];

        [self addSliderRow:tr(@"Max distance", @"Khoảng cách tối đa") min:0 max:500 fmt:@"%.0fm" mult:1.0f
                       get:^float { return flu_get_f32(slot + 0x30); }
                       set:^(float v) { flu_set_f32(slot + 0x30, v); }];

        [self addSliderRow:tr(@"Lock-on speed", @"Tốc độ ghìm tâm") min:0 max:1 fmt:@"%.0f%%" mult:100.0f
                       get:^float { return flu_get_f32(slot + 0x34); }
                       set:^(float v) { flu_set_f32(slot + 0x34, v); }];

        [self addSliderRow:tr(@"Hit chance", @"Tỉ lệ trúng") min:0 max:100 fmt:@"%.0f%%" mult:1.0f
                       get:^float { return flu_get_f32(slot + 0x38); }
                       set:^(float v) { flu_set_f32(slot + 0x38, v); }];

    } else if (self.activeTab == 1) {
        [self addToggleRow:tr(@"Enemy ESP", @"Bật ESP Kẻ địch")
                       get:^BOOL { return flu_get_u8(kRvaEspMaster) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspMaster, v ? 1 : 0); }];

        [self addToggleRow:tr(@"Line", @"Đường kẻ (Line)")
                       get:^BOOL { return flu_get_u8(kRvaEspLine) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspLine, v ? 1 : 0); }];
        [self addColorRow:tr(@"Line color", @"Màu đường kẻ") rva:kRvaEspLineCol isAccent:NO];

        [self addToggleRow:tr(@"Box", @"Khung (Box)")
                       get:^BOOL { return flu_get_u8(kRvaEspBox) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspBox, v ? 1 : 0); }];
        [self addColorRow:tr(@"Box visible color", @"Màu khung thấy địch") rva:kRvaEspBoxVisCol isAccent:NO];
        [self addColorRow:tr(@"Box invisible color", @"Màu khung sau tường") rva:kRvaEspBoxInvCol isAccent:NO];

        [self addToggleRow:tr(@"Health", @"Thanh máu")
                       get:^BOOL { return flu_get_u8(kRvaEspHealth) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspHealth, v ? 1 : 0); }];
        [self addToggleRow:tr(@"Nickname", @"Tên người chơi")
                       get:^BOOL { return flu_get_u8(kRvaEspNickname) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspNickname, v ? 1 : 0); }];
        [self addToggleRow:tr(@"Distance", @"Khoảng cách")
                       get:^BOOL { return flu_get_u8(kRvaEspDistance) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspDistance, v ? 1 : 0); }];

        [self addToggleRow:tr(@"Skeleton", @"Hiện khung xương")
                       get:^BOOL { return flu_get_u8(kRvaEspSkeleton) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspSkeleton, v ? 1 : 0); }];
        [self addColorRow:tr(@"Bone visible color", @"Màu xương thấy địch") rva:kRvaEspBoneVisCol isAccent:NO];
        [self addColorRow:tr(@"Bone invisible color", @"Màu xương sau tường") rva:kRvaEspBoneInvCol isAccent:NO];
        [self addSliderRow:tr(@"Skeleton bone thickness", @"Độ dày khung xương") min:0.5 max:5.0 fmt:@"%.1fpx" mult:1.0f
                       get:^float { return flu_get_f32(kRvaEspBoneThick); }
                       set:^(float v) { flu_set_f32(kRvaEspBoneThick, v); }];

        [self addToggleRow:tr(@"Nearby enemies count", @"Đếm địch ở gần")
                       get:^BOOL { return flu_get_u8(kRvaEspCounter) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaEspCounter, v ? 1 : 0); }];
        [self addColorRow:tr(@"Counter text color", @"Màu chữ bộ đếm") rva:kRvaEspCounterCol isAccent:NO];
        [self addSliderRow:tr(@"Counter text size", @"Cỡ chữ bộ đếm") min:8 max:32 fmt:@"%.0fpx" mult:1.0f
                       get:^float { return flu_get_f32(kRvaEspCounterSize); }
                       set:^(float v) { flu_set_f32(kRvaEspCounterSize, v); }];

        [self addColorRow:tr(@"Text color", @"Màu chữ") rva:kRvaEspTextCol isAccent:NO];
        [self addSliderRow:tr(@"Text size", @"Cỡ chữ") min:8 max:32 fmt:@"%.0fpx" mult:1.0f
                       get:^float { return flu_get_f32(kRvaEspTextSize); }
                       set:^(float v) { flu_set_f32(kRvaEspTextSize, v); flu_set_f32(kRvaEspDistSize, v); }];

    } else if (self.activeTab == 2) {
        UIView *warn = [[UIView alloc] init];
        warn.backgroundColor = [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:0.12];
        warn.layer.cornerRadius = 9;
        warn.layer.borderWidth = 1.0;
        warn.layer.borderColor = [UIColor colorWithRed:0.96 green:0.62 blue:0.04 alpha:0.32].CGColor;
        UILabel *wl = [[UILabel alloc] init];
        wl.translatesAutoresizingMaskIntoConstraints = NO;
        wl.text = tr(@"These features are only for fun and may be unsafe. Use them at your own risk!",
                     @"Các tính năng này chỉ để giải trí và có thể không an toàn. Tự cân nhắc khi bật!");
        wl.textColor = [UIColor colorWithRed:0.98 green:0.75 blue:0.14 alpha:1.0];
        wl.font = [UIFont systemFontOfSize:11];
        wl.numberOfLines = 0;
        [warn addSubview:wl];
        [NSLayoutConstraint activateConstraints:@[
            [wl.topAnchor constraintEqualToAnchor:warn.topAnchor constant:8],
            [wl.bottomAnchor constraintEqualToAnchor:warn.bottomAnchor constant:-8],
            [wl.leadingAnchor constraintEqualToAnchor:warn.leadingAnchor constant:10],
            [wl.trailingAnchor constraintEqualToAnchor:warn.trailingAnchor constant:-10],
        ]];
        [self.contentStack addArrangedSubview:warn];

        [self addToggleRow:tr(@"No fog", @"Xóa sương mù")
                       get:^BOOL { return flu_get_u8(kRvaMiscNoFog) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscNoFog, v ? 1 : 0); }];
        [self addToggleRow:tr(@"No weapon spread", @"Không giật / tụ tâm")
                       get:^BOOL { return flu_get_u8(kRvaMiscNoSpread) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscNoSpread, v ? 1 : 0); }];
        [self addToggleRow:tr(@"Instant loot", @"Nhặt đồ nhanh")
                       get:^BOOL { return flu_get_u8(kRvaMiscInstLoot) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscInstLoot, v ? 1 : 0); }];
        [self addToggleRow:tr(@"Aspect ratio", @"Tỉ lệ khung hình")
                       get:^BOOL { return flu_get_u8(kRvaMiscAspectOn) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscAspectOn, v ? 1 : 0); }];
        [self addSliderRow:tr(@"Ratio", @"Tỉ lệ") min:1.0 max:2.5 fmt:@"%.2f" mult:1.0f
                       get:^float { return flu_get_f32(kRvaMiscRatio); }
                       set:^(float v) { flu_set_f32(kRvaMiscRatio, v); }];
        [self addToggleRow:tr(@"Auto-fire", @"Tự động bắn")
                       get:^BOOL { return flu_get_u8(kRvaMiscAutoFire) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscAutoFire, v ? 1 : 0); }];
        [self addSliderRow:tr(@"Delay between shots", @"Độ trễ giữa phát bắn") min:0.0 max:0.5 fmt:@"%.0fms" mult:1000.0f
                       get:^float { return flu_get_f32(kRvaMiscShotDelay); }
                       set:^(float v) { flu_set_f32(kRvaMiscShotDelay, v); }];
        [self addToggleRow:tr(@"Spinbot", @"Xoay Spinbot")
                       get:^BOOL { return flu_get_u8(kRvaMiscSpinbot) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscSpinbot, v ? 1 : 0); }];
        [self addSliderRow:tr(@"Speed", @"Tốc độ") min:180 max:2160 fmt:@"%.0f" mult:1.0f
                       get:^float { return flu_get_f32(kRvaMiscSpinSpeed); }
                       set:^(float v) { flu_set_f32(kRvaMiscSpinSpeed, v); }];
        [self addToggleRow:tr(@"Creator Badge", @"Huy hiệu Creator")
                       get:^BOOL { return flu_get_u8(kRvaMiscBadge) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscBadge, v ? 1 : 0); }];
        [self addToggleRow:tr(@"Ghost Mode", @"Chế độ Ghost")
                       get:^BOOL { return flu_get_u8(kRvaMiscGhost) != 0; }
                       set:^(BOOL v) { flu_set_u8(kRvaMiscGhost, v ? 1 : 0); }];

        UIButton *resetGuestBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        resetGuestBtn.layer.cornerRadius = 8;
        resetGuestBtn.backgroundColor = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:0.16];
        resetGuestBtn.layer.borderWidth = 1.0;
        resetGuestBtn.layer.borderColor = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:0.38].CGColor;
        [resetGuestBtn setTitle:tr(@"Reset Guest Account", @"Reset Acc Khách") forState:UIControlStateNormal];
        [resetGuestBtn setTitleColor:[UIColor colorWithRed:0.99 green:0.65 blue:0.65 alpha:1.0] forState:UIControlStateNormal];
        resetGuestBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [resetGuestBtn.heightAnchor constraintEqualToConstant:34].active = YES;
        __weak UIButton *weakResetBtn = resetGuestBtn;
        [resetGuestBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            BOOL ok = iris_reset_guest_account();
            [weakResetBtn setTitle:(ok ? tr(@"Guest Reset OK!", @"Đã Reset Acc Khách!") : tr(@"Reset Failed (Not Ready)", @"Reset thất bại (Chưa sẵn sàng)")) forState:UIControlStateNormal];
        }] forControlEvents:UIControlEventTouchUpInside];
        [self.contentStack addArrangedSubview:resetGuestBtn];

    } else {
        UIView *info = [self makeRowCard:48];
        UILabel *kLbl = [[UILabel alloc] init];
        kLbl.translatesAutoresizingMaskIntoConstraints = NO;
        kLbl.text = flu_is_loaded()
            ? [NSString stringWithFormat:@"OB56 1.2.1 | 1.35.1 • Key: %@", g_activeKey ?: @"Active"]
            : [NSString stringWithFormat:@"Key: %@\n%@", g_activeKey ?: @"Active", iris_standalone_status()];
        kLbl.textColor = [UIColor whiteColor];
        kLbl.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightSemibold];
        kLbl.numberOfLines = 0;
        [info addSubview:kLbl];

        UILabel *tLbl = [[UILabel alloc] init];
        tLbl.translatesAutoresizingMaskIntoConstraints = NO;
        tLbl.text = [NSString stringWithFormat:@"%@ %@", tr(@"Subscription time left:", @"Thời hạn Key còn lại:"), format_remaining(NO)];
        tLbl.textColor = [UIColor colorWithRed:0.22 green:0.74 blue:0.97 alpha:1.0];
        tLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        tLbl.numberOfLines = 0;
        [info addSubview:tLbl];
        self.settingsTimeLbl = tLbl;

        [NSLayoutConstraint activateConstraints:@[
            [kLbl.topAnchor constraintEqualToAnchor:info.topAnchor constant:8],
            [kLbl.leadingAnchor constraintEqualToAnchor:info.leadingAnchor constant:10],
            [kLbl.trailingAnchor constraintEqualToAnchor:info.trailingAnchor constant:-10],
            [tLbl.topAnchor constraintEqualToAnchor:kLbl.bottomAnchor constant:3],
            [tLbl.leadingAnchor constraintEqualToAnchor:info.leadingAnchor constant:10],
            [tLbl.trailingAnchor constraintEqualToAnchor:info.trailingAnchor constant:-10],
            [tLbl.bottomAnchor constraintEqualToAnchor:info.bottomAnchor constant:-8],
        ]];
        [self.contentStack addArrangedSubview:info];

        [self addColorRow:tr(@"Accent color", @"Màu chủ đạo") rva:kRvaSetAccentCol isAccent:YES];
        [self addToggleRow:tr(@"Streamproof", @"Ẩn khi quay/livestream")
                       get:^BOOL { return flu_get_u8(kRvaSetStreamproof) != 0; }
                       set:^(BOOL v) { iris_apply_streamproof(v); }];

        [self addDropdownRow:tr(@"Language", @"Ngôn ngữ")
                     options:@[@"English", @"Tiếng Việt", @"Русский", @"Español", @"Português", @"中文", @"ไทย"]
                         get:^NSInteger { return g_uiLang; }
                         set:^(NSInteger i) {
                             g_uiLang = i;
                             flu_set_i32(kRvaSetLanguage, (i >= 2) ? (int32_t)(i - 1) : 0);
                             [[NSUserDefaults standardUserDefaults] setInteger:i forKey:kSavedLangPref];
                             [ws refreshSidebarLang];
                             [ws selectTab:3];
                         }];

        BOOL isSilent = (flu_get_u8(kRvaSetSilentMode) != 0);
        UIButton *silentBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        silentBtn.layer.cornerRadius = 8;
        silentBtn.backgroundColor = isSilent ? [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:0.2] : iris_accent();
        [silentBtn setTitle:(isSilent ? tr(@"Disable silent mode", @"Tắt chế độ im lặng") : tr(@"Enable silent mode", @"Bật chế độ im lặng")) forState:UIControlStateNormal];
        [silentBtn setTitleColor:(isSilent ? [UIColor colorWithRed:0.99 green:0.65 blue:0.65 alpha:1.0] : [UIColor whiteColor]) forState:UIControlStateNormal];
        silentBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [silentBtn.heightAnchor constraintEqualToConstant:34].active = YES;
        [silentBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            flu_set_u8(kRvaSetSilentMode, isSilent ? 0 : 1);
            [ws rebuildTabRows];
        }] forControlEvents:UIControlEventTouchUpInside];
        [self.contentStack addArrangedSubview:silentBtn];

        UIStackView *slRow = [[UIStackView alloc] init];
        slRow.axis = UILayoutConstraintAxisHorizontal;
        slRow.distribution = UIStackViewDistributionFillEqually;
        slRow.spacing = 8;

        UIButton *saveBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        saveBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
        saveBtn.layer.cornerRadius = 8;
        saveBtn.layer.borderWidth = 1.0;
        saveBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
        [saveBtn setTitle:tr(@"Save settings", @"Lưu cài đặt") forState:UIControlStateNormal];
        [saveBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        saveBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [saveBtn.heightAnchor constraintEqualToConstant:34].active = YES;
        [saveBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            save_flu_settings();
            [saveBtn setTitle:tr(@"Saved!", @"Đã lưu!") forState:UIControlStateNormal];
        }] forControlEvents:UIControlEventTouchUpInside];

        UIButton *loadBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        loadBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
        loadBtn.layer.cornerRadius = 8;
        loadBtn.layer.borderWidth = 1.0;
        loadBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.13].CGColor;
        [loadBtn setTitle:tr(@"Load settings", @"Tải cài đặt") forState:UIControlStateNormal];
        [loadBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        loadBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [loadBtn.heightAnchor constraintEqualToConstant:34].active = YES;
        [loadBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            load_flu_settings();
            [ws refreshSidebarLang];
            [ws selectTab:3];
        }] forControlEvents:UIControlEventTouchUpInside];

        [slRow addArrangedSubview:saveBtn];
        [slRow addArrangedSubview:loadBtn];
        [self.contentStack addArrangedSubview:slRow];

        UIButton *logoutBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        logoutBtn.layer.cornerRadius = 8;
        logoutBtn.backgroundColor = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:0.14];
        logoutBtn.layer.borderWidth = 1.0;
        logoutBtn.layer.borderColor = [UIColor colorWithRed:0.94 green:0.27 blue:0.27 alpha:0.35].CGColor;
        [logoutBtn setTitle:tr(@"Switch Key / Logout", @"Đổi Key / Đăng xuất") forState:UIControlStateNormal];
        [logoutBtn setTitleColor:[UIColor colorWithRed:0.99 green:0.65 blue:0.65 alpha:1.0] forState:UIControlStateNormal];
        logoutBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [logoutBtn.heightAnchor constraintEqualToConstant:34].active = YES;
        [logoutBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
            g_verified = NO;
            g_activeKey = @"";
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:kSavedKeyPref];
            hide_floating_ui();
            ensure_gate(@"");
        }] forControlEvents:UIControlEventTouchUpInside];
        [self.contentStack addArrangedSubview:logoutBtn];
    }
}

@end

#pragma mark - UI Lifecycle & Metal Hook

static void hide_floating_ui(void) {
    iris_standalone_set_verified(NO);
    if (g_menu) {
        [g_menu.countdownTimer invalidate];
        g_menu.countdownTimer = nil;
        [g_menu removeFromSuperview];
        g_menu = nil;
    }
    if (g_bubble) {
        [g_bubble removeFromSuperview];
        g_bubble = nil;
    }
}

static void show_floating_ui(void) {
    iris_standalone_start(g_verified, flu_is_loaded());
    if (g_fluMtkView && [g_fluMtkView respondsToSelector:@selector(setPaused:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(g_fluMtkView, @selector(setPaused:), NO);
    }
    UIWindow *win = active_window();
    if (!win) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (g_verified) show_floating_ui();
        });
        return;
    }
    if (!g_bubble) {
        g_bubble = [[IrisBubbleView alloc] initWithFrame:CGRectMake(20, 72, 56, 56)];
        g_bubble.onTap = ^{
            UIWindow *curWin = active_window();
            if (!curWin) return;
            if (!g_menu) {
                g_menu = [[IrisMenuOverlay alloc] initWithFrame:curWin.bounds];
                g_menu.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [curWin addSubview:g_menu];
            } else {
                g_menu.frame = curWin.bounds;
                [curWin bringSubviewToFront:g_menu];
                g_menu.hidden = NO;
                [g_menu startTimer];
                [g_menu rebuildTabRows];
            }
            g_bubble.hidden = YES;
        };
        [win addSubview:g_bubble];
    }
    [win bringSubviewToFront:g_bubble];
}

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
    if (g_gateVC && !g_gateVC.presentingViewController) {
        g_gateVC = nil;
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
static IMP orig_loadView = NULL;

static void hook_drawInMTKView(id self, SEL _cmd, id view) {
    // Always suppress Flu stock menu and keep its MTKView non-interactive
    flu_set_u8(kRvaMenuOpen, 0);
    if (view) g_fluMtkView = view;
    if (view && [view isKindOfClass:[UIView class]]) {
        UIView *v = (UIView *)view;
        if (v.userInteractionEnabled) v.userInteractionEnabled = NO;
    }

    if (!g_verified) {
        flu_set_u8(kRvaAimMaster, 0);
        flu_set_u8(kRvaEspMaster, 0);
        if (view && [view respondsToSelector:@selector(setPaused:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(view, @selector(setPaused:), YES);
        }
        return;
    }
    if (g_expiresAt > 0 && time(NULL) >= g_expiresAt) {
        g_verified = NO;
        flu_set_u8(kRvaAimMaster, 0);
        flu_set_u8(kRvaEspMaster, 0);
        if (view && [view respondsToSelector:@selector(setPaused:)]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(view, @selector(setPaused:), YES);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            hide_floating_ui();
            ensure_gate(@"");
        });
        return;
    }
    if (view && [view respondsToSelector:@selector(isPaused)] && [view respondsToSelector:@selector(setPaused:)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(view, @selector(isPaused))) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(view, @selector(setPaused:), NO);
        }
    }
    if (orig_drawInMTKView) {
        ((void (*)(id, SEL, id))orig_drawInMTKView)(self, _cmd, view);
    }
}

static void hook_loadView(id self, SEL _cmd) {
    if (orig_loadView) {
        ((void (*)(id, SEL))orig_loadView)(self, _cmd);
    }
    flu_set_u8(kRvaMenuOpen, 0);
    if ([self respondsToSelector:@selector(view)]) {
        UIView *v = ((UIView *(*)(id, SEL))objc_msgSend)(self, @selector(view));
        if (v && v.userInteractionEnabled) v.userInteractionEnabled = NO;
    }
}

// Block Flu's touch input and 3-finger tap menu toggle completely
static void hook_touchesNoop(id self, SEL _cmd, NSSet *touches, UIEvent *event) {
    flu_set_u8(kRvaMenuOpen, 0);
}
static void hook_updateIONoop(id self, SEL _cmd, UIEvent *event) {
    flu_set_u8(kRvaMenuOpen, 0);
}
static id hook_hitTestNil(id self, SEL _cmd, CGPoint pt, UIEvent *event) {
    return nil;
}
static BOOL hook_pointInsideNo(id self, SEL _cmd, CGPoint pt, UIEvent *event) {
    return NO;
}

static void install_menu_hook(void) {
    if (g_menuHooked) return;
    Class mtkCls = NSClassFromString(@"_V8h5zVc");
    if (!mtkCls) return;
    Method lv = class_getInstanceMethod(mtkCls, @selector(loadView));
    if (lv) {
        orig_loadView = method_setImplementation(lv, (IMP)hook_loadView);
    }
    Method m = class_getInstanceMethod(mtkCls, NSSelectorFromString(@"drawInMTKView:"));
    if (m) {
        orig_drawInMTKView = method_setImplementation(m, (IMP)hook_drawInMTKView);
        g_menuHooked = YES;
    }
    for (NSString *selName in @[@"touchesBegan:withEvent:", @"touchesMoved:withEvent:", @"touchesEnded:withEvent:", @"touchesCancelled:withEvent:"]) {
        Method tm = class_getInstanceMethod(mtkCls, NSSelectorFromString(selName));
        if (tm) method_setImplementation(tm, (IMP)hook_touchesNoop);
    }
    Method uio = class_getInstanceMethod(mtkCls, NSSelectorFromString(@"updateIOWithTouchEvent:"));
    if (uio) method_setImplementation(uio, (IMP)hook_updateIONoop);

    Class vwCls = NSClassFromString(@"_V7r4nVw");
    if (vwCls) {
        Method ht = class_getInstanceMethod(vwCls, @selector(hitTest:withEvent:));
        if (ht) method_setImplementation(ht, (IMP)hook_hitTestNil);
    }
    Class cvCls = NSClassFromString(@"_V2w6jCv");
    if (cvCls) {
        Method pi = class_getInstanceMethod(cvCls, @selector(pointInside:withEvent:));
        if (pi) method_setImplementation(pi, (IMP)hook_pointInsideNo);
    }
}

__attribute__((constructor))
static void iris_gate_ctor(void) {
    install_menu_hook();
    iris_standalone_start(NO, flu_is_loaded());
    NSNumber *langNum = [[NSUserDefaults standardUserDefaults] objectForKey:kSavedLangPref];
    if (langNum) g_uiLang = [langNum integerValue];

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        install_menu_hook();
        if (g_verified) {
            show_floating_ui();
            return;
        }
        if (g_gateVC) return;
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kSavedKeyPref];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            install_menu_hook();
            ensure_gate(saved ?: @"");
        });
    }];
}
