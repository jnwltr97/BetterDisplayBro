#import "BetterDisplayBroVirtual.h"
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// Independent runtime adapter. Selector signatures were checked against the
// public engineering references below; no private class symbols are linked.
// https://github.com/Stengo/DeskPad/blob/main/DeskPad/CGVirtualDisplayPrivate.h
// https://github.com/PrimeLab-Foundation/VirtualDisplay/blob/main/docs/platform/macos-virtual-display-apis.md
// Mode-list facts were also checked against these authors' current sources:
// https://github.com/enfp-dev-studio/node-mac-virtual-display/blob/main/src/virtual_display.mm
// https://github.com/chromium/chromium/blob/main/ui/display/mac/test/virtual_display_util_mac.mm
// The hiDPI flag is Boolean (1 enables Retina), as used by DeskPad/Chromium.

@protocol DCDescriptorRuntime <NSObject>
- (instancetype)init;
- (void)setName:(NSString *)name;
- (void)setMaxPixelsWide:(unsigned int)width;
- (void)setMaxPixelsHigh:(unsigned int)height;
- (void)setSizeInMillimeters:(CGSize)size;
- (void)setVendorID:(unsigned int)vendor;
- (void)setProductID:(unsigned int)product;
- (void)setSerialNum:(unsigned int)serial;
- (void)setSerialNumber:(unsigned int)serial;
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setDispatchQueue:(dispatch_queue_t)queue;
- (void)setRedPrimary:(CGPoint)point;
- (void)setGreenPrimary:(CGPoint)point;
- (void)setBluePrimary:(CGPoint)point;
- (void)setWhitePoint:(CGPoint)point;
@end

@protocol DCSettingsRuntime <NSObject>
- (instancetype)init;
- (void)setHiDPI:(unsigned int)hiDPI;
- (void)setModes:(NSArray *)modes;
@end

@protocol DCModeRuntime <NSObject>
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(CGFloat)refreshRate;
@end

@protocol DCWideModeRuntime <NSObject>
- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height refreshRate:(CGFloat)refreshRate;
@end

@protocol DCDisplayRuntime <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
- (CGDirectDisplayID)displayID;
@end

@interface DCVirtualDisplayBox : NSObject
@property(nonatomic, strong) id display;
@property(nonatomic, strong) id descriptor;
@property(nonatomic, strong) id settings;
@property(nonatomic) uint32_t serial;
@end

@implementation DCVirtualDisplayBox
@end

static bool DCValidLogicalDimensions(uint32_t width, uint32_t height) {
    return width >= 640 && width <= 4096 && height >= 480 && height <= 2160;
}

static void DCAppendModeSize(DCVirtualDisplayModeSize *sizes, size_t *count,
    uint32_t width, uint32_t height) {
    for (size_t index = 0; index < *count; index++) {
        if (sizes[index].width == width && sizes[index].height == height) return;
    }
    sizes[*count] = (DCVirtualDisplayModeSize){ .width = width, .height = height };
    (*count)++;
}

size_t DCPlanVirtualDisplayModes(uint32_t logicalWidth, uint32_t logicalHeight,
    bool hiDPI, DCVirtualDisplayModeSize *modeSizes, size_t capacity) {
    if (!DCValidLogicalDimensions(logicalWidth, logicalHeight)) return 0;
    DCVirtualDisplayModeSize sizes[DCVirtualDisplayMaximumModeCount];
    size_t count = 0;
    if (hiDPI) {
        // Keep the original backing anchor first. Each subsequent pair offers
        // another workspace without increasing the descriptor's pixel budget.
        // hiDPI remains Boolean; these are mode sizes, not density multipliers.
        for (uint32_t quarterScale = 4; quarterScale <= 16; quarterScale++) {
            const uint32_t width = (logicalWidth * 4 + quarterScale / 2) / quarterScale;
            const uint32_t height = (logicalHeight * 4 + quarterScale / 2) / quarterScale;
            if (width < 640 || height < 480) continue;
            DCAppendModeSize(sizes, &count, width * 2, height * 2);
            DCAppendModeSize(sizes, &count, width, height);
        }
    } else {
        DCAppendModeSize(sizes, &count, logicalWidth, logicalHeight);
    }
    if (modeSizes) {
        for (size_t index = 0; index < count && index < capacity; index++) {
            modeSizes[index] = sizes[index];
        }
    }
    return count;
}

