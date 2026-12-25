#import <Foundation/Foundation.h>

@interface PFSampler : NSObject
- (NSDictionary *)sample;
- (void)trace; // cheap reading between samples; same queue as sample
- (void)resetWindow;
@end
