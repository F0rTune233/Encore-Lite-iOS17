// Rewritten apps that require a newer iOS often gate their UI on the OS
// version they read at runtime ("Update iOS to use ..."), sometimes requiring
// the latest point release of their minimum major version. When the app's
// MinimumOSVersion is above this device's version, answer the version queries
// made from the app's own code with the newest release of that major line,
// <major>.9.9. Runtime checks for features of later majors (e.g. iOS 26 APIs)
// still fail, as they would on a real device at that major. Calls from system
// frameworks still see the real version. Compiler availability checks
// (#available) must stay truthful: some apps' statically linked checks read
// sysctl kern.osproductversion, so that and uname() are deliberately left alone.
//
// Troubleshooting override: /private/var/tmp/encore-osversion-<bundle id>
// containing a version such as 18.0.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>
#include "CompatLibrary.h"
#include "../common/RequiredVersion.h"

static NSOperatingSystemVersion reported;
static NSString *reportedString;

static BOOL calledFromApp(const void *address) {
    Dl_info info;
    if (!dladdr(address, &info) || !info.dli_fname) return NO;
    return strstr(info.dli_fname, "/containers/Bundle/Application/") != NULL && !encoreIsEmbedded(info.dli_fname);
}

static IMP originalVersion, originalVersionString, originalAtLeast, originalSystemVersion;

static NSOperatingSystemVersion appVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reported;
    return ((NSOperatingSystemVersion (*)(id, SEL))originalVersion)(self, _cmd);
}

static NSString *appVersionString(id self, SEL _cmd) {
    NSString *real = ((NSString * (*)(id, SEL))originalVersionString)(self, _cmd);
    if (!calledFromApp(__builtin_return_address(0))) return real;
    NSRange build = [real rangeOfString:@" (Build"];
    NSString *suffix = build.location == NSNotFound ? @"" : [real substringFromIndex:build.location];
    return [NSString stringWithFormat:@"Version %@%@", reportedString, suffix];
}

static BOOL appAtLeast(id self, SEL _cmd, NSOperatingSystemVersion v) {
    if (!calledFromApp(__builtin_return_address(0)))
        return ((BOOL (*)(id, SEL, NSOperatingSystemVersion))originalAtLeast)(self, _cmd, v);
    if (reported.majorVersion != v.majorVersion) return reported.majorVersion > v.majorVersion;
    if (reported.minorVersion != v.minorVersion) return reported.minorVersion > v.minorVersion;
    return reported.patchVersion >= v.patchVersion;
}

static NSString *appSystemVersion(id self, SEL _cmd) {
    if (calledFromApp(__builtin_return_address(0))) return reportedString;
    return ((NSString * (*)(id, SEL))originalSystemVersion)(self, _cmd);
}

static IMP replace(Class cls, SEL sel, IMP imp) {
    Method m = class_getInstanceMethod(cls, sel);
    return m ? method_setImplementation(m, imp) : NULL;
}

static NSString *webUAUnderscore, *webUADot, *webUADefault;
static BOOL webClaudeHelpers;
static IMP origWebInit, origWebInitCoder, origWebSetUA, origWebLoadRequest, origWebLoadHTML;
static char kEncoreUCCKey;

@protocol EncoreWKCompat <NSObject>
- (NSString *)applicationNameForUserAgent;
- (id)userContentController;
- (id)websiteDataStore;
- (id)httpCookieStore;
- (id)configuration;
- (NSString *)customUserAgent;
- (BOOL)isPersistent;
- (BOOL)_resourceLoadStatisticsEnabled;
- (void)addUserScript:(id)userScript;
- (void)addScriptMessageHandler:(id)handler name:(NSString *)name;
- (instancetype)initWithSource:(NSString *)source injectionTime:(NSInteger)time forMainFrameOnly:(BOOL)mainOnly;
- (id)body;
- (void)_setResourceLoadStatisticsEnabled:(BOOL)enabled;
- (void)_setTrackingPreventionEnabled:(BOOL)enabled;
- (void)_setThirdPartyCookieBlockingMode:(BOOL)enabled onlyOnSitesWithoutUserInteraction:(BOOL)only completionHandler:(void (^)(void))handler;
- (void)setCookiePolicy:(NSInteger)policy completionHandler:(void (^)(void))handler;
- (void)getAllCookies:(void (^)(NSArray<NSHTTPCookie *> *cookies))handler;
@end