static void DCSetError(char *buffer, size_t capacity, NSString *message) {
    if (buffer && capacity > 0) {
        snprintf(buffer, capacity, "%s", message.UTF8String ?: "Virtual display operation failed.");
    }
}

static BOOL DCCompatibleType(const char *actual, const char *expected) {
    // Runtime encodings can include an Objective-C class name for an object.
    if (actual[0] == '@' && expected[0] == '@') return actual[1] != '?' && expected[1] != '?';
    return strcmp(actual, expected) == 0;
}

static BOOL DCMethodMatches(Class cls, Protocol *expected, SEL selector) {
    Method method = class_getInstanceMethod(cls, selector);
    struct objc_method_description declaration = protocol_getMethodDescription(expected, selector, YES, YES);
    if (!method || !declaration.types) return NO;
    NSMethodSignature *actual = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    NSMethodSignature *wanted = [NSMethodSignature signatureWithObjCTypes:declaration.types];
    if (!actual || !wanted || actual.numberOfArguments != wanted.numberOfArguments
        || !DCCompatibleType(actual.methodReturnType, wanted.methodReturnType)) return NO;
    for (NSUInteger index = 2; index < wanted.numberOfArguments; index++) {
        if (!DCCompatibleType([actual getArgumentTypeAtIndex:index], [wanted getArgumentTypeAtIndex:index])) return NO;
    }
    return YES;
}

static BOOL DCClassSupports(Class cls, Protocol *expected, NSArray<NSString *> *names) {
    if (!cls || !class_getClassMethod(cls, @selector(alloc))) return NO;
    for (NSString *name in names) {
        if (!DCMethodMatches(cls, expected, NSSelectorFromString(name))) return NO;
    }
    return YES;
}

static BOOL DCRuntimeAvailable(void) {
    Class descriptor = NSClassFromString(@"CGVirtualDisplayDescriptor");
    if (!descriptor) return NO;
    Protocol *descriptorAPI = @protocol(DCDescriptorRuntime);
    Class mode = NSClassFromString(@"CGVirtualDisplayMode");
    SEL initializer = @selector(initWithWidth:height:refreshRate:);
    BOOL hasQueue = DCMethodMatches(descriptor, descriptorAPI, @selector(setDispatchQueue:))
        || DCMethodMatches(descriptor, descriptorAPI, @selector(setQueue:));
    return hasQueue
        && DCClassSupports(descriptor, descriptorAPI, @[@"init", @"setName:", @"setMaxPixelsWide:", @"setMaxPixelsHigh:",
            @"setSizeInMillimeters:", @"setVendorID:", @"setProductID:", @"setSerialNum:",
            @"setRedPrimary:", @"setGreenPrimary:", @"setBluePrimary:", @"setWhitePoint:"])
        && DCClassSupports(NSClassFromString(@"CGVirtualDisplaySettings"), @protocol(DCSettingsRuntime), @[@"init", @"setHiDPI:", @"setModes:"])
        && mode && class_getClassMethod(mode, @selector(alloc))
        && (DCMethodMatches(mode, @protocol(DCModeRuntime), initializer)
            || DCMethodMatches(mode, @protocol(DCWideModeRuntime), initializer))
        && DCClassSupports(NSClassFromString(@"CGVirtualDisplay"), @protocol(DCDisplayRuntime), @[@"initWithDescriptor:", @"applySettings:", @"displayID"]);
}

bool DCCanCreateVirtualDisplays(void) {
    @autoreleasepool {
        @try { return DCRuntimeAvailable(); }
        @catch (__unused NSException *exception) { return false; }
    }
}

