#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

static NSString *const kVerifyBase = @"https://iris-key.huynhphutoan1982.workers.dev/verify";
static NSString *const kGetKeyUrl  = @"https://iris-key.huynhphutoan1982.workers.dev/get";
static NSString *const kSavedKeyPref = @"iris_saved_key_v1";

static BOOL g_verified = NO;
static BOOL g_prompting = NO;

static NSString *iris_hwid(void) {
    NSString *idfv = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
    if (idfv && idfv.length > 0) return idfv;
    return @"IOS-UNKNOWN-HWID";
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

static UIViewController *top_vc(void) {
    UIWindow *win = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (!win && ((UIWindowScene *)scene).windows.count > 0) {
                win = ((UIWindowScene *)scene).windows.firstObject;
            }
            if (win) break;
        }
    }
    if (!win) win = [UIApplication sharedApplication].keyWindow;
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static void show_key_prompt(NSString *errMsg);

static void verify_key(NSString *rawKey, BOOL fromSaved) {
    NSString *key = normalize_key(rawKey);
    if (key.length == 0) {
        show_key_prompt(nil);
        return;
    }
    NSString *hwid = iris_hwid();
    NSString *ek = [key stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *eh = [hwid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@?key=%@&hwid=%@", kVerifyBase, ek, eh]];

    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            g_prompting = NO;
            if (err || !data) {
                show_key_prompt(@"Lỗi kết nối server key. Thử lại.");
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:[NSDictionary class]] && [json[@"ok"] boolValue]) {
                g_verified = YES;
                [[NSUserDefaults standardUserDefaults] setObject:key forKey:kSavedKeyPref];
                [[NSUserDefaults standardUserDefaults] synchronize];
                return;
            }
            if (fromSaved) {
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:kSavedKeyPref];
            }
            NSString *st = [json isKindOfClass:[NSDictionary class]] ? (json[@"status"] ?: @"invalid") : @"invalid";
            show_key_prompt([NSString stringWithFormat:@"Key không hợp lệ (%@)", st]);
        });
    }] resume];
}

static void show_key_prompt(NSString *errMsg) {
    if (g_verified || g_prompting) return;
    UIViewController *vc = top_vc();
    if (!vc) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            show_key_prompt(errMsg);
        });
        return;
    }
    g_prompting = YES;

    NSString *msg = errMsg ? [NSString stringWithFormat:@"%@\nNhập key IRIS để tiếp tục.", errMsg]
                           : @"Nhập key IRIS để kích hoạt menu.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"IRIS Key System"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"IRIS-XXXX-XXXX-XXXX";
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        NSString *clip = [UIPasteboard generalPasteboard].string;
        if (clip && [[clip uppercaseString] hasPrefix:@"IRIS"]) {
            tf.text = normalize_key(clip);
        }
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"Kích hoạt" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *val = alert.textFields.firstObject.text ?: @"";
        g_prompting = NO;
        verify_key(val, NO);
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Lấy Key" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        g_prompting = NO;
        NSURL *u = [NSURL URLWithString:kGetKeyUrl];
        [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            show_key_prompt(nil);
        });
    }]];

    [vc presentViewController:alert animated:YES completion:nil];
}

__attribute__((constructor))
static void iris_gate_ctor(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (g_verified || g_prompting) return;
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kSavedKeyPref];
        if (saved && saved.length > 0) {
            verify_key(saved, YES);
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                show_key_prompt(nil);
            });
        }
    }];
}