static char kEncoreStoreKey;
static id lastClaudeCookieStore;
static void claudeWebLog(NSString *line);

static void relaxClaudeCookiePolicy(id store) {
    if (!webClaudeHelpers || !store) return;
    if ([store respondsToSelector:@selector(httpCookieStore)]) {
        id cs = [store httpCookieStore];
        if (cs) lastClaudeCookieStore = cs;
    }
    if (objc_getAssociatedObject(store, &kEncoreStoreKey)) return;
    objc_setAssociatedObject(store, &kEncoreStoreKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL rls = NO, tp = NO, tpc = NO, pers = NO, rlsAfter = NO, cpol = NO;
    @try {
        if ([store respondsToSelector:@selector(isPersistent)]) pers = [store isPersistent];
        if ([store respondsToSelector:@selector(httpCookieStore)]) {
            id cs = [store httpCookieStore];
            if (cs && [cs respondsToSelector:@selector(setCookiePolicy:completionHandler:)]) {
                [cs setCookiePolicy:0 completionHandler:^{}]; // WKCookiePolicyAllow = 0
                cpol = YES;
            }
        }
        if ([store respondsToSelector:@selector(_setThirdPartyCookieBlockingMode:onlyOnSitesWithoutUserInteraction:completionHandler:)]) {
            [store _setThirdPartyCookieBlockingMode:NO onlyOnSitesWithoutUserInteraction:NO completionHandler:^{}];
            tpc = YES;
        }
        if ([store respondsToSelector:@selector(_setTrackingPreventionEnabled:)]) {
            [store _setTrackingPreventionEnabled:NO];
            tp = YES;
        }
        if ([store respondsToSelector:@selector(_setResourceLoadStatisticsEnabled:)]) {
            [store _setResourceLoadStatisticsEnabled:NO];
            rls = YES;
        }
        if ([store respondsToSelector:@selector(_resourceLoadStatisticsEnabled)]) {
            rlsAfter = [store _resourceLoadStatisticsEnabled];
        }
    } @catch (id e) {
        claudeWebLog([NSString stringWithFormat:@"relaxStore err=%@", e]);
    }
    claudeWebLog([NSString stringWithFormat:@"relaxStore(%@) pers=%d cpol=%d rls=%d tp=%d 3pc=%d rlsAfter=%d", store, pers, cpol, rls, tp, tpc, rlsAfter]);
}

static void claudeWebLog(NSString *line) {
    if (!webClaudeHelpers || !line.length) return;
    static NSObject *lock;
    static NSString *logPath;
    static BOOL debugEnabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lock = [NSObject new];
        NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        debugEnabled = [NSFileManager.defaultManager fileExistsAtPath:[docs stringByAppendingPathComponent:@"encore-web-debug.on"]];
        logPath = [docs stringByAppendingPathComponent:@"encore-claude-web.log"];
    });
    if (!debugEnabled) return;
    @synchronized (lock) {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *attrs = [fm attributesOfItemAtPath:logPath error:nil];
        if (attrs && [attrs fileSize] > 65536) {
            [fm removeItemAtPath:logPath error:nil];
        }
        if (![fm fileExistsAtPath:logPath]) {
            [fm createFileAtPath:logPath contents:[NSData data] attributes:nil];
        }
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:logPath];
        if (!fh) return;
        [fh seekToEndOfFile];
        NSString *entry = [NSString stringWithFormat:@"[%.3f] %@\n", NSDate.date.timeIntervalSince1970, line];
        [fh writeData:[entry dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    }
}

@interface EncoreWebLogHandler : NSObject
@end
@implementation EncoreWebLogHandler
- (void)userContentController:(id)ucc didReceiveScriptMessage:(id)message {
    id body = [message respondsToSelector:@selector(body)] ? [message body] : nil;
    if (!body) return;
    NSString *s = [NSString stringWithFormat:@"%@", body];
    claudeWebLog([@"JS: " stringByAppendingString:s]);
    if ([s containsString:@"__frame_denied"] && lastClaudeCookieStore && [lastClaudeCookieStore respondsToSelector:@selector(getAllCookies:)]) {
        static BOOL dumpedOnce = NO;
        if (!dumpedOnce) {
            dumpedOnce = YES;
            [lastClaudeCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
                NSMutableArray *hits = [NSMutableArray array];
                for (NSHTTPCookie *c in cookies) {
                    if ([c.domain containsString:@"claudeusercontent"]) {
                        [hits addObject:[NSString stringWithFormat:@"%@(%@)", c.domain, c.name]];
                    }
                }
                claudeWebLog([NSString stringWithFormat:@"httpCookieStore total=%lu claudeusercontent=%@", (unsigned long)cookies.count, hits.count ? [hits componentsJoinedByString:@","] : @"(none)"]);
            }];
        }
    }
}
@end

