// Include the implementation so the private parser and digest can be tested offline.
#import "../Sources/UpdateChecker.m"
#include <assert.h>

static NSString *const digest = @"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
static NSData *reply;
static NSInteger httpCode, hits;

@interface TestProtocol : NSURLProtocol
@end
@implementation TestProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return request.URL != nil; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    hits++;
    if (!httpCode) {
        [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
        return;
    }
    NSHTTPURLResponse *response=[[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:httpCode HTTPVersion:nil headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:reply];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

@interface TestChecker : PFUpdateChecker
@property(nonatomic,strong) NSURLSession *fake;
@property(nonatomic,strong) NSURL *temp;
@end
@implementation TestChecker
- (NSURLSession *)session {return _fake;}
- (NSURL *)downloadsDirectory {return _temp;}
@end

static NSData *json(id object){
    return [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
}
static void waitUntil(BOOL (^ready)(void)){
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:5];
    while(!ready() && limit.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(ready());
}

int main(int argc,const char *argv[]){
 @autoreleasepool {
    assert(argc==2);
    NSURL *file=[NSURL fileURLWithPath:@(argv[1])];
    NSData *abc=[@"abc" dataUsingEncoding:NSUTF8StringEncoding];
    assert([abc writeToURL:file atomically:YES]);
    assert(matchesDigest(file,digest)&&!matchesDigest(file,@"sha256:wrong"));
    for(NSString *bad in @[@"1",@"1.1",@"1.02.3",@"1.1.0-rc1",@"1.2.3/other",@"-1.2.3",@"1.2.3.4",@"1..3"])
        assert(!validVersion(bad));
    NSMutableDictionary *release=[@{@"draft":@NO,@"prerelease":@NO,@"tag_name":@"v1.10.0",
        @"assets":@[@{@"name":@"PowerSankey-1.10.0-Source.zip",@"digest":digest},
                    @{@"name":@"PowerSankey-1.10.0-macOS-Notarized.zip",@"digest":digest,
                      @"browser_download_url":@"https://example.invalid/other"}]} mutableCopy];
    reply=json(release);
    NSDictionary *info=releaseInfo(reply,200);
    assert([info[@"version"] isEqual:@"1.10.0"]);
    assert([assetURL(info[@"version"]).absoluteString isEqual:@"https://github.com/luyexuan0319/PowerSankey/releases/download/v1.10.0/PowerSankey-1.10.0-macOS-Notarized.zip"]);
    assert(!releaseInfo(reply,403)&&!releaseInfo(abc,200)&&!releaseInfo(json(@[]),200));
    for(NSString *key in @[@"draft",@"prerelease",@"assets",@"tag_name"]){
        NSMutableDictionary *bad=[release mutableCopy];
        bad[key]=@YES;
        assert(!releaseInfo(json(bad),200));
    }
    release[@"assets"]=@[release[@"assets"][0]];
    assert(!releaseInfo(json(release),200));

    NSString *suite=NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults=[[NSUserDefaults alloc] initWithSuiteName:suite];
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.protocolClasses=@[TestProtocol.class];
    TestChecker *checker=[[TestChecker alloc] initWithVersion:@"1.9.9" defaults:defaults];
    checker.fake=[NSURLSession sessionWithConfiguration:config];
    checker.temp=file.URLByDeletingLastPathComponent;
    __block PFUpdateStatus state=PFUpdateIdle;
    checker.changed=^(PFUpdateStatus status, NSString *number){state=status;assert(number.length);};
    checker.reveal=^(NSURL *url){(void)url;assert(0);};
    httpCode=0;
    [checker checkIfNeeded];[checker performAction];
    waitUntil(^BOOL{return state==PFUpdateFailed;});
    assert(hits==1);
    [checker checkIfNeeded];assert(hits==1);
    httpCode=200;
    [checker performAction];[checker performAction];
    waitUntil(^BOOL{return state==PFUpdateAvailable;});
    assert(hits==2);
    [checker checkIfNeeded];assert(hits==2 && state==PFUpdateAvailable);
    for(NSString *current in @[@"1.10.0",@"2.0.0"]){
        TestChecker *other=[[TestChecker alloc] initWithVersion:current defaults:defaults];
        other.fake=checker.fake;
        other.changed=checker.changed;
        [other checkIfNeeded];assert(state==PFUpdateIdle);
        [other performAction];
        waitUntil(^BOOL{return state==PFUpdateCurrent;});
    }
    reply=[@"corrupt" dataUsingEncoding:NSUTF8StringEncoding];
    [checker performAction];[checker performAction];
    waitUntil(^BOOL{return state==PFUpdateDownloadFailed;});
    assert(hits==5);
    [checker.fake finishTasksAndInvalidate];
    [defaults removePersistentDomainForName:suite];
    puts("Updates: stable tags, numeric versions, asset selection, offline retry, cache, duplicate clicks and corrupt downloads OK");
 }
}
