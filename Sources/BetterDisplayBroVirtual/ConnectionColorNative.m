#import "ConnectionColorNative.h"
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <ColorSync/ColorSync.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

// Independent native adapter. The exported names are present in Apple's SDK
// SkyLight/CoreDisplay .tbd files. The signatures and 16-byte by-value layout
// were checked against the installed Apple frameworks' own implementation and
// read-only native queries. No reference application's code or binary is used.
// In particular, Apple's WS::Displays::make_link_description(CADisplayMode*)
// builds {depth, range, dynamic range, pixel encoding}; the named QuartzCore
// formats establish the numeric enum values documented in the public header.
// SLSConfigureDisplayOutputMode appends this exact struct to CGSConfigData and
// is deliberately called inside a public CG display configuration transaction.
// These APIs are private and may disappear. Unsupported paths fail closed.

_Static_assert(sizeof(DCConnectionColorDescriptor) == 16, "Native output descriptor must be 16 bytes");

typedef CGError (*DCCurrentTimingFn)(CGDirectDisplayID, int32_t *);
typedef CGError (*DCOutputCountFn)(CGDirectDisplayID, int32_t, int32_t *);
typedef CGError (*DCOutputDescriptionsFn)(CGDirectDisplayID, int32_t,
    DCConnectionColorDescriptor *, int32_t *, int32_t *);
typedef CGError (*DCTimingDescriptionFn)(CGDirectDisplayID, int32_t, void *, int32_t);
typedef CGError (*DCConfigureOutputFn)(CGDisplayConfigRef, CGDirectDisplayID,
    DCConnectionColorDescriptor);
typedef uint64_t (*DCDisplayServiceIDFn)(CGDirectDisplayID);
typedef CFDictionaryRef (*DCDisplayInfoFn)(CGDirectDisplayID);

typedef struct {
    void *skyLight;
    void *coreDisplay;
    DCCurrentTimingFn currentTiming;
    DCOutputCountFn outputCount;
    DCOutputDescriptionsFn outputDescriptions;
    DCTimingDescriptionFn timingDescription;
    DCConfigureOutputFn configureOutput;
    DCDisplayServiceIDFn serviceID;
    DCDisplayInfoFn displayInfo;
    bool available;
} DCConnectionColorAPI;

static void DCColorError(char *buffer, size_t capacity, NSString *message) {
    if (buffer && capacity > 0) {
        snprintf(buffer, capacity, "%s", message.UTF8String ?: "The output format is unavailable.");
    }
}

static const DCConnectionColorAPI *DCColorAPI(void) {
    static DCConnectionColorAPI api;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
#if defined(__arm64__)
        if (@available(macOS 14.0, *)) {
            api.coreDisplay = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY | RTLD_LOCAL);
            if (!api.coreDisplay) return;
            api.serviceID = (DCDisplayServiceIDFn)dlsym(api.coreDisplay, "CoreDisplay_GetServiceIDForDisplayID");
            api.displayInfo = (DCDisplayInfoFn)dlsym(api.coreDisplay, "CoreDisplay_DisplayCreateInfoDictionary");
            api.skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);
            if (!api.skyLight) return;
            api.currentTiming = (DCCurrentTimingFn)dlsym(api.skyLight, "SLSGetCurrentDisplayMode");
            api.outputCount = (DCOutputCountFn)dlsym(api.skyLight, "SLSGetDisplayOutputModeCount");
            api.outputDescriptions = (DCOutputDescriptionsFn)dlsym(api.skyLight, "SLSGetDisplayOutputModeLinkDescriptions");
            api.timingDescription = (DCTimingDescriptionFn)dlsym(api.skyLight, "SLSGetDisplayModeDescriptionOfLength");
            api.configureOutput = (DCConfigureOutputFn)dlsym(api.skyLight, "SLSConfigureDisplayOutputMode");
            api.available = api.currentTiming && api.outputCount && api.outputDescriptions
                && api.timingDescription && api.configureOutput && api.displayInfo;
        }
#endif
    });
    return &api;
}

