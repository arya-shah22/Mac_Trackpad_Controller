//
//  MultitouchBridgeC.c
//  TrackControl
//

#include "MultitouchBridgeC.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

_Static_assert(sizeof(MTContactStruct) == 96, "MTContactStruct must be 96 bytes on arm64 macOS");
_Static_assert(offsetof(MTContactStruct, state) == 20, "state offset mismatch");
_Static_assert(offsetof(MTContactStruct, angle) == 56, "angle offset mismatch");
_Static_assert(offsetof(MTContactStruct, majorAxis) == 60, "majorAxis offset mismatch");
_Static_assert(offsetof(MTContactStruct, minorAxis) == 64, "minorAxis offset mismatch");

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFn)(MTDeviceRef device, MTContactStruct *data, int numFingers, double timestamp, int frame);

typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef CFTypeRef (*MTDeviceCreateDefaultFn)(void);
typedef void (*MTDeviceReleaseFn)(MTDeviceRef);
typedef OSStatus (*MTDeviceStartFn)(MTDeviceRef, int);
typedef OSStatus (*MTDeviceStopFn)(MTDeviceRef);
typedef bool (*MTDeviceBoolFn)(MTDeviceRef);
typedef OSStatus (*MTDeviceGetIDFn)(MTDeviceRef, uint64_t *);
typedef OSStatus (*MTDeviceGetFamilyFn)(MTDeviceRef, int *);
typedef OSStatus (*MTDeviceGetDimsFn)(MTDeviceRef, int *, int *);
typedef void (*MTRegisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFn);
typedef void (*MTUnregisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFn);

typedef struct {
    void *handle;
    MTDeviceCreateListFn createList;
    MTDeviceCreateDefaultFn createDefault;
    MTDeviceReleaseFn releaseDevice;
    MTDeviceStartFn startDevice;
    MTDeviceStopFn stopDevice;
    MTDeviceBoolFn isRunning;
    MTDeviceBoolFn isBuiltIn;
    MTDeviceBoolFn isOpaqueSurface;
    MTDeviceBoolFn supportsForce;
    MTDeviceBoolFn supportsActuation;
    MTDeviceGetIDFn getDeviceID;
    MTDeviceGetFamilyFn getFamilyID;
    MTDeviceGetDimsFn getSurfaceDims;
    MTRegisterContactFrameCallbackFn registerContactCallback;
    MTUnregisterContactFrameCallbackFn unregisterContactCallback;
} MTSymbols;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static MTSymbols g_syms = {0};
static bool g_symsLoaded = false;
static MTDeviceRef g_activeDevice = NULL;
static uint64_t g_activeDeviceID = 0;
static _Atomic(MTSwiftFrameHandler) g_swiftHandler = NULL;
static atomic_bool g_running = false;

static void copy_err(char *dst, size_t dstLen, const char *msg) {
    if (!dst || dstLen == 0) return;
    snprintf(dst, dstLen, "%s", msg ? msg : "");
}

static bool load_symbols(char *errOut, size_t errOutLen) {
    if (g_symsLoaded) {
        return g_syms.handle != NULL &&
               g_syms.createList != NULL &&
               g_syms.startDevice != NULL &&
               g_syms.stopDevice != NULL &&
               g_syms.registerContactCallback != NULL &&
               g_syms.unregisterContactCallback != NULL;
    }

    const char *path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport";
    void *h = dlopen(path, RTLD_LAZY);
    if (!h) {
        const char *dlErr = dlerror();
        copy_err(errOut, errOutLen, dlErr ? dlErr : "Failed to dlopen MultitouchSupport.framework");
        g_symsLoaded = true;
        return false;
    }

    g_syms.handle = h;
    g_syms.createList = (MTDeviceCreateListFn)dlsym(h, "MTDeviceCreateList");
    g_syms.createDefault = (MTDeviceCreateDefaultFn)dlsym(h, "MTDeviceCreateDefault");
    g_syms.releaseDevice = (MTDeviceReleaseFn)dlsym(h, "MTDeviceRelease");
    g_syms.startDevice = (MTDeviceStartFn)dlsym(h, "MTDeviceStart");
    g_syms.stopDevice = (MTDeviceStopFn)dlsym(h, "MTDeviceStop");
    g_syms.isRunning = (MTDeviceBoolFn)dlsym(h, "MTDeviceIsRunning");
    g_syms.isBuiltIn = (MTDeviceBoolFn)dlsym(h, "MTDeviceIsBuiltIn");
    g_syms.isOpaqueSurface = (MTDeviceBoolFn)dlsym(h, "MTDeviceIsOpaqueSurface");
    g_syms.supportsForce = (MTDeviceBoolFn)dlsym(h, "MTDeviceSupportsForce");
    g_syms.supportsActuation = (MTDeviceBoolFn)dlsym(h, "MTDeviceSupportsActuation");
    g_syms.getDeviceID = (MTDeviceGetIDFn)dlsym(h, "MTDeviceGetDeviceID");
    g_syms.getFamilyID = (MTDeviceGetFamilyFn)dlsym(h, "MTDeviceGetFamilyID");
    g_syms.getSurfaceDims = (MTDeviceGetDimsFn)dlsym(h, "MTDeviceGetSensorSurfaceDimensions");
    g_syms.registerContactCallback = (MTRegisterContactFrameCallbackFn)dlsym(h, "MTRegisterContactFrameCallback");
    g_syms.unregisterContactCallback = (MTUnregisterContactFrameCallbackFn)dlsym(h, "MTUnregisterContactFrameCallback");
    g_symsLoaded = true;

    bool ok = g_syms.createList != NULL &&
              g_syms.startDevice != NULL &&
              g_syms.stopDevice != NULL &&
              g_syms.registerContactCallback != NULL &&
              g_syms.unregisterContactCallback != NULL;
    if (!ok) {
        copy_err(errOut, errOutLen, "One or more required MultitouchSupport symbols are missing.");
    }
    return ok;
}