static NSString *claudePolyfillScript(void) {
    NSString *uaEscaped = [webUADefault stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
    uaEscaped = [uaEscaped stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    return [NSString stringWithFormat:
        @"(function(){"
        @"var L=function(m){try{window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.__encoreLog&&window.webkit.messageHandlers.__encoreLog.postMessage(String(m));}catch(e){}};"
        @"try{"
        @"var targetUA=\"%@\";"
        @"var curUA=navigator.userAgent||'';"
        @"if(curUA.indexOf('26.2')===-1&&curUA.indexOf('26_2')===-1){"
        @"  var fakeUA=targetUA;"
        @"  try{Object.defineProperty(Navigator.prototype,'userAgent',{get:function(){return fakeUA;},configurable:true});}catch(e){}"
        @"  try{Object.defineProperty(Navigator.prototype,'appVersion',{get:function(){return fakeUA.replace(/^Mozilla\\//,'');},configurable:true});}catch(e){}"
        @"}"
        @"if(typeof Promise!=='undefined'&&!Promise.withResolvers){"
        @"  Promise.withResolvers=function(){var resolve,reject;var promise=new this(function(res,rej){resolve=res;reject=rej;});return{promise:promise,resolve:resolve,reject:reject};};"
        @"}"
        @"if(typeof Promise!=='undefined'&&!Promise.try){"
        @"  Promise.try=function(fn){var args=Array.prototype.slice.call(arguments,1);return new this(function(res){res(fn.apply(undefined,args));});};"
        @"}"
        @"if(typeof URL!=='undefined'&&!URL.parse){"
        @"  URL.parse=function(u,b){try{return b!==undefined?new URL(u,b):new URL(u);}catch(e){return null;}};"
        @"}"
        @"if(typeof URL!=='undefined'&&!URL.canParse){"
        @"  URL.canParse=function(u,b){try{if(b!==undefined)new URL(u,b);else new URL(u);return true;}catch(e){return false;}};"
        @"}"
        @"if(!Object.groupBy){"
        @"  Object.groupBy=function(items,cb){var o=Object.create(null),i=0;for(var item of items){var k=cb(item,i++);(o[k]||(o[k]=[])).push(item);}return o;};"
        @"}"
        @"if(typeof Map!=='undefined'&&!Map.groupBy){"
        @"  Map.groupBy=function(items,cb){var m=new Map(),i=0;for(var item of items){var k=cb(item,i++);var a=m.get(k);if(!a){a=[];m.set(k,a);}a.push(item);}return m;};"
        @"}"
        @"if(typeof AbortSignal!=='undefined'&&!AbortSignal.any){"
        @"  AbortSignal.any=function(signals){var ac=new AbortController();for(var s of signals){if(s&&s.aborted){ac.abort(s.reason);return ac.signal;}}for(var s of signals){if(s)s.addEventListener('abort',function(){ac.abort(s.reason);},{once:true});}return ac.signal;};"
        @"}"
        @"if(typeof RegExp!=='undefined'&&!RegExp.escape){"
        @"  RegExp.escape=function(s){return String(s).replace(/[.*+?^${}()|[\\]\\\\]/g,'\\\\$&');};"
        @"}"
        @"if(typeof Error!=='undefined'&&!Error.isError){"
        @"  Error.isError=function(e){return e instanceof Error||Object.prototype.toString.call(e)==='[object Error]';};"
        @"}"
        @"if(typeof Math!=='undefined'&&!Math.sumPrecise){"
        @"  Math.sumPrecise=function(iter){var s=0;for(var x of iter)s+=x;return s;};"
        @"}"
        @"if(typeof Uint8Array!=='undefined'&&!Uint8Array.fromBase64){"
        @"  Uint8Array.fromBase64=function(s){var b=atob(String(s).replace(/\\s+/g,''));var u=new Uint8Array(b.length);for(var i=0;i<b.length;i++)u[i]=b.charCodeAt(i);return u;};"
        @"}"
        @"if(typeof Uint8Array!=='undefined'&&!Uint8Array.prototype.toBase64){"
        @"  Uint8Array.prototype.toBase64=function(){var s='';for(var i=0;i<this.length;i++)s+=String.fromCharCode(this[i]);return btoa(s);};"
        @"}"
        @"if(typeof Uint8Array!=='undefined'&&!Uint8Array.fromHex){"
        @"  Uint8Array.fromHex=function(s){var h=String(s);var u=new Uint8Array(h.length/2);for(var i=0;i<u.length;i++)u[i]=parseInt(h.substr(i*2,2),16);return u;};"
        @"}"
        @"if(typeof Uint8Array!=='undefined'&&!Uint8Array.prototype.toHex){"
        @"  Uint8Array.prototype.toHex=function(){var s='';for(var i=0;i<this.length;i++)s+=this[i].toString(16).padStart(2,'0');return s;};"
        @"}"
        @"if(typeof CSS!=='undefined'&&CSS.supports){"
        @"  var _sup=CSS.supports.bind(CSS);"
        @"  CSS.supports=function(){"
        @"    var a0=arguments[0]?String(arguments[0]):'';"
        @"    if(a0.indexOf('field-sizing')!==-1){L('[CSS.supports->true] '+Array.prototype.join.call(arguments,', '));return true;}"
        @"    var r=_sup.apply(CSS,arguments);"
        @"    if(!r)L('[CSS.supports=false] '+Array.prototype.join.call(arguments,', '));"
        @"    return r;"
        @"  };"
        @"}"
        @"if(typeof console!=='undefined'&&console.error){"
        @"  var _ce=console.error.bind(console);"
        @"  console.error=function(){try{L('[console.error] '+Array.prototype.map.call(arguments,function(x){try{return typeof x==='object'?JSON.stringify(x):String(x);}catch(e){return String(x);}}).join(' '));}catch(e){}return _ce.apply(console,arguments);};"
        @"}"
        @"window.addEventListener('error',function(e){L('[onerror] '+(e.message||e)+' @ '+(e.filename||'')+':'+(e.lineno||0));});"
        @"window.addEventListener('unhandledrejection',function(e){L('[unhandledrejection] '+(e.reason&&(e.reason.stack||e.reason.message)||e.reason));});"
        @"window.addEventListener('message',function(e){try{var d=typeof e.data==='string'?e.data:JSON.stringify(e.data);if(d&&d.length>260)d=d.slice(0,260)+'...';L('[msg] top='+(window===window.top)+' from='+e.origin+' data='+d);}catch(err){}});"
        @"if(typeof window.fetch==='function'){"
        @"  var _f=window.fetch.bind(window);"
        @"  window.fetch=function(u,o){var url=typeof u==='string'?u:(u&&u.url)||'';return _f(u,o).then(function(r){if(!r.ok)L('[fetch '+r.status+'] '+url);return r;},function(err){L('[fetch-err] '+url+' '+err);throw err;});};"
        @"}"
        @"if(typeof HTMLFormElement!=='undefined'&&HTMLFormElement.prototype.submit){"
        @"  var _origSub=HTMLFormElement.prototype.submit;"
        @"  HTMLFormElement.prototype.submit=function(){"
        @"    try{"
        @"      var act=this.action||'';"
        @"      if(act.indexOf('claudeusercontent')!==-1){"
        @"        var names=[];for(var i=0;i<this.elements.length;i++){var el=this.elements[i];if(el.name)names.push(el.name+':'+(el.value?el.value.length:0));}"
        @"        L('[form.submit] top='+(window===window.top)+' loc='+location.href+' method='+this.method+' target='+this.target+' act='+act+' fields='+names.join(','));"
        @"        if(location.href.indexOf('about:blank')===0&&window.top&&window.top!==window){"
        @"          try{"
        @"            var td=window.top.document;"
        @"            var tgt=this.target;"
        @"            if(!tgt||tgt==='_self'){"
        @"              var fn=window.name||(window.frameElement&&window.frameElement.name)||('__ef_'+Date.now());"
        @"              window.name=fn;if(window.frameElement)window.frameElement.name=fn;tgt=fn;"
        @"            }"
        @"            var f2=td.createElement('form');"
        @"            f2.method=this.method||'POST';f2.action=act;f2.target=tgt;f2.style.display='none';"
        @"            for(var j=0;j<this.elements.length;j++){var e1=this.elements[j];if(!e1.name)continue;var inp=td.createElement('input');inp.type='hidden';inp.name=e1.name;inp.value=e1.value;f2.appendChild(inp);}"
        @"            td.body.appendChild(f2);"
        @"            L('[form.submit->top] target='+tgt+' act='+act);"
        @"            _origSub.call(f2);"
        @"            setTimeout(function(){try{f2.remove();}catch(e){}},3000);"
        @"            return;"
        @"          }catch(re){L('[form.submit->top err] '+re);}"
        @"        }"
        @"      }"
        @"    }catch(e){}"
        @"    return _origSub.call(this);"
        @"  };"
        @"}"
        @"document.addEventListener('DOMContentLoaded',function(){"
        @"  try{"
        @"    if(location.hostname.indexOf('claudeusercontent')!==-1){"
        @"      var html=document.documentElement?document.documentElement.innerHTML:'';"
        @"      L('[frame-dom] href='+location.href+' ref='+document.referrer+' sw='+('serviceWorker' in navigator)+' cookieLen='+(document.cookie?document.cookie.length:0)+' len='+html.length+' html='+html.slice(0,500).replace(/\\s+/g,' '));"
        @"    }"
        @"  }catch(err){L('[dom-err] '+err);}"
        @"});"
        @"L('[init] top='+(window===window.top)+' href='+location.href+' sw='+('serviceWorker' in navigator)+' cookieLen='+(document.cookie?document.cookie.length:0)+' ua='+navigator.userAgent);"
        @"}catch(e){L('[polyfill-err] '+e);}"
        @"})();", uaEscaped];
}

static void attachClaudeWebHelpers(id self) {
    if (!webClaudeHelpers || !self) return;
    id config = [self respondsToSelector:@selector(configuration)] ? [self configuration] : nil;
    id ucc = [config respondsToSelector:@selector(userContentController)] ? [config userContentController] : nil;
    if (!ucc) return;
    if (objc_getAssociatedObject(ucc, &kEncoreUCCKey)) return;
    objc_setAssociatedObject(ucc, &kEncoreUCCKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    static EncoreWebLogHandler *handler;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ handler = [EncoreWebLogHandler new]; });
    @try {
        if ([ucc respondsToSelector:@selector(addScriptMessageHandler:name:)]) {
            [ucc addScriptMessageHandler:handler name:@"__encoreLog"];
        }
    } @catch (id e) {}
    Class scriptCls = objc_getClass("WKUserScript");
    if (scriptCls && [ucc respondsToSelector:@selector(addUserScript:)]) {
        id script = [(id)[scriptCls alloc] initWithSource:claudePolyfillScript() injectionTime:0 forMainFrameOnly:NO];
        if (script) [ucc addUserScript:script];
    }
}

static NSString *rewriteWebUA(NSString *ua, NSString *appName) {
    if (!ua.length) {
        NSString *cleanApp = appName;
        if ([cleanApp hasPrefix:@"Mobile/15E148 "]) cleanApp = [cleanApp substringFromIndex:14];
        return cleanApp.length ? [webUADefault stringByAppendingFormat:@" %@", cleanApp] : webUADefault;
    }
    static NSRegularExpression *osRe, *verRe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        osRe = [NSRegularExpression regularExpressionWithPattern:@"OS [0-9]+_[0-9]+(?:_[0-9]+)?" options:0 error:nil];
        verRe = [NSRegularExpression regularExpressionWithPattern:@"Version/[0-9]+(?:\\.[0-9]+)+" options:0 error:nil];
    });
    NSMutableString *out = [ua mutableCopy];
    NSUInteger osHits = osRe ? [osRe replaceMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:[@"OS " stringByAppendingString:webUAUnderscore]] : 0;
    NSUInteger verHits = verRe ? [verRe replaceMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:[@"Version/" stringByAppendingString:webUADot]] : 0;
    if (!osHits && !verHits) {
        return [NSString stringWithFormat:@"%@ %@", webUADefault, ua];
    }
    if (!verHits && [out rangeOfString:@"Mobile/"].location != NSNotFound) {
        NSRange m = [out rangeOfString:@"Mobile/"];
        [out insertString:[NSString stringWithFormat:@"Version/%@ ", webUADot] atIndex:m.location];
    }
    return out;
}