static uint64_t DCColorHashWord(uint64_t hash, uint64_t word) {
    for (unsigned int shift = 0; shift < 64; shift += 8) {
        hash ^= (word >> shift) & 0xff;
        hash *= UINT64_C(1099511628211);
    }
    return hash;
}

static uint64_t DCColorTimingFingerprint(CGDisplayModeRef mode, int32_t nativeTiming) {
    uint64_t hash = UINT64_C(14695981039346656037);
    hash = DCColorHashWord(hash, (uint32_t)nativeTiming);
    hash = DCColorHashWord(hash, CGDisplayModeGetIODisplayModeID(mode));
    hash = DCColorHashWord(hash, CGDisplayModeGetWidth(mode));
    hash = DCColorHashWord(hash, CGDisplayModeGetHeight(mode));
    hash = DCColorHashWord(hash, CGDisplayModeGetPixelWidth(mode));
    hash = DCColorHashWord(hash, CGDisplayModeGetPixelHeight(mode));
    // IOFlags can describe HDR/framebuffer properties, so they are deliberately
    // excluded: changing output color must not invalidate rollback's timing.
    double refresh = CGDisplayModeGetRefreshRate(mode);
    uint64_t refreshBits = 0;
    memcpy(&refreshBits, &refresh, sizeof(refreshBits));
    return DCColorHashWord(hash, refreshBits);
}

static bool DCColorDescriptorSane(DCConnectionColorDescriptor descriptor) {
    // These bounds also catch an ABI/layout change before enabling writes.
    bool knownDepth = descriptor.bitsPerComponent == 6 || descriptor.bitsPerComponent == 8
        || descriptor.bitsPerComponent == 10 || descriptor.bitsPerComponent == 12
        || descriptor.bitsPerComponent == 16;
    return knownDepth && descriptor.range <= 1 && descriptor.pixelEncoding <= 3
        && (descriptor.dynamicRange == 0 || descriptor.dynamicRange == 2);
}

bool DCPhysicalRegistryIDsAgree(uint64_t pathID, uint64_t directID) {
    return pathID != 0 && (directID == 0 || directID == pathID);
}

static NSString *DCOnlineUUID(uint32_t displayID) {
    if (!CGDisplayIsOnline(displayID)) return nil;
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(displayID);
    if (!uuid) return nil;
    NSString *value = CFBridgingRelease(CFUUIDCreateString(kCFAllocatorDefault, uuid));
    CFRelease(uuid);
    return value;
}

static bool DCColorConnectionIdentity(const DCConnectionColorAPI *api,
    uint32_t displayID, uint64_t *endpointID, uint64_t *identityFingerprint) {
    if (!api->displayInfo) return false;
    CFDictionaryRef rawInfo = api->displayInfo(displayID);
    if (!rawInfo) return false;
    if (CFGetTypeID(rawInfo) != CFDictionaryGetTypeID()) {
        CFRelease(rawInfo);
        return false;
    }
    NSDictionary *info = CFBridgingRelease(rawInfo);
    NSNumber *virtualDevice = info[@"kCGDisplayIsVirtualDevice"];
    NSNumber *airPlay = info[@"kCGDisplayIsAirPlay"];
    NSString *location = info[@"IODisplayLocation"];
    NSString *reportedUUID = info[@"kCGDisplayUUID"];
    if (![virtualDevice isKindOfClass:NSNumber.class] || virtualDevice.boolValue
        || ![airPlay isKindOfClass:NSNumber.class] || airPlay.boolValue
        || ![location isKindOfClass:NSString.class] || ![location hasPrefix:@"IOService:/"]
        || location.length >= 1024 || ![reportedUUID isKindOfClass:NSString.class]) return false;
    NSString *currentUUID = DCOnlineUUID(displayID);
    if (!currentUUID || [currentUUID caseInsensitiveCompare:reportedUUID] != NSOrderedSame) return false;

    // When CoreDisplay supplies both registry identities they must agree. A
    // nonzero direct ID is not a fallback for a stale or missing dictionary path.
    io_registry_entry_t entry = IORegistryEntryFromPath(kIOMainPortDefault, location.UTF8String);
    if (!entry) return false;
    uint64_t registryID = 0;
    bool physical = (IOObjectConformsTo(entry, "IOMobileFramebuffer") || IOObjectConformsTo(entry, "IOFramebuffer"))
        && IORegistryEntryGetRegistryEntryID(entry, &registryID) == KERN_SUCCESS;
    IOObjectRelease(entry);
    uint64_t directID = api->serviceID ? api->serviceID(displayID) : 0;
    if (!physical || !DCPhysicalRegistryIDsAgree(registryID, directID)
        || ![currentUUID isEqualToString:DCOnlineUUID(displayID)]) return false;
    uint64_t fingerprint = UINT64_C(14695981039346656037);
    NSString *identity = [NSString stringWithFormat:@"%@|%@", currentUUID.lowercaseString, location];
    const unsigned char *bytes = (const unsigned char *)identity.UTF8String;
    for (size_t index = 0; bytes[index]; index++) {
        fingerprint ^= bytes[index];
        fingerprint *= UINT64_C(1099511628211);
    }
    *endpointID = registryID;
    *identityFingerprint = fingerprint;
    return true;
}