static MTDeviceMetadataC read_device_metadata(MTDeviceRef dev) {
    MTDeviceMetadataC meta;
    memset(&meta, 0, sizeof(meta));
    if (!dev) return meta;
    if (g_syms.getDeviceID) g_syms.getDeviceID(dev, &meta.deviceID);
    if (g_syms.getFamilyID) g_syms.getFamilyID(dev, &meta.familyID);
    if (g_syms.getSurfaceDims) g_syms.getSurfaceDims(dev, &meta.surfaceWidthHundredthsMM, &meta.surfaceHeightHundredthsMM);
    if (g_syms.isBuiltIn) meta.isBuiltIn = g_syms.isBuiltIn(dev);
    if (g_syms.isOpaqueSurface) meta.isOpaqueSurface = g_syms.isOpaqueSurface(dev);
    if (g_syms.supportsForce) meta.supportsForce = g_syms.supportsForce(dev);
    if (g_syms.supportsActuation) meta.supportsActuation = g_syms.supportsActuation(dev);
    return meta;
}

static MTDeviceRef retain_built_in_device(MTDeviceMetadataC *outMeta, int32_t *outCount) {
    if (outCount) *outCount = 0;
    if (!g_syms.createList) return NULL;
    CFArrayRef list = g_syms.createList();
    if (!list) return NULL;

    CFIndex count = CFArrayGetCount(list);
    if (outCount) *outCount = (int32_t)count;

    MTDeviceRef selected = NULL;
    for (CFIndex i = 0; i < count; i++) {
        MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        if (!dev) continue;
        bool builtIn = g_syms.isBuiltIn ? g_syms.isBuiltIn(dev) : false;
        if (builtIn) {
            selected = (MTDeviceRef)CFRetain(dev);
            if (outMeta) *outMeta = read_device_metadata(dev);
            break;
        }
    }
    CFRelease(list);
    return selected;
}

static int mt_internal_contact_callback(MTDeviceRef device, MTContactStruct *data, int numFingers, double timestamp, int frame) {
    if (!atomic_load(&g_running)) return 0;
    MTSwiftFrameHandler handler = atomic_load(&g_swiftHandler);
    if (!handler) return 0;
    uint64_t devID = g_activeDeviceID;
    if (devID == 0 && g_syms.getDeviceID && device != NULL) {
        g_syms.getDeviceID(device, &devID);
    }
    handler(devID, data, (int32_t)numFingers, timestamp, (int32_t)frame);
    return 0;
}

