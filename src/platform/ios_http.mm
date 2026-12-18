#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#include "ios_http.h"

#include <algorithm>
#include <cstring>

// ============================================================================
// UIScene lifecycle support for iOS 27+ (prevents SIGTRAP when SDL2 uses
// legacy UIWindow creation without a UIWindowSceneDelegate).
// Compiled without ARC (-fobjc-arc is not enabled by CMake).
// ============================================================================
static UIWindowScene* g_hl3ActiveScene = nil;
static IMP g_hl3OrigMakeKeyAndVisible = NULL;

static void hl3_swizzled_makeKeyAndVisible(id self, SEL _cmd) {
    UIWindow* win = (UIWindow*)self;
    if (win.windowScene == nil && g_hl3ActiveScene != nil) {
        win.windowScene = g_hl3ActiveScene;
        win.frame = g_hl3ActiveScene.coordinateSpace.bounds;
    }
    if (g_hl3OrigMakeKeyAndVisible) {
        ((void (*)(id, SEL))g_hl3OrigMakeKeyAndVisible)(self, _cmd);
    }
}

__attribute__((constructor))
static void hl3_install_window_swizzle(void) {
    Method m = class_getInstanceMethod([UIWindow class], @selector(makeKeyAndVisible));
    if (m) {
        g_hl3OrigMakeKeyAndVisible = method_setImplementation(m, (IMP)hl3_swizzled_makeKeyAndVisible);
    }
}

@interface HLSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, retain) UIWindow* window;
@end

@implementation HLSceneDelegate
@synthesize window = _window;

- (void)scene:(UIScene*)scene
willConnectToSession:(UISceneSession*)session
             options:(UISceneConnectionOptions*)connectionOptions {
    (void)session;
    (void)connectionOptions;
    if ([scene isKindOfClass:[UIWindowScene class]]) {
        UIWindowScene* ws = (UIWindowScene*)scene;
        g_hl3ActiveScene = ws;
        for (UIWindow* w in [UIApplication sharedApplication].windows) {
            if (w.windowScene == nil) {
                w.windowScene = ws;
                w.frame = ws.coordinateSpace.bounds;
            }
        }
    }
}

- (void)sceneDidDisconnect:(UIScene*)scene {
    if (g_hl3ActiveScene == scene) {
        g_hl3ActiveScene = nil;
    }
}

- (void)dealloc {
    [_window release];
    [super dealloc];
}
@end

namespace hl3 {

HttpResponse ios_http_execute(
    const std::string& method,
    const std::string& url,
    const HttpHeaders& headers,
    const std::string& body,
    double timeout_sec) {
    HttpResponse resp;
    @autoreleasepool {
        NSString* nsUrlStr = [NSString stringWithUTF8String:url.c_str()];
        NSURL* nsUrl = nsUrlStr ? [NSURL URLWithString:nsUrlStr] : nil;
        if (!nsUrl) {
            resp.error = "Invalid URL";
            return resp;
        }

        double eff_timeout = std::max(1.0, timeout_sec);
        NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:nsUrl
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:eff_timeout];
        std::string m_str = method.empty() ? "GET" : method;
        [req setHTTPMethod:[NSString stringWithUTF8String:m_str.c_str()]];

        for (const auto& kv : headers) {
            NSString* k = [NSString stringWithUTF8String:kv.first.c_str()];
            NSString* v = [NSString stringWithUTF8String:kv.second.c_str()];
            if (k && v) {
                [req setValue:v forHTTPHeaderField:k];
            }
        }

        if (!body.empty()) {
            NSData* bodyData = [NSData dataWithBytes:body.data() length:body.size()];
            [req setHTTPBody:bodyData];
        }

        __block int outStatus = 0;
        __block NSData* outData = nil;
        __block NSString* outFinalUrl = nil;
        __block NSString* outErr = nil;

        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        NSURLSessionDataTask* task = [[NSURLSession sharedSession]
            dataTaskWithRequest:req
              completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
                  if (error) {
                      outErr = [[error localizedDescription] copy];
                  } else {
                      if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                          NSHTTPURLResponse* httpResp = (NSHTTPURLResponse*)response;
                          outStatus = (int)httpResp.statusCode;
                      }
                      if (response && response.URL && response.URL.absoluteString) {
                          outFinalUrl = [response.URL.absoluteString copy];
                      }
                      if (data) {
                          outData = [data copy];
                      }
                  }
                  dispatch_semaphore_signal(sem);
              }];
        [task resume];

        int64_t wait_ns = (int64_t)((eff_timeout + 5.0) * (double)NSEC_PER_SEC);
        long timedOut = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, wait_ns));
        if (timedOut != 0) {
            [task cancel];
            resp.error = "HTTP request timed out";
            dispatch_release(sem);
            return resp;
        }
        dispatch_release(sem);

        if (outErr) {
            resp.error = [outErr UTF8String];
            [outErr release];
            if (outData) [outData release];
            if (outFinalUrl) [outFinalUrl release];
            return resp;
        }

        resp.status_code = outStatus;
        if (outFinalUrl) {
            resp.final_url = [outFinalUrl UTF8String];
            [outFinalUrl release];
        } else {
            resp.final_url = url;
        }
        if (outData) {
            resp.content_length = (size_t)[outData length];
            if ([outData length] > 0) {
                resp.body.assign((const char*)[outData bytes], (size_t)[outData length]);
            }
            [outData release];
        }
    }
    return resp;
}

void ios_open_url(const std::string& url) {
    if (url.empty()) return;
    @autoreleasepool {
        NSString* copyStr = [[NSString alloc] initWithUTF8String:url.c_str()];
        if (!copyStr) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSURL* nsUrl = [NSURL URLWithString:copyStr];
            [copyStr release];
            if (nsUrl) {
                [[UIApplication sharedApplication] openURL:nsUrl
                                                   options:@{}
                                         completionHandler:nil];
            }
        });
    }
}

}  // namespace hl3
