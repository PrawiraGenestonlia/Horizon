#import "LocalDisplay.h"

// Developer Mac builds only. These classes have no public SDK contract.
// Link no private framework. If WindowServer no longer supports them,
// return nil. The caller must never substitute a physical screen.
@protocol HZDisplayDescriptor <NSObject>
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, copy) NSString *name;
@property(nonatomic) uint32_t maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@property(nonatomic) CGSize sizeInMillimeters;
@end
@protocol HZDisplayConfig <NSObject>
@property(nonatomic) uint32_t hiDPI;
@property(nonatomic, copy) NSArray *modes;
@end
@protocol HZDisplayMode <NSObject>
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)rate;
@end
@protocol HZScreen <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
@property(nonatomic, readonly) CGDirectDisplayID displayID;
- (BOOL)applySettings:(id)settings;
@end

@implementation HZPhoneDisplay {
    id<HZScreen> _screen;
}
- (nullable instancetype)initWithPixelWidth:(uint32_t)width pixelHeight:(uint32_t)height {
    if (width < 1080 || height < 1080 || width > 2880 || height > 2880 || width % 2 || height % 2) return nil;
    self = [super init];
    if (!self) return nil;
    @try {
        id<HZDisplayDescriptor> descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        id<HZDisplayConfig> settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        if (!descriptor || !settings) return nil;
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = @"Phone Workspace";
        descriptor.vendorID = 0x485a;
        descriptor.productID = 0x5057;
        descriptor.serialNum = (width == 1280 && height == 2768) ? 1 : ((width << 16) | height);
        descriptor.maxPixelsWide = width;
        descriptor.maxPixelsHigh = height;
        descriptor.sizeInMillimeters = CGSizeMake(width * 0.114, height * 0.114);
        id<HZDisplayMode> mode = [(id<HZDisplayMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                                      initWithWidth:width / 2 height:height / 2 refreshRate:60.0];
        if (!mode) return nil;
        settings.hiDPI = 1;
        settings.modes = @[mode];
        _screen = [(id<HZScreen>)[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        if (!_screen || ![_screen applySettings:settings] || !_screen.displayID) return nil;
        _displayID = _screen.displayID;
        return self;
    } @catch (NSException *exception) {
        return nil;
    }
}
@end