bool DCValidateVirtualDisplayRequest(const char *name, uint32_t logicalWidth,
    uint32_t logicalHeight, double refreshRate, char *errorBuffer, size_t errorCapacity) {
    @autoreleasepool {
        DCSetError(errorBuffer, errorCapacity, @"");
        if (!DCValidLogicalDimensions(logicalWidth, logicalHeight)
            || !isfinite(refreshRate) || refreshRate < 24 || refreshRate > 120) {
            DCSetError(errorBuffer, errorCapacity, @"Use width 640–4096, height 480–2160, and refresh 24–120 Hz.");
            return false;
        }
        @try {
            NSString *displayName = name ? [[NSString alloc] initWithUTF8String:name] : nil;
            displayName = [displayName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (displayName.length == 0 || displayName.length > 80
                || [displayName rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) {
                DCSetError(errorBuffer, errorCapacity, @"Give the virtual display a name between 1 and 80 characters without control characters.");
                return false;
            }
            return true;
        } @catch (__unused NSException *exception) {
            DCSetError(errorBuffer, errorCapacity, @"The virtual display name is not valid UTF-8 text.");
            return false;
        }
    }
}

DCVirtualDisplayHandle DCCreateVirtualDisplay(const char *name, uint32_t logicalWidth,
    uint32_t logicalHeight, double refreshRate, bool hiDPI, char *errorBuffer, size_t errorCapacity) {
    return DCCreateVirtualDisplayWithSerial(name, logicalWidth, logicalHeight, refreshRate, hiDPI, 0,
                                          errorBuffer, errorCapacity);
}

DCVirtualDisplayHandle DCCreateVirtualDisplayWithSerial(const char *name, uint32_t logicalWidth,
    uint32_t logicalHeight, double refreshRate, bool hiDPI, uint32_t requestedSerial,
    char *errorBuffer, size_t errorCapacity) {
    @autoreleasepool {
        DCSetError(errorBuffer, errorCapacity, @"");
        if (![NSThread isMainThread]) {
            DCSetError(errorBuffer, errorCapacity, @"Virtual displays must be created on the main thread.");
            return NULL;
        }
        if (!DCValidateVirtualDisplayRequest(name, logicalWidth, logicalHeight, refreshRate, errorBuffer, errorCapacity)) {
            return NULL;
        }
        @try {
            if (!DCRuntimeAvailable()) {
                DCSetError(errorBuffer, errorCapacity, @"This macOS build does not expose the expected private CGVirtualDisplay classes and selectors.");
                return NULL;
            }
            NSString *displayName = name ? [[NSString alloc] initWithUTF8String:name] : nil;
            displayName = [displayName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            const uint32_t pixelWidth = logicalWidth * (hiDPI ? 2 : 1);
            const uint32_t pixelHeight = logicalHeight * (hiDPI ? 2 : 1);
            Class descriptorClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
            id<DCDescriptorRuntime> descriptor = [(id<DCDescriptorRuntime>)[descriptorClass alloc] init];
            Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
            id<DCSettingsRuntime> settings = [(id<DCSettingsRuntime>)[settingsClass alloc] init];
            Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
            if (!descriptor || !settings) {
                DCSetError(errorBuffer, errorCapacity, @"macOS could not initialize the virtual display configuration.");
                return NULL;
            }
            [descriptor setName:displayName];
            [descriptor setMaxPixelsWide:pixelWidth];
            [descriptor setMaxPixelsHigh:pixelHeight];
            const double ppi = hiDPI ? 220 : 110;
            [descriptor setSizeInMillimeters:CGSizeMake(25.4 * pixelWidth / ppi, 25.4 * pixelHeight / ppi)];
            [descriptor setVendorID:0x4463]; // BetterDisplayBro, distinct from reference projects.
            [descriptor setProductID:0x1001];
            uint32_t serial = requestedSerial ?: arc4random();
            if (serial == 0) serial = 1;
            [descriptor setSerialNum:serial];
            if (DCMethodMatches(descriptorClass, @protocol(DCDescriptorRuntime), @selector(setSerialNumber:))) {
                [descriptor setSerialNumber:serial];
            }
            if (DCMethodMatches(descriptorClass, @protocol(DCDescriptorRuntime), @selector(setDispatchQueue:))) {
                [descriptor setDispatchQueue:dispatch_get_main_queue()];
            } else {
                [descriptor setQueue:dispatch_get_main_queue()];
            }
            [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
            [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
            [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];
            [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];
            [settings setHiDPI:hiDPI ? 1 : 0];
            DCVirtualDisplayModeSize modeSizes[DCVirtualDisplayMaximumModeCount];
            const size_t modeCount = DCPlanVirtualDisplayModes(logicalWidth, logicalHeight, hiDPI,
                modeSizes, DCVirtualDisplayMaximumModeCount);
            NSMutableArray *modes = [NSMutableArray arrayWithCapacity:modeCount];
            BOOL uses32BitDimensions = DCMethodMatches(modeClass, @protocol(DCModeRuntime), @selector(initWithWidth:height:refreshRate:));
            for (size_t index = 0; index < modeCount; index++) {
                id mode;
                if (uses32BitDimensions) {
                    mode = [(id<DCModeRuntime>)[modeClass alloc]
                        initWithWidth:modeSizes[index].width height:modeSizes[index].height refreshRate:refreshRate];
                } else {
                    mode = [(id<DCWideModeRuntime>)[modeClass alloc]
                        initWithWidth:modeSizes[index].width height:modeSizes[index].height refreshRate:refreshRate];
                }
                if (!mode) {
                    DCSetError(errorBuffer, errorCapacity, @"macOS could not initialize a virtual display mode.");
                    return NULL;
                }
                [modes addObject:mode];
            }
            [settings setModes:modes];

            Class displayClass = NSClassFromString(@"CGVirtualDisplay");
            id<DCDisplayRuntime> display = [(id<DCDisplayRuntime>)[displayClass alloc] initWithDescriptor:descriptor];
            if (!display) {
                DCSetError(errorBuffer, errorCapacity, @"macOS refused to create the virtual screen. If a removed virtual screen is still online, quit and reopen BetterDisplayBro before retrying.");
                return NULL;
            }
            if (![display applySettings:settings]) {
                DCSetError(errorBuffer, errorCapacity, @"macOS rejected the virtual display mode. A partially registered screen may remain until BetterDisplayBro quits.");
                return NULL;
            }
            if ([display displayID] == kCGNullDirectDisplay) {
                DCSetError(errorBuffer, errorCapacity, @"macOS did not assign a display ID to the virtual screen.");
                return NULL;
            }
            DCVirtualDisplayBox *box = [[DCVirtualDisplayBox alloc] init];
            box.display = display;
            box.descriptor = descriptor;
            box.settings = settings;
            box.serial = serial;
            return (DCVirtualDisplayHandle)CFBridgingRetain(box);
        } @catch (NSException *exception) {
            DCSetError(errorBuffer, errorCapacity, [NSString stringWithFormat:
                @"The private virtual display API rejected this request (%@). %@", exception.name,
                exception.reason ?: @"An OS update may have changed the API."]);
            return NULL;
        }
    }
}

uint32_t DCVirtualDisplaySerialNumber(DCVirtualDisplayHandle handle) {
    if (!handle) return 0;
    @autoreleasepool {
        @try { return ((__bridge DCVirtualDisplayBox *)handle).serial; }
        @catch (__unused NSException *exception) { return 0; }
    }
}

uint32_t DCVirtualDisplayID(DCVirtualDisplayHandle handle) {
    if (!handle) return kCGNullDirectDisplay;
    @autoreleasepool {
        @try {
            DCVirtualDisplayBox *box = (__bridge DCVirtualDisplayBox *)handle;
            id<DCDisplayRuntime> display = box.display;
            return display ? [display displayID] : kCGNullDirectDisplay;
        } @catch (__unused NSException *exception) { return kCGNullDirectDisplay; }
    }
}

void DCReleaseVirtualDisplay(DCVirtualDisplayHandle handle) {
    if (!handle) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ DCReleaseVirtualDisplay(handle); });
        return;
    }
    @autoreleasepool {
        @try {
            DCVirtualDisplayBox *box = CFBridgingRelease((CFTypeRef)handle);
            box.settings = nil;
            box.descriptor = nil;
            box.display = nil;
        } @catch (__unused NSException *exception) {
            // Never propagate an Objective-C exception across the C/Swift boundary.
        }
    }
}
