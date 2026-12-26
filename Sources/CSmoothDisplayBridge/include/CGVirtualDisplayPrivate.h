#ifndef CGVirtualDisplayPrivate_h
#define CGVirtualDisplayPrivate_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface CGVirtualDisplayMode : NSObject

@property (readonly, nonatomic) unsigned int width;
@property (readonly, nonatomic) unsigned int height;
@property (readonly, nonatomic) double refreshRate;

- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;

@end

@interface CGVirtualDisplaySettings : NSObject

@property (nonatomic) unsigned int hiDPI;
@property (nonatomic) unsigned int rotation;
@property (retain, nonatomic, nullable) NSArray<CGVirtualDisplayMode *> *modes;

@end

@interface CGVirtualDisplayDescriptor : NSObject

@property (retain, nonatomic, nullable) dispatch_queue_t queue;
@property (retain, nonatomic, nullable) NSString *name;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) unsigned int serialNum;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int vendorID;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@property (copy, nonatomic, nullable) void (^terminationHandler)(id, id);

@end

@interface CGVirtualDisplay : NSObject

@property (readonly, nonatomic) CGDirectDisplayID displayID;
@property (readonly, nonatomic, nullable) NSString *name;
@property (readonly, nonatomic) unsigned int hiDPI;
@property (readonly, nonatomic) unsigned int maxPixelsWide;
@property (readonly, nonatomic) unsigned int maxPixelsHigh;

- (nullable instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;

@end

/// Runtime helper that safely checks availability before instantiating private CoreGraphics classes.
BOOL SDVirtualDisplayIsSupported(void);
CGVirtualDisplay * _Nullable SDCreateVirtualDisplay(
    NSString *name,
    unsigned int maxPixelsWide,
    unsigned int maxPixelsHigh,
    CGSize sizeInMillimeters,
    unsigned int serialNum,
    NSArray<NSArray<NSNumber *> *> *modeSpecs,
    BOOL enableHiDPI,
    dispatch_queue_t queue
);

NS_ASSUME_NONNULL_END

#endif /* CGVirtualDisplayPrivate_h */