bool DCReadPhysicalDisplayLocation(uint32_t displayID, char *path, size_t capacity) {
    if (!path || capacity < 2 || !CGDisplayIsOnline(displayID) || CGDisplayIsBuiltin(displayID)) return false;
    path[0] = 0;
    uint64_t endpoint = 0, fingerprint = 0;
    if (!DCColorConnectionIdentity(DCColorAPI(), displayID, &endpoint, &fingerprint)) return false;
    io_registry_entry_t entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(endpoint));
    if (!entry) return false;
    io_string_t location;
    kern_return_t result = IORegistryEntryGetPath(entry, kIOServicePlane, location);
    IOObjectRelease(entry);
    uint64_t finalEndpoint = 0, finalFingerprint = 0;
    if (result != KERN_SUCCESS || strlen(location) >= capacity
        || !DCColorConnectionIdentity(DCColorAPI(), displayID, &finalEndpoint, &finalFingerprint)
        || finalEndpoint != endpoint || finalFingerprint != fingerprint) return false;
    memcpy(path, location, strlen(location) + 1);
    return true;
}

bool DCReadPhysicalDisplayModel(uint32_t displayID, uint32_t *vendorID,
    uint32_t *productID, uint32_t *nativeWidth, uint32_t *nativeHeight) {
    const DCConnectionColorAPI *api = DCColorAPI();
    if (!api->displayInfo || !vendorID || !productID || !nativeWidth || !nativeHeight
        || CGDisplayIsBuiltin(displayID) || !CGDisplayIsOnline(displayID)) return false;
    uint64_t endpoint = 0, identity = 0;
    if (!DCColorConnectionIdentity(api, displayID, &endpoint, &identity)) return false;
    uint32_t vendor = CGDisplayVendorNumber(displayID), product = CGDisplayModelNumber(displayID);
    if (!vendor || !product || vendor == UINT32_MAX || product == UINT32_MAX) return false;
    *vendorID = vendor; *productID = product; *nativeWidth = 0; *nativeHeight = 0;
    CFArrayRef rawModes = CGDisplayCopyAllDisplayModes(displayID, NULL);
    if (rawModes) {
        for (CFIndex index = 0; index < CFArrayGetCount(rawModes); index++) {
            CGDisplayModeRef mode = (CGDisplayModeRef)CFArrayGetValueAtIndex(rawModes, index);
            // Public IOGraphics kDisplayModeNativeFlag. Do not infer native
            // panel dimensions from the active scaled render backing.
            if ((CGDisplayModeGetIOFlags(mode) & 0x02000000) != 0) {
                size_t width = CGDisplayModeGetPixelWidth(mode), height = CGDisplayModeGetPixelHeight(mode);
                if (width >= 640 && width <= 8192 && height >= 480 && height <= 8192 && width > *nativeWidth) {
                    *nativeWidth = (uint32_t)width; *nativeHeight = (uint32_t)height;
                }
            }
        }
        CFRelease(rawModes);
    }
    uint64_t finalEndpoint = 0, finalIdentity = 0;
    return DCColorConnectionIdentity(api, displayID, &finalEndpoint, &finalIdentity)
        && finalEndpoint == endpoint && finalIdentity == identity
        && CGDisplayVendorNumber(displayID) == vendor && CGDisplayModelNumber(displayID) == product;
}

