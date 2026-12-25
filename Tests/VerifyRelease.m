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
    NSURL *first=prepareDownload(zip,release,temp);
    NSURL *second=prepareDownload(zip,release,temp);
    assert(first && second && ![first isEqual:second]);
    assert(verifiedApp(first,version) && verifiedApp(second,version));
    assert(!verifiedApp(first,@"invalid"));
    NSURL *shortcut=[first.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"Applications"];
    assert([[fm destinationOfSymbolicLinkAtPath:shortcut.path error:nil] isEqual:@"/Applications"]);
    assert([fm removeItemAtURL:temp error:nil]);
    puts("Notarized ZIP passed in-app verification, wrong-version rejection and duplicate download checks");
 }
}
