#import "CGVirtualDisplayPrivate.h"
#import <objc/runtime.h>

BOOL SDVirtualDisplayIsSupported(void) {
    return NSClassFromString(@"CGVirtualDisplay") != nil &&
           NSClassFromString(@"CGVirtualDisplayDescriptor") != nil &&
           NSClassFromString(@"CGVirtualDisplaySettings") != nil &&
           NSClassFromString(@"CGVirtualDisplayMode") != nil;
}

CGVirtualDisplay * _Nullable SDCreateVirtualDisplay(
    NSString *name,
    unsigned int maxPixelsWide,
    unsigned int maxPixelsHigh,
    CGSize sizeInMillimeters,
    unsigned int serialNum,
    NSArray<NSArray<NSNumber *> *> *modeSpecs,
    BOOL enableHiDPI,
    dispatch_queue_t queue
) {
    if (!SDVirtualDisplayIsSupported()) {
        return nil;
    }

    Class descriptorClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class displayClass = NSClassFromString(@"CGVirtualDisplay");
    Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
    Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");

    CGVirtualDisplayDescriptor *descriptor = [[descriptorClass alloc] init];
    descriptor.queue = queue;
    descriptor.name = name;
    descriptor.maxPixelsWide = maxPixelsWide;
    descriptor.maxPixelsHigh = maxPixelsHigh;
    descriptor.sizeInMillimeters = sizeInMillimeters;
    descriptor.vendorID = 0x1E6D;
    descriptor.productID = 0x5B11;
    descriptor.serialNum = serialNum;
    // Standard sRGB / Display P3 primaries
    descriptor.redPrimary = CGPointMake(0.6400, 0.3300);
    descriptor.greenPrimary = CGPointMake(0.3000, 0.6000);
    descriptor.bluePrimary = CGPointMake(0.1500, 0.0600);
    descriptor.whitePoint = CGPointMake(0.3127, 0.3290);

    CGVirtualDisplay *display = [[displayClass alloc] initWithDescriptor:descriptor];
    if (!display) {
        return nil;
    }

    NSMutableArray<CGVirtualDisplayMode *> *modes = [NSMutableArray arrayWithCapacity:modeSpecs.count];
    for (NSArray<NSNumber *> *spec in modeSpecs) {
        if (spec.count < 3) continue;
        unsigned int w = spec[0].unsignedIntValue;
        unsigned int h = spec[1].unsignedIntValue;
        double hz = spec[2].doubleValue;
        CGVirtualDisplayMode *mode = [[modeClass alloc] initWithWidth:w height:h refreshRate:hz];
        if (mode) {
            [modes addObject:mode];
        }
    }

    CGVirtualDisplaySettings *settings = [[settingsClass alloc] init];
    settings.hiDPI = enableHiDPI ? 1 : 0;
    settings.modes = modes;

    if (![display applySettings:settings]) {
        return nil;
    }

    return display;
}
