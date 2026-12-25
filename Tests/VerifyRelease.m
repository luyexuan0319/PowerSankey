// Run against the final notarized ZIP before publishing a release.
#import "../Sources/UpdateChecker.m"
#include <assert.h>

int main(int argc,const char *argv[]){
 @autoreleasepool {
    if(argc!=4){
        fputs("Usage: verify-release <zip> <public-version> <sha256>\n",stderr);
        return 1;
    }
    NSURL *zip=[NSURL fileURLWithPath:@(argv[1])];
    NSString *version=@(argv[2]);
    NSDictionary *release=@{@"version":version,@"digest":[@"sha256:" stringByAppendingString:@(argv[3])]};
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *temp=[fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    assert([fm createDirectoryAtURL:temp withIntermediateDirectories:NO attributes:nil error:nil]);
    NSURL *cached=[temp URLByAppendingPathComponent:@"update.zip"];
    assert(cacheDownload(zip,release,cached));
    NSURL *stage=[temp URLByAppendingPathComponent:@"stage"];
    assert([fm createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:nil error:nil]);
    NSURL *app=PFExtractUpdate(cached,release,stage);
    assert(app && verifiedApp(app,version) && !verifiedApp(app,@"invalid"));
    assert([fm removeItemAtURL:stage error:nil]);
    assert([fm createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:nil error:nil]);
    assert([@"damaged" writeToURL:cached atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(!PFExtractUpdate(cached,release,stage));
    assert([fm removeItemAtURL:temp error:nil]);
    puts("Notarized ZIP passed in-app verification, wrong-version rejection and tampered cache rejection");
 }
}
