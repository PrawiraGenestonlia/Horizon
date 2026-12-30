#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
NS_ASSUME_NONNULL_BEGIN
/// Retain for the duration of the sharing session. Releasing disconnects the display.
@interface HZPhoneDisplay : NSObject
@property (nonatomic, readonly) CGDirectDisplayID displayID;
- (nullable instancetype)initWithPixelWidth:(uint32_t)width pixelHeight:(uint32_t)height;
@end
NS_ASSUME_NONNULL_END