static void applyWebUA(id self, id config) {
    if (!self || !origWebSetUA) return;
    if (!config && [self respondsToSelector:@selector(configuration)]) config = [self configuration];
    NSString *appName = [config respondsToSelector:@selector(applicationNameForUserAgent)] ? [config applicationNameForUserAgent] : nil;
    NSString *existing = [self respondsToSelector:@selector(customUserAgent)] ? [self customUserAgent] : nil;
    NSString *rewritten = rewriteWebUA(existing, appName);
    ((void (*)(id, SEL, NSString *))origWebSetUA)(self, sel_registerName("setCustomUserAgent:"), rewritten);
    attachClaudeWebHelpers(self);
}

static id encoreWebInit(id self, SEL _cmd, CGRect frame, id config) {
    if (webClaudeHelpers && config && [config respondsToSelector:@selector(websiteDataStore)]) {
        relaxClaudeCookiePolicy([config websiteDataStore]);
    }
    self = ((id (*)(id, SEL, CGRect, id))origWebInit)(self, _cmd, frame, config);
    if (webClaudeHelpers && self && [self respondsToSelector:@selector(configuration)]) {
        id c = [self configuration];
        if ([c respondsToSelector:@selector(websiteDataStore)]) relaxClaudeCookiePolicy([c websiteDataStore]);
    }
    applyWebUA(self, config);
    return self;
}

