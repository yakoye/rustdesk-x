#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <mutex>

// CoreGraphics does not publish headers for these runtime classes.
// Resolve the classes dynamically so unsupported macOS versions fail cleanly.
@protocol RDHeadlessDescriptor
@property(nonatomic) unsigned int vendorID;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int serialNum;
@property(nonatomic) unsigned int serialNumber;
@property(nonatomic, strong) NSString *name;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) CGPoint redPrimary;
@property(nonatomic) CGPoint greenPrimary;
@property(nonatomic) CGPoint bluePrimary;
@property(nonatomic) CGPoint whitePoint;
@property(nonatomic, strong) id queue;
@end

@protocol RDHeadlessMode
- (id)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end

@protocol RDHeadlessSettings
@property(nonatomic, strong) NSArray *modes;
@property(nonatomic) unsigned int hiDPI;
@end

@protocol RDHeadlessDisplay
- (id)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property(nonatomic, readonly) unsigned int displayID;
@end

static std::mutex headlessMutex;
static id<RDHeadlessDisplay> ownedHeadlessDisplay;

extern "C" bool MacHeadlessDisplayModeUsable(CGDirectDisplayID display, CGDisplayModeRef mode) {
    if (CGDisplayVendorNumber(display) != 0x5255 || CGDisplayModelNumber(display) != 0x4844)
        return true;
    // WindowServer can append duplicate modes that cannot be used for a desktop.
    return CGDisplayModeIsUsableForDesktopGUI(mode);
}

extern "C" bool MacHeadlessDisplayAvailable() {
    return NSClassFromString(@"CGVirtualDisplayDescriptor") &&
        NSClassFromString(@"CGVirtualDisplayMode") &&
        NSClassFromString(@"CGVirtualDisplaySettings") &&
        NSClassFromString(@"CGVirtualDisplay");
}

// Returns -1 on an enumeration error, 0 with another display, 1 for the
// WindowServer fallback (virt) or no display. Never infer headless from size.
extern "C" int MacHeadlessDisplayNeeded() {
    CGDirectDisplayID displays[32];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(32, displays, &count) != kCGErrorSuccess) return -1;
    for (uint32_t i = 0; i < count; ++i) {
        if (CGDisplayModelNumber(displays[i]) != 0x76697274) return 0;
    }
    return 1;
}

extern "C" uint32_t MacHeadlessDisplayID() {
    std::lock_guard<std::mutex> lock(headlessMutex);
    return ownedHeadlessDisplay ? ownedHeadlessDisplay.displayID : 0;
}

// 0: unchanged, 1: created/removed, negative: unsupported/not headless/failure.
extern "C" int MacHeadlessDisplaySetEnabled(bool enabled) {
    std::lock_guard<std::mutex> lock(headlessMutex);
    @autoreleasepool {
        @try {
            if (!enabled) {
                if (!ownedHeadlessDisplay) return 0;
                ownedHeadlessDisplay = nil;
                return 1;
            }
            if (ownedHeadlessDisplay) return 0;
            if (!MacHeadlessDisplayAvailable()) return -1;
            const int needed = MacHeadlessDisplayNeeded();
            if (needed != 1) return needed == 0 ? -2 : -3;

            id<RDHeadlessDescriptor> descriptor =
                [[NSClassFromString(@"CGVirtualDisplayDescriptor") alloc] init];
            descriptor.vendorID = 0x5255;
            descriptor.productID = 0x4844;
            descriptor.serialNum = 0x52554844;
            if ([(id)descriptor respondsToSelector:@selector(setSerialNumber:)])
                descriptor.serialNumber = 0x52554844;
            descriptor.name = @"RustDesk Headless";
            descriptor.maxPixelsWide = 3840;
            descriptor.maxPixelsHigh = 2160;
            descriptor.sizeInMillimeters = CGSizeMake(508, 285.75);
            descriptor.redPrimary = CGPointMake(0.6797, 0.3203);
            descriptor.greenPrimary = CGPointMake(0.2559, 0.6983);
            descriptor.bluePrimary = CGPointMake(0.1494, 0.0557);
            descriptor.whitePoint = CGPointMake(0.3125, 0.3291);
            descriptor.queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

            id<RDHeadlessDisplay> display = (id<RDHeadlessDisplay>)
                [(id<RDHeadlessDisplay>)[NSClassFromString(@"CGVirtualDisplay") alloc]
                    initWithDescriptor:descriptor];
            if (!display || !display.displayID) return -4;
            NSMutableArray *modes = [NSMutableArray array];
            const unsigned int sizes[][2] = {
                {1920,1080}, {3840,2160}, {2880,1620}, {2560,1440},
                {2048,1152}, {1600,1200}, {1600,900}, {1344,1008},
                {1344,756}, {1280,960}, {1280,720}, {1024,768},
                {1024,576}, {800,600}, {640,480}
            };
            for (const auto &size : sizes) {
                id mode = [(id<RDHeadlessMode>)[NSClassFromString(@"CGVirtualDisplayMode") alloc]
                    initWithWidth:size[0] height:size[1] refreshRate:60.0];
                if (!mode) return -4;
                [modes addObject:mode];
            }
            id<RDHeadlessSettings> settings =
                [[NSClassFromString(@"CGVirtualDisplaySettings") alloc] init];
            settings.hiDPI = 0;
            settings.modes = modes;
            if (![display applySettings:settings]) return -4;
            ownedHeadlessDisplay = display;
            return 1;
        } @catch (NSException *exception) {
            NSLog(@"RustDesk headless display API failed: %@", exception.name);
            return -4;
        }
    }
}
