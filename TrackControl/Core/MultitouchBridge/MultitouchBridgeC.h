//
//  MultitouchBridgeC.h
//  TrackControl
//

#ifndef MultitouchBridgeC_h
#define MultitouchBridgeC_h

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    float x;
    float y;
} MTPointC;

typedef struct {
    MTPointC position;
    MTPointC velocity;
} MTVectorC;

/// Verified 96-byte layout on arm64 macOS 27.0 against MultitouchSupport.framework symbols:
/// - state @ offset 20 (MTContact_isActive)
/// - angle @ offset 56 (MTContact_getEllipseOrientationDegrees)
/// - majorAxis @ offset 60 (MTContact_getEllipseMajorAxisRadius)
/// - minorAxis @ offset 64 (MTContact_getEllipseMinorAxisRadius)
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t pathIndex;
    uint32_t state;
    int32_t fingerID;
    int32_t handID;
    MTVectorC normalizedVector;
    float zTotal;
    int32_t field9;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVectorC absoluteVector;
    int32_t field14;
    int32_t field15;
    float zDensity;
} MTContactStruct;

typedef struct {
    uint64_t deviceID;
    int32_t familyID;
    int32_t surfaceWidthHundredthsMM;
    int32_t surfaceHeightHundredthsMM;
    bool isBuiltIn;
    bool isOpaqueSurface;
    bool supportsForce;
    bool supportsActuation;
} MTDeviceMetadataC;

typedef struct {
    bool frameworkLoaded;
    bool requiredSymbolsPresent;
    bool hasBuiltInDevice;
    int32_t deviceCount;
    char errorMessage[256];
} MTBridgeProbeResultC;

typedef void (*MTSwiftFrameHandler)(
    uint64_t deviceID,
    const MTContactStruct *contacts,
    int32_t contactCount,
    double timestamp,
    int32_t frame
);

MTBridgeProbeResultC mt_bridge_probe(MTDeviceMetadataC *outBuiltInDevice);
bool mt_bridge_start_built_in(MTSwiftFrameHandler handler, MTDeviceMetadataC *outDevice, char *errorOut, size_t errorOutLen);
void mt_bridge_stop(void);
bool mt_bridge_is_running(void);
size_t mt_bridge_contact_struct_size(void);
bool mt_bridge_verify_contact_offsets(void);

#ifdef __cplusplus
}
#endif

#endif /* MultitouchBridgeC_h */