static id encoreWebInitCoder(id self, SEL _cmd, NSCoder *coder) {
    self = ((id (*)(id, SEL, NSCoder *))origWebInitCoder)(self, _cmd, coder);
    applyWebUA(self, nil);
    return self;
}

static void encoreWebSetUA(id self, SEL _cmd, NSString *ua) {
    NSString *rewritten = rewriteWebUA(ua, nil);
    claudeWebLog([NSString stringWithFormat:@"setCustomUserAgent: %@ -> %@", ua, rewritten]);
    ((void (*)(id, SEL, NSString *))origWebSetUA)(self, _cmd, rewritten);
}

static id encoreWebLoadRequest(id self, SEL _cmd, NSURLRequest *req) {
    applyWebUA(self, nil);
    claudeWebLog([NSString stringWithFormat:@"loadRequest: %@ ua=%@", req.URL.absoluteString, [self respondsToSelector:@selector(customUserAgent)] ? [self customUserAgent] : @"(nil)"]);
    return ((id (*)(id, SEL, NSURLRequest *))origWebLoadRequest)(self, _cmd, req);
}

static id encoreWebLoadHTML(id self, SEL _cmd, NSString *html, NSURL *baseURL) {
    applyWebUA(self, nil);
    claudeWebLog([NSString stringWithFormat:@"loadHTML: base=%@ len=%lu ua=%@", baseURL.absoluteString, (unsigned long)html.length, [self respondsToSelector:@selector(customUserAgent)] ? [self customUserAgent] : @"(nil)"]);
    return ((id (*)(id, SEL, NSString *, NSURL *))origWebLoadHTML)(self, _cmd, html, baseURL);
}

