#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kRedirectBase = @"https://iris-key.huynhphutoan1982.workers.dev";

static void h_log(NSString *msg) {
    @autoreleasepool {
        const char *home = getenv("HOME");
        if (!home) return;
        NSString *path = [NSString stringWithFormat:@"%s/Documents/hunter_redirect.log", home];
        NSString *line = [msg stringByAppendingString:@"\n"];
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

static NSURL *rewrite_url(NSURL *url) {
    if (!url) return url;
    NSString *abs = url.absoluteString;
    if (!abs) return url;
    NSArray<NSString *> *targets = @[@"cdat.fun:8444", @"cdat.fun"];
    NSRange r = NSMakeRange(NSNotFound, 0);
    for (NSString *t in targets) {
        r = [abs rangeOfString:t options:NSCaseInsensitiveSearch];
        if (r.location != NSNotFound) break;
    }
    if (r.location == NSNotFound) return url;

    NSString *tail = [abs substringFromIndex:r.location + r.length];
    NSString *newStr = [kRedirectBase stringByAppendingString:tail];
    NSURL *newUrl = [NSURL URLWithString:newStr];
    if (newUrl) {
        h_log([NSString stringWithFormat:@"redirect: %@ -> %@", abs, newStr]);
        return newUrl;
    }
    return url;
}

static NSURLRequest *rewrite_request(NSURLRequest *req) {
    if (!req || !req.URL) return req;
    NSURL *newUrl = rewrite_url(req.URL);
    if (!newUrl || [newUrl isEqual:req.URL]) return req;
    NSMutableURLRequest *m = [req mutableCopy];
    m.URL = newUrl;
    return m;
}

static IMP orig_dataTaskReqComp = NULL;
static IMP orig_dataTaskReq = NULL;
static IMP orig_dataTaskUrlComp = NULL;
static IMP orig_dataTaskUrl = NULL;
static IMP orig_openUrlOpts = NULL;
static IMP orig_openUrl = NULL;

static id hook_dataTaskReqComp(id self, SEL _cmd, NSURLRequest *req, id comp) {
    h_log([NSString stringWithFormat:@"dataTaskReqComp: %@", req.URL.absoluteString]);
    return ((id (*)(id, SEL, NSURLRequest *, id))orig_dataTaskReqComp)(self, _cmd, rewrite_request(req), comp);
}

static id hook_dataTaskReq(id self, SEL _cmd, NSURLRequest *req) {
    h_log([NSString stringWithFormat:@"dataTaskReq: %@", req.URL.absoluteString]);
    return ((id (*)(id, SEL, NSURLRequest *))orig_dataTaskReq)(self, _cmd, rewrite_request(req));
}

static id hook_dataTaskUrlComp(id self, SEL _cmd, NSURL *url, id comp) {
    h_log([NSString stringWithFormat:@"dataTaskUrlComp: %@", url.absoluteString]);
    return ((id (*)(id, SEL, NSURL *, id))orig_dataTaskUrlComp)(self, _cmd, rewrite_url(url), comp);
}

static id hook_dataTaskUrl(id self, SEL _cmd, NSURL *url) {
    h_log([NSString stringWithFormat:@"dataTaskUrl: %@", url.absoluteString]);
    return ((id (*)(id, SEL, NSURL *))orig_dataTaskUrl)(self, _cmd, rewrite_url(url));
}

static void hook_openUrlOpts(id self, SEL _cmd, NSURL *url, NSDictionary *opts, id comp) {
    h_log([NSString stringWithFormat:@"openURL:opts: %@", url.absoluteString]);
    ((void (*)(id, SEL, NSURL *, NSDictionary *, id))orig_openUrlOpts)(self, _cmd, rewrite_url(url), opts, comp);
}

static BOOL hook_openUrl(id self, SEL _cmd, NSURL *url) {
    h_log([NSString stringWithFormat:@"openURL: %@", url.absoluteString]);
    return ((BOOL (*)(id, SEL, NSURL *))orig_openUrl)(self, _cmd, rewrite_url(url));
}

static void swizzle(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *outOrig = method_getImplementation(m);
    class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
}

__attribute__((constructor))
static void ctor(void) {
    h_log(@"hunterredirect ctor");
    Class sess = objc_getClass("NSURLSession");
    swizzle(sess, @selector(dataTaskWithRequest:completionHandler:), (IMP)hook_dataTaskReqComp, &orig_dataTaskReqComp);
    swizzle(sess, @selector(dataTaskWithRequest:), (IMP)hook_dataTaskReq, &orig_dataTaskReq);
    swizzle(sess, @selector(dataTaskWithURL:completionHandler:), (IMP)hook_dataTaskUrlComp, &orig_dataTaskUrlComp);
    swizzle(sess, @selector(dataTaskWithURL:), (IMP)hook_dataTaskUrl, &orig_dataTaskUrl);

    Class app = objc_getClass("UIApplication");
    swizzle(app, @selector(openURL:options:completionHandler:), (IMP)hook_openUrlOpts, &orig_openUrlOpts);
    swizzle(app, @selector(openURL:), (IMP)hook_openUrl, &orig_openUrl);
}
