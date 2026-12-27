#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSString *const kTargetHost = @"fluorite.info";
static NSString *const kRedirectBase = @"https://iris-key.huynhphutoan1982.workers.dev";

static void ff_log(NSString *msg) {
    @autoreleasepool {
        const char *home = getenv("HOME");
        if (!home) return;
        NSString *path = [NSString stringWithFormat:@"%s/Documents/ff_redirect.log", home];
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
    NSArray<NSString *> *targets = @[kTargetHost, @"cdat.fun:8444", @"cdat.fun"];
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
        ff_log([NSString stringWithFormat:@"redirect: %@ -> %@", abs, newStr]);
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

static id hook_dataTaskReqComp(id self, SEL _cmd, NSURLRequest *req, id comp) {
    ff_log([NSString stringWithFormat:@"dataTaskWithRequest:comp: %@", req.URL.absoluteString]);
    NSURLRequest *r = rewrite_request(req);
    return ((id (*)(id, SEL, NSURLRequest *, id))orig_dataTaskReqComp)(self, _cmd, r, comp);
}

static id hook_dataTaskReq(id self, SEL _cmd, NSURLRequest *req) {
    ff_log([NSString stringWithFormat:@"dataTaskWithRequest: %@", req.URL.absoluteString]);
    NSURLRequest *r = rewrite_request(req);
    return ((id (*)(id, SEL, NSURLRequest *))orig_dataTaskReq)(self, _cmd, r);
}

static id hook_dataTaskUrlComp(id self, SEL _cmd, NSURL *url, id comp) {
    ff_log([NSString stringWithFormat:@"dataTaskWithURL:comp: %@", url.absoluteString]);
    NSURL *u = rewrite_url(url);
    return ((id (*)(id, SEL, NSURL *, id))orig_dataTaskUrlComp)(self, _cmd, u, comp);
}

static id hook_dataTaskUrl(id self, SEL _cmd, NSURL *url) {
    ff_log([NSString stringWithFormat:@"dataTaskWithURL: %@", url.absoluteString]);
    NSURL *u = rewrite_url(url);
    return ((id (*)(id, SEL, NSURL *))orig_dataTaskUrl)(self, _cmd, u);
}

static void swizzle(Class cls, SEL sel, IMP newImp, IMP *outOrig) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *outOrig = method_getImplementation(m);
    class_replaceMethod(cls, sel, newImp, method_getTypeEncoding(m));
}

__attribute__((constructor))
static void ctor(void) {
    ff_log(@"ctor");
    Class cls = objc_getClass("NSURLSession");
    if (!cls) {
        ff_log(@"NSURLSession not found");
        return;
    }
    swizzle(cls, @selector(dataTaskWithRequest:completionHandler:), (IMP)hook_dataTaskReqComp, &orig_dataTaskReqComp);
    swizzle(cls, @selector(dataTaskWithRequest:), (IMP)hook_dataTaskReq, &orig_dataTaskReq);
    swizzle(cls, @selector(dataTaskWithURL:completionHandler:), (IMP)hook_dataTaskUrlComp, &orig_dataTaskUrlComp);
    swizzle(cls, @selector(dataTaskWithURL:), (IMP)hook_dataTaskUrl, &orig_dataTaskUrl);
}