static void installWebViewUserAgent(NSOperatingSystemVersion target, BOOL enableClaudeHelpers) {
    dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_LAZY);
    Class wk = objc_getClass("WKWebView");
    if (!wk) return;
    webClaudeHelpers = enableClaudeHelpers;
    webUAUnderscore = target.patchVersion
        ? [NSString stringWithFormat:@"%ld_%ld_%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
        : [NSString stringWithFormat:@"%ld_%ld", (long)target.majorVersion, (long)target.minorVersion];
    webUADot = target.patchVersion
        ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
        : [NSString stringWithFormat:@"%ld.%ld", (long)target.majorVersion, (long)target.minorVersion];
    BOOL isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    webUADefault = isPad
        ? [NSString stringWithFormat:@"Mozilla/5.0 (iPad; CPU OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1", webUAUnderscore, webUADot]
        : [NSString stringWithFormat:@"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1", webUAUnderscore, webUADot];
    origWebSetUA = replace(wk, sel_registerName("setCustomUserAgent:"), (IMP)encoreWebSetUA);
    origWebInit = replace(wk, sel_registerName("initWithFrame:configuration:"), (IMP)encoreWebInit);
    origWebInitCoder = replace(wk, sel_registerName("initWithCoder:"), (IMP)encoreWebInitCoder);
    origWebLoadRequest = replace(wk, sel_registerName("loadRequest:"), (IMP)encoreWebLoadRequest);
    origWebLoadHTML = replace(wk, sel_registerName("loadHTMLString:baseURL:"), (IMP)encoreWebLoadHTML);
    if (webClaudeHelpers) {
        [[NSHTTPCookieStorage sharedHTTPCookieStorage] setCookieAcceptPolicy:NSHTTPCookieAcceptPolicyAlways];
        Class dsCls = objc_getClass("WKWebsiteDataStore");
        SEL defSel = sel_registerName("defaultDataStore");
        if (dsCls && [dsCls respondsToSelector:defSel]) {
            id defStore = ((id (*)(id, SEL))objc_msgSend)(dsCls, defSel);
            relaxClaudeCookiePolicy(defStore);
        }
    }
    claudeWebLog([NSString stringWithFormat:@"installed WKWebView hooks target=%@ defaultUA=%@", webUADot, webUADefault]);
}