static bool DCReadColorCatalog(uint32_t displayID, DCConnectionColorCatalog *catalog,
    char *errorBuffer, size_t errorCapacity) {
    const DCConnectionColorAPI *api = DCColorAPI();
    if (!catalog) {
        DCColorError(errorBuffer, errorCapacity, @"The output format snapshot is missing.");
        return false;
    }
    memset(catalog, 0, sizeof(*catalog));
    if (!api->available) {
        DCColorError(errorBuffer, errorCapacity, @"Connection color selection requires Apple Silicon and compatible macOS display services.");
        return false;
    }
    if (!displayID || !CGDisplayIsOnline(displayID) || CGDisplayIsBuiltin(displayID)
        || CGDisplayIsInMirrorSet(displayID)) {
        DCColorError(errorBuffer, errorCapacity, @"Connection color selection is available for an online, unmirrored external display.");
        return false;
    }
    uint64_t endpointID = 0, identityFingerprint = 0;
    bool identityVerified = DCColorConnectionIdentity(api, displayID, &endpointID, &identityFingerprint);
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(displayID);
    int32_t timing = -1;
    if (!identityVerified || !mode || api->currentTiming(displayID, &timing) != kCGErrorSuccess || timing < 0
        || CGDisplayModeGetIODisplayModeID(mode) != (uint32_t)timing) {
        if (mode) CFRelease(mode);
        DCColorError(errorBuffer, errorCapacity, @"macOS did not provide a verifiable physical connection and current timing.");
        return false;
    }
    // The output APIs address the timing vector by index, whereas the current
    // timing API returns its native mode number. Require the number to equal
    // the description at that index rather than guessing a mapping.
    uint32_t timingDescription[64] = {0};
    if (api->timingDescription(displayID, timing, timingDescription, sizeof(timingDescription)) != kCGErrorSuccess
        || timingDescription[0] != (uint32_t)timing) {
        CFRelease(mode);
        DCColorError(errorBuffer, errorCapacity, @"macOS’s current timing could not be matched to its supported output formats.");
        return false;
    }
    uint64_t fingerprint = DCColorTimingFingerprint(mode, timing);
    CFRelease(mode);
    int32_t count = 0;
    if (api->outputCount(displayID, timing, &count) != kCGErrorSuccess
        || count <= 0 || count > DCConnectionColorMaximumModeCount) {
        DCColorError(errorBuffer, errorCapacity, @"macOS did not expose a bounded supported connection format list for this timing.");
        return false;
    }
    int32_t actualCount = count;
    int32_t currentIndex = -1;
    CGError readResult = api->outputDescriptions(displayID, timing, catalog->modes, &actualCount, &currentIndex);
    if (readResult != kCGErrorSuccess || actualCount != count || currentIndex < 0 || currentIndex >= actualCount) {
        memset(catalog, 0, sizeof(*catalog));
        DCColorError(errorBuffer, errorCapacity, @"The supported connection formats changed while macOS was reading them. Refresh and try again.");
        return false;
    }
    for (int32_t index = 0; index < actualCount; index++) {
        if (!DCColorDescriptorSane(catalog->modes[index])) {
            memset(catalog, 0, sizeof(*catalog));
            DCColorError(errorBuffer, errorCapacity, @"macOS returned an unrecognized connection format layout.");
            return false;
        }
    }
    int32_t finalTiming = -1;
    int32_t finalCount = 0;
    uint64_t finalEndpoint = 0, finalIdentity = 0;
    CGDisplayModeRef finalMode = CGDisplayCopyDisplayMode(displayID);
    bool stable = finalMode && api->currentTiming(displayID, &finalTiming) == kCGErrorSuccess
        && finalTiming == timing
        && CGDisplayIsOnline(displayID) && !CGDisplayIsBuiltin(displayID) && !CGDisplayIsInMirrorSet(displayID)
        && api->outputCount(displayID, timing, &finalCount) == kCGErrorSuccess && finalCount == actualCount
        && DCColorConnectionIdentity(api, displayID, &finalEndpoint, &finalIdentity)
        && finalEndpoint == endpointID && finalIdentity == identityFingerprint
        && DCColorTimingFingerprint(finalMode, finalTiming) == fingerprint;
    if (finalMode) CFRelease(finalMode);
    if (!stable) {
        memset(catalog, 0, sizeof(*catalog));
        DCColorError(errorBuffer, errorCapacity, @"The display connection or timing changed. Refresh before choosing an output format.");
        return false;
    }
    catalog->displayID = displayID;
    catalog->nativeTimingMode = timing;
    catalog->endpointID = endpointID;
    catalog->displayIdentityFingerprint = identityFingerprint;
    catalog->timingFingerprint = fingerprint;
    catalog->currentIndex = (uint32_t)currentIndex;
    catalog->modeCount = (uint32_t)actualCount;
    return true;
}

