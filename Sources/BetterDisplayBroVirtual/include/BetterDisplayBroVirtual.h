#ifndef BETTERDISPLAYBRO_VIRTUAL_H
#define BETTERDISPLAYBRO_VIRTUAL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "ConnectionColorNative.h"

#if defined(__cplusplus)
extern "C" {
#endif

typedef struct DCVirtualDisplayOpaque *DCVirtualDisplayHandle;

typedef struct {
    uint32_t width;
    uint32_t height;
} DCVirtualDisplayModeSize;

/// At most thirteen backing/logical pairs, for interface scales 1–4 in 0.25 steps.
enum { DCVirtualDisplayMaximumModeCount = 26 };

/// Pure mode-list planning. Never looks up a private class or creates a screen.
/// HiDPI keeps the requested workspace and adds smaller workspaces in 0.25 scale
/// steps, with backing anchors twice each size. Whole-pixel rounding preserves
/// the requested aspect to within half a pixel per dimension. Choices below
/// 640×480 are omitted. All modes fit within twice the requested dimensions.
/// Standard-density requests contain only the requested size. Invalid logical
/// dimensions return zero. Returns the full count, writing up to capacity sizes;
/// pass NULL to query the required capacity. Duplicate sizes are omitted.
size_t DCPlanVirtualDisplayModes(
    uint32_t logicalWidth, uint32_t logicalHeight, bool hiDPI,
    DCVirtualDisplayModeSize *modeSizes, size_t capacity
);

/// Read-only runtime class/selector inspection. Does not create a display.
bool DCCanCreateVirtualDisplays(void);

/// Pure request validation. Never looks up a private class or creates a screen.
bool DCValidateVirtualDisplayRequest(
    const char *name, uint32_t logicalWidth, uint32_t logicalHeight,
    double refreshRate, char *errorBuffer, size_t errorCapacity
);

/// Main thread only. Width and height are logical points. A HiDPI request
/// advertises a backing framebuffer twice that size in each dimension and
/// smaller workspaces from DCPlanVirtualDisplayModes. macOS chooses which
/// HiDPI variants are available for the advertised modes.
/// Returns an owned handle, or NULL and a UTF-8 message in errorBuffer.
/// The handle keeps the display alive until DCReleaseVirtualDisplay is called.
DCVirtualDisplayHandle DCCreateVirtualDisplay(
    const char *name,
    uint32_t logicalWidth,
    uint32_t logicalHeight,
    double refreshRate,
    bool hiDPI,
    char *errorBuffer,
    size_t errorCapacity
);

/// A nonzero serial preserves monitor identity for a saved screen definition.
/// Callers must not create two active displays with the same descriptor serial.
DCVirtualDisplayHandle DCCreateVirtualDisplayWithSerial(
    const char *name, uint32_t logicalWidth, uint32_t logicalHeight,
    double refreshRate, bool hiDPI, uint32_t serial,
    char *errorBuffer, size_t errorCapacity
);

uint32_t DCVirtualDisplayID(DCVirtualDisplayHandle handle);
/// Descriptor serial, used to verify a display that registers asynchronously.
uint32_t DCVirtualDisplaySerialNumber(DCVirtualDisplayHandle handle);

/// Release each handle exactly once on the main thread. Some macOS versions
/// retain virtual displays internally until the creating process exits.
void DCReleaseVirtualDisplay(DCVirtualDisplayHandle handle);

#if defined(__cplusplus)
}
#endif

#endif
