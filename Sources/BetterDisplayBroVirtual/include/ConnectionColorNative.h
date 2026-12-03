#ifndef BETTERDISPLAYBRO_CONNECTION_COLOR_NATIVE_H
#define BETTERDISPLAYBRO_CONNECTION_COLOR_NATIVE_H

#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#if defined(__cplusplus)
extern "C" {
#endif

/// Native transport format returned by WindowServer. Keep all four fields
/// intact, including for rollback; these are not framebuffer depth flags.
/// range: 0 = limited, 1 = full. dynamicRange: 0 = SDR, 2 = HDR10.
/// pixelEncoding: 0 = RGB, 1 = YCbCr 4:4:4, 2 = 4:2:2, 3 = 4:2:0.
typedef struct {
    uint32_t bitsPerComponent;
    uint32_t range;
    uint32_t dynamicRange;
    uint32_t pixelEncoding;
} DCConnectionColorDescriptor;

enum { DCConnectionColorMaximumModeCount = 256 };

typedef struct {
    uint32_t displayID;
    int32_t nativeTimingMode;
    uint64_t endpointID;
    uint64_t displayIdentityFingerprint;
    uint64_t timingFingerprint;
    uint32_t currentIndex;
    uint32_t modeCount;
    DCConnectionColorDescriptor modes[DCConnectionColorMaximumModeCount];
} DCConnectionColorCatalog;

/// Read-only. Returns only the output formats macOS exposes for the current
/// timing. Apple Silicon, macOS 14+, external physical displays only. Fails
/// closed when identity, timing, active format, or runtime ABI cannot be read.
bool DCReadConnectionColorCatalog(
    uint32_t displayID, DCConnectionColorCatalog *catalog,
    char *errorBuffer, size_t errorCapacity
);

/// Read-only identity for external physical Apple silicon display models.
/// Uses the same UUID and registry checks as the native connection backend.
bool DCReadPhysicalDisplayModel(uint32_t displayID, uint32_t *vendorID,
    uint32_t *productID, uint32_t *nativeWidth, uint32_t *nativeHeight);

/// The physical path is mandatory. An optional direct registry ID must agree.
bool DCPhysicalRegistryIDsAgree(uint64_t pathID, uint64_t directID);

/// Canonical physical framebuffer path for automatic DDC endpoint matching.
/// Read-only; validates the live display UUID and excludes virtual displays.
bool DCReadPhysicalDisplayLocation(uint32_t displayID, char *path, size_t capacity);

/// Avoids importing a fixed-size C array into Swift as a tuple.
bool DCConnectionColorDescriptorAt(
    const DCConnectionColorCatalog *catalog, uint32_t index,
    DCConnectionColorDescriptor *descriptor
);

/// Stages an exact output format in a caller-owned public CoreGraphics display
/// configuration transaction. The caller must complete or cancel it. This
/// function does not persist or complete the configuration, and never chooses
/// a replacement format. It rereads the native catalog immediately before
/// staging and requires endpoint, timing, current format, and catalog to match
/// the supplied snapshot. The descriptor must be present in that same catalog.
bool DCConfigureConnectionColorMode(
    CGDisplayConfigRef configuration,
    const DCConnectionColorCatalog *expectedCatalog,
    DCConnectionColorDescriptor descriptor,
    char *errorBuffer, size_t errorCapacity
);

#if defined(__cplusplus)
}
#endif
#endif