bool DCReadConnectionColorCatalog(uint32_t displayID, DCConnectionColorCatalog *catalog,
    char *errorBuffer, size_t errorCapacity) {
    @autoreleasepool {
        DCColorError(errorBuffer, errorCapacity, @"");
        @try { return DCReadColorCatalog(displayID, catalog, errorBuffer, errorCapacity); }
        @catch (__unused NSException *exception) {
            if (catalog) memset(catalog, 0, sizeof(*catalog));
            DCColorError(errorBuffer, errorCapacity, @"macOS could not read this display’s connection formats.");
            return false;
        }
    }
}

bool DCConnectionColorDescriptorAt(const DCConnectionColorCatalog *catalog,
    uint32_t index, DCConnectionColorDescriptor *descriptor) {
    if (!catalog || !descriptor || catalog->modeCount > DCConnectionColorMaximumModeCount
        || index >= catalog->modeCount) return false;
    *descriptor = catalog->modes[index];
    return true;
}

bool DCConfigureConnectionColorMode(CGDisplayConfigRef configuration,
    const DCConnectionColorCatalog *expectedCatalog, DCConnectionColorDescriptor descriptor,
    char *errorBuffer, size_t errorCapacity) {
    @autoreleasepool {
        DCColorError(errorBuffer, errorCapacity, @"");
        if (!configuration || !expectedCatalog || !expectedCatalog->modeCount
            || expectedCatalog->modeCount > DCConnectionColorMaximumModeCount) {
            DCColorError(errorBuffer, errorCapacity, @"A valid display configuration and output format snapshot are required.");
            return false;
        }
        DCConnectionColorCatalog fresh;
        if (!DCReadConnectionColorCatalog(expectedCatalog->displayID, &fresh, errorBuffer, errorCapacity)) return false;
        if (fresh.endpointID != expectedCatalog->endpointID
            || fresh.displayIdentityFingerprint != expectedCatalog->displayIdentityFingerprint
            || fresh.nativeTimingMode != expectedCatalog->nativeTimingMode
            || fresh.timingFingerprint != expectedCatalog->timingFingerprint
            || fresh.currentIndex != expectedCatalog->currentIndex
            || fresh.modeCount != expectedCatalog->modeCount
            || memcmp(fresh.modes, expectedCatalog->modes, fresh.modeCount * sizeof(descriptor)) != 0) {
            DCColorError(errorBuffer, errorCapacity, @"The connection, timing, or available formats changed. Refresh before applying.");
            return false;
        }
        bool supported = false;
        for (uint32_t index = 0; index < fresh.modeCount; index++) {
            if (memcmp(&fresh.modes[index], &descriptor, sizeof(descriptor)) == 0) supported = true;
        }
        if (!supported) {
            DCColorError(errorBuffer, errorCapacity, @"The requested output format is no longer supported for the current timing.");
            return false;
        }
        @try {
            CGError result = DCColorAPI()->configureOutput(configuration, fresh.displayID, descriptor);
            if (result == kCGErrorSuccess) return true;
            DCColorError(errorBuffer, errorCapacity,
                [NSString stringWithFormat:@"macOS rejected the connection format (display error %d).", result]);
            return false;
        } @catch (__unused NSException *exception) {
            DCColorError(errorBuffer, errorCapacity, @"macOS could not stage this connection format.");
            return false;
        }
    }
}