MTBridgeProbeResultC mt_bridge_probe(MTDeviceMetadataC *outBuiltInDevice) {
    MTBridgeProbeResultC result;
    memset(&result, 0, sizeof(result));
    if (outBuiltInDevice) memset(outBuiltInDevice, 0, sizeof(*outBuiltInDevice));

    pthread_mutex_lock(&g_lock);
    bool symsOK = load_symbols(result.errorMessage, sizeof(result.errorMessage));
    result.frameworkLoaded = (g_syms.handle != NULL);
    result.requiredSymbolsPresent = symsOK;
    if (symsOK) {
        MTDeviceMetadataC meta;
        memset(&meta, 0, sizeof(meta));
        MTDeviceRef builtIn = retain_built_in_device(&meta, &result.deviceCount);
        if (builtIn) {
            result.hasBuiltInDevice = true;
            if (outBuiltInDevice) *outBuiltInDevice = meta;
            if (g_syms.releaseDevice) {
                g_syms.releaseDevice(builtIn);
            } else {
                CFRelease(builtIn);
            }
        } else {
            copy_err(result.errorMessage, sizeof(result.errorMessage),
                     result.deviceCount == 0
                     ? "No multitouch devices returned by MTDeviceCreateList (verify Input Monitoring permission and built-in trackpad hardware)."
                     : "No built-in trackpad found among detected multitouch devices.");
        }
    }
    pthread_mutex_unlock(&g_lock);
    return result;
}

bool mt_bridge_start_built_in(MTSwiftFrameHandler handler, MTDeviceMetadataC *outDevice, char *errorOut, size_t errorOutLen) {
    if (!handler) {
        copy_err(errorOut, errorOutLen, "Missing frame handler callback.");
        return false;
    }

    pthread_mutex_lock(&g_lock);
    if (atomic_load(&g_running) && g_activeDevice != NULL) {
        atomic_store(&g_swiftHandler, handler);
        if (outDevice) *outDevice = read_device_metadata(g_activeDevice);
        pthread_mutex_unlock(&g_lock);
        return true;
    }

    if (!load_symbols(errorOut, errorOutLen)) {
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    MTDeviceMetadataC meta;
    memset(&meta, 0, sizeof(meta));
    int32_t devCount = 0;
    MTDeviceRef dev = retain_built_in_device(&meta, &devCount);
    if (!dev) {
        copy_err(errorOut, errorOutLen,
                 devCount == 0
                 ? "No multitouch devices accessible (check Input Monitoring permission or hardware availability)."
                 : "No built-in MacBook trackpad detected.");
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    g_activeDevice = dev;
    g_activeDeviceID = meta.deviceID;
    atomic_store(&g_swiftHandler, handler);
    atomic_store(&g_running, true);

    g_syms.registerContactCallback(dev, mt_internal_contact_callback);
    OSStatus status = g_syms.startDevice(dev, 0);
    if (status != noErr) {
        atomic_store(&g_running, false);
        atomic_store(&g_swiftHandler, NULL);
        g_syms.unregisterContactCallback(dev, mt_internal_contact_callback);
        if (g_syms.releaseDevice) {
            g_syms.releaseDevice(dev);
        } else {
            CFRelease(dev);
        }
        g_activeDevice = NULL;
        g_activeDeviceID = 0;
        snprintf(errorOut, errorOutLen, "MTDeviceStart failed with OSStatus %d", (int)status);
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    if (outDevice) *outDevice = meta;
    pthread_mutex_unlock(&g_lock);
    return true;
}

void mt_bridge_stop(void) {
    pthread_mutex_lock(&g_lock);
    atomic_store(&g_running, false);
    atomic_store(&g_swiftHandler, NULL);
    if (g_activeDevice != NULL && g_symsLoaded) {
        if (g_syms.unregisterContactCallback) {
            g_syms.unregisterContactCallback(g_activeDevice, mt_internal_contact_callback);
        }
        if (g_syms.stopDevice) {
            g_syms.stopDevice(g_activeDevice);
        }
        if (g_syms.releaseDevice) {
            g_syms.releaseDevice(g_activeDevice);
        } else {
            CFRelease(g_activeDevice);
        }
        g_activeDevice = NULL;
        g_activeDeviceID = 0;
    }
    pthread_mutex_unlock(&g_lock);
}

bool mt_bridge_is_running(void) {
    return atomic_load(&g_running);
}

size_t mt_bridge_contact_struct_size(void) {
    return sizeof(MTContactStruct);
}

bool mt_bridge_verify_contact_offsets(void) {
    return sizeof(MTContactStruct) == 96 &&
           offsetof(MTContactStruct, frame) == 0 &&
           offsetof(MTContactStruct, timestamp) == 8 &&
           offsetof(MTContactStruct, pathIndex) == 16 &&
           offsetof(MTContactStruct, state) == 20 &&
           offsetof(MTContactStruct, fingerID) == 24 &&
           offsetof(MTContactStruct, normalizedVector) == 32 &&
           offsetof(MTContactStruct, angle) == 56 &&
           offsetof(MTContactStruct, majorAxis) == 60 &&
           offsetof(MTContactStruct, minorAxis) == 64;
}