static NSString *readOverrideVersion(NSString *bundleID) {
    NSString *home = NSHomeDirectory();
    NSArray<NSString *> *paths = @[
        [home stringByAppendingPathComponent:@"Documents/encore-osversion.txt"],
        [@"/private/var/tmp/encore-osversion-" stringByAppendingString:bundleID ?: @""],
    ];
    for (NSString *path in paths) {
        NSString *text = [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length) return text;
    }
    return nil;
}

__attribute__((constructor))
static void installReportedVersion(void) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    NSString *minimum = encoreRequiredVersion(NSBundle.mainBundle.infoDictionary);
    NSString *override = readOverrideVersion(bundleID);
    BOOL autoClaudeWebUA = [bundleID isEqualToString:@"com.anthropic.claude"];
    if (!minimum && !override.length && !autoClaudeWebUA) return;
    NSOperatingSystemVersion target = minimum ? (NSOperatingSystemVersion){[minimum componentsSeparatedByString:@"."][0].integerValue, 9, 9}
                                              : (NSOperatingSystemVersion){0, 0, 0};
    if (override.length) {
        NSArray<NSString *> *parts = [override componentsSeparatedByString:@"."];
        target = (NSOperatingSystemVersion){parts[0].integerValue,
            parts.count > 1 ? parts[1].integerValue : 0, parts.count > 2 ? parts[2].integerValue : 0};
    }
    NSProcessInfo *process = NSProcessInfo.processInfo;
    if ((override.length || target.majorVersion > process.operatingSystemVersion.majorVersion) &&
        target.majorVersion != 0 && ![process isOperatingSystemAtLeastVersion:target]) {
        reported = target;
        reportedString = target.patchVersion
            ? [NSString stringWithFormat:@"%ld.%ld.%ld", (long)target.majorVersion, (long)target.minorVersion, (long)target.patchVersion]
            : [NSString stringWithFormat:@"%ld.%ld", (long)target.majorVersion, (long)target.minorVersion];
        Class processClass = NSProcessInfo.class;
        originalVersion = replace(processClass, @selector(operatingSystemVersion), (IMP)appVersion);
        originalVersionString = replace(processClass, @selector(operatingSystemVersionString), (IMP)appVersionString);
        originalAtLeast = replace(processClass, @selector(isOperatingSystemAtLeastVersion:), (IMP)appAtLeast);
        originalSystemVersion = replace(UIDevice.class, @selector(systemVersion), (IMP)appSystemVersion);
    }
    if (override.length) {
        installWebViewUserAgent(target, autoClaudeWebUA);
    } else if (autoClaudeWebUA) {
        // Claude Artifacts check WKWebView's Safari User-Agent for >= 26.2 while native UI stays on 18.9.9.
        installWebViewUserAgent((NSOperatingSystemVersion){26, 2, 0}, YES);
    }
}
