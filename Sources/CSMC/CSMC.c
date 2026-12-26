#include "CSMC.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>

typedef struct {
    char major;
    char minor;
    char build;
    char reserved[1];
    uint16_t release;
} SMCKeyData_vers_t;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCKeyData_pLimitData_t;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t dataAttributes;
} SMCKeyData_keyInfo_t;

typedef struct {
    uint32_t key;
    SMCKeyData_vers_t vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t keyInfo;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCKeyData_t;

typedef struct {
    uint32_t key;
    char name[5];
    uint32_t dataSize;
    uint32_t dataType;
    char dataTypeStr[5];
} CSMCKeyMeta;

struct CSMCReader {
    io_connect_t conn;
    CSMCKeyMeta *keys;
    int count;
    int capacity;
};

static void uint32_to_fourcc(uint32_t k, char out[5]) {
    out[0] = (char)((k >> 24) & 0xff);
    out[1] = (char)((k >> 16) & 0xff);
    out[2] = (char)((k >> 8) & 0xff);
    out[3] = (char)(k & 0xff);
    out[4] = '\0';
}

static uint32_t fourcc_to_uint32(const char *s) {
    return ((uint32_t)(uint8_t)s[0] << 24) |
           ((uint32_t)(uint8_t)s[1] << 16) |
           ((uint32_t)(uint8_t)s[2] << 8)  |
           ((uint32_t)(uint8_t)s[3]);
}

static bool decode_smc_value(const char dts[5], uint32_t sz, const uint8_t bytes[32], double *outVal) {
    if (strcmp(dts, "flt ") == 0 && sz == 4) {
        float f = 0.0f;
        memcpy(&f, bytes, 4);
        *outVal = (double)f;
        return true;
    } else if (strcmp(dts, "sp78") == 0 && sz == 2) {
        int16_t s = (int16_t)(((uint16_t)bytes[0] << 8) | bytes[1]);
        *outVal = (double)s / 256.0;
        return true;
    } else if (strcmp(dts, "fp88") == 0 && sz == 2) {
        uint16_t u = ((uint16_t)bytes[0] << 8) | bytes[1];
        *outVal = (double)u / 256.0;
        return true;
    } else if (strcmp(dts, "ui16") == 0 && sz == 2) {
        uint16_t u = ((uint16_t)bytes[0] << 8) | bytes[1];
        *outVal = (double)u;
        return true;
    } else if (strcmp(dts, "si16") == 0 && sz == 2) {
        int16_t s = (int16_t)(((uint16_t)bytes[0] << 8) | bytes[1]);
        *outVal = (double)s;
        return true;
    } else if (strcmp(dts, "ui32") == 0 && sz == 4) {
        uint32_t u = ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
                     ((uint32_t)bytes[2] << 8)  | bytes[3];
        *outVal = (double)u;
        return true;
    } else if (strcmp(dts, "ui8 ") == 0 && sz == 1) {
        *outVal = (double)bytes[0];
        return true;
    } else if (strcmp(dts, "ioft") == 0 && sz == 8) {
        uint64_t u = 0;
        memcpy(&u, bytes, 8);
        *outVal = (double)u / 65536.0;
        return true;
    }
    return false;
}

CSMCReader *csmc_open(void) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (svc == 0) return NULL;

    io_connect_t conn = 0;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS || conn == 0) return NULL;

    CSMCReader *r = (CSMCReader *)calloc(1, sizeof(CSMCReader));
    if (!r) {
        IOServiceClose(conn);
        return NULL;
    }
    r->conn = conn;

    // Query #KEY count
    SMCKeyData_t in = {0}, out = {0};
    size_t outSz = sizeof(out);
    in.key = fourcc_to_uint32("#KEY");
    in.data8 = 9;
    if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS) {
        csmc_close(r);
        return NULL;
    }
    in.keyInfo.dataSize = out.keyInfo.dataSize;
    in.data8 = 5;
    memset(&out, 0, sizeof(out));
    if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS) {
        csmc_close(r);
        return NULL;
    }
    uint32_t nkeys = ((uint32_t)out.bytes[0] << 24) | ((uint32_t)out.bytes[1] << 16) |
                     ((uint32_t)out.bytes[2] << 8)  | out.bytes[3];

    r->capacity = 256;
    r->keys = (CSMCKeyMeta *)calloc((size_t)r->capacity, sizeof(CSMCKeyMeta));

    for (uint32_t i = 0; i < nkeys; i++) {
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.data8 = 8; // kSMCGetKeyFromIndex
        in.data32 = i;
        if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS) continue;

        char name[5];
        uint32_to_fourcc(out.key, name);
        bool isPVI = (name[0] == 'P' || name[0] == 'V' || name[0] == 'I');
        bool isBattTemp = (name[0] == 'T' && name[1] == 'B');
        if (!isPVI && !isBattTemp) continue;

        uint32_t key = out.key;
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.key = key;
        in.data8 = 9; // kSMCGetKeyInfo
        if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS || out.result != 0) continue;

        uint32_t sz = out.keyInfo.dataSize;
        char dts[5];
        uint32_to_fourcc(out.keyInfo.dataType, dts);

        // Verify readable & supported type once
        memset(&in, 0, sizeof(in));
        memset(&out, 0, sizeof(out));
        in.key = key;
        in.keyInfo.dataSize = sz;
        in.data8 = 5; // kSMCReadKey
        if (IOConnectCallStructMethod(conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS || out.result != 0) continue;

        double testVal = 0.0;
        if (!decode_smc_value(dts, sz, out.bytes, &testVal)) continue;

        if (r->count >= r->capacity) {
            r->capacity *= 2;
            r->keys = (CSMCKeyMeta *)realloc(r->keys, (size_t)r->capacity * sizeof(CSMCKeyMeta));
        }
        CSMCKeyMeta *meta = &r->keys[r->count++];
        meta->key = key;
        memcpy(meta->name, name, 5);
        meta->dataSize = sz;
        meta->dataType = out.keyInfo.dataType;
        memcpy(meta->dataTypeStr, dts, 5);
    }

    return r;
}

void csmc_close(CSMCReader *reader) {
    if (!reader) return;
    if (reader->conn != 0) {
        IOServiceClose(reader->conn);
        reader->conn = 0;
    }
    free(reader->keys);
    free(reader);
}

int csmc_key_count(const CSMCReader *reader) {
    return reader ? reader->count : 0;
}

int csmc_read_all(CSMCReader *reader, CSMCRawReading *outReadings, int maxReadings) {
    if (!reader || !outReadings || maxReadings <= 0) return 0;
    int written = 0;
    size_t outSz = sizeof(SMCKeyData_t);

    for (int i = 0; i < reader->count && written < maxReadings; i++) {
        const CSMCKeyMeta *meta = &reader->keys[i];
        SMCKeyData_t in = {0}, out = {0};
        in.key = meta->key;
        in.keyInfo.dataSize = meta->dataSize;
        in.data8 = 5; // kSMCReadKey

        if (IOConnectCallStructMethod(reader->conn, 2, &in, sizeof(in), &out, &outSz) != KERN_SUCCESS || out.result != 0) {
            continue;
        }
        double val = 0.0;
        if (decode_smc_value(meta->dataTypeStr, meta->dataSize, out.bytes, &val)) {
            memcpy(outReadings[written].name, meta->name, 5);
            outReadings[written].kind = meta->name[0];
            outReadings[written].value = val;
            written++;
        }
    }
    return written;
}

// MARK: - IOReport Dynamic Bridge for GPU Energy

typedef CFDictionaryRef (*CopyChannelsInGroupFn)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
typedef void *(*CreateSubscriptionFn)(void *, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);
typedef CFDictionaryRef (*CreateSamplesFn)(void *, CFMutableDictionaryRef, CFTypeRef);
typedef CFDictionaryRef (*CreateSamplesDeltaFn)(CFDictionaryRef, CFDictionaryRef, CFTypeRef);
typedef CFStringRef (*ChannelGetChannelNameFn)(CFDictionaryRef);
typedef CFStringRef (*ChannelGetUnitLabelFn)(CFDictionaryRef);
typedef int64_t (*SimpleGetIntegerValueFn)(CFDictionaryRef, int32_t);

struct CIOReportReader {
    void *dlHandle;
    void *subscription;
    CFMutableDictionaryRef subbedChannels;
    CFDictionaryRef prevSample;
    CFAbsoluteTime prevTime;

    CreateSamplesFn createSamples;
    CreateSamplesDeltaFn createDelta;
    ChannelGetChannelNameFn getName;
    ChannelGetUnitLabelFn getUnit;
    SimpleGetIntegerValueFn getVal;
};

CIOReportReader *cioreport_open(void) {
    void *h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW);
    if (!h) return NULL;

    CopyChannelsInGroupFn copyChannels = (CopyChannelsInGroupFn)dlsym(h, "IOReportCopyChannelsInGroup");
    CreateSubscriptionFn createSub = (CreateSubscriptionFn)dlsym(h, "IOReportCreateSubscription");
    CreateSamplesFn createSamples = (CreateSamplesFn)dlsym(h, "IOReportCreateSamples");
    CreateSamplesDeltaFn createDelta = (CreateSamplesDeltaFn)dlsym(h, "IOReportCreateSamplesDelta");
    ChannelGetChannelNameFn getName = (ChannelGetChannelNameFn)dlsym(h, "IOReportChannelGetChannelName");
    ChannelGetUnitLabelFn getUnit = (ChannelGetUnitLabelFn)dlsym(h, "IOReportChannelGetUnitLabel");
    SimpleGetIntegerValueFn getVal = (SimpleGetIntegerValueFn)dlsym(h, "IOReportSimpleGetIntegerValue");

    if (!copyChannels || !createSub || !createSamples || !createDelta || !getName || !getUnit || !getVal) {
        dlclose(h);
        return NULL;
    }

    CFDictionaryRef ch = copyChannels(CFSTR("Energy Model"), NULL, 0, 0, 0);
    if (!ch) {
        dlclose(h);
        return NULL;
    }
    CFMutableDictionaryRef mutableCh = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, ch);
    CFRelease(ch);
    if (!mutableCh) {
        dlclose(h);
        return NULL;
    }

    CFMutableDictionaryRef subbed = NULL;
    void *sub = createSub(NULL, mutableCh, &subbed, 0, NULL);
    CFRelease(mutableCh);
    if (!sub || !subbed) {
        if (subbed) CFRelease(subbed);
        dlclose(h);
        return NULL;
    }

    CIOReportReader *r = (CIOReportReader *)calloc(1, sizeof(CIOReportReader));
    r->dlHandle = h;
    r->subscription = sub;
    r->subbedChannels = subbed;
    r->createSamples = createSamples;
    r->createDelta = createDelta;
    r->getName = getName;
    r->getUnit = getUnit;
    r->getVal = getVal;

    r->prevSample = createSamples(sub, subbed, NULL);
    r->prevTime = CFAbsoluteTimeGetCurrent();
    return r;
}

void cioreport_close(CIOReportReader *reader) {
    if (!reader) return;
    if (reader->prevSample) CFRelease(reader->prevSample);
    if (reader->subbedChannels) CFRelease(reader->subbedChannels);
    if (reader->subscription) CFRelease((CFTypeRef)reader->subscription);
    if (reader->dlHandle) dlclose(reader->dlHandle);
    free(reader);
}

double cioreport_sample_gpu_watts(CIOReportReader *reader) {
    if (!reader || !reader->prevSample) return -1.0;

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    double dt = now - reader->prevTime;
    if (dt < 0.05) return -1.0;

    CFDictionaryRef cur = reader->createSamples(reader->subscription, reader->subbedChannels, NULL);
    if (!cur) return -1.0;

    CFDictionaryRef delta = reader->createDelta(reader->prevSample, cur, NULL);
    CFRelease(reader->prevSample);
    reader->prevSample = cur;
    reader->prevTime = now;

    if (!delta) return -1.0;

    double gpuWatts = -1.0;
    CFArrayRef arr = (CFArrayRef)CFDictionaryGetValue(delta, CFSTR("IOReportChannels"));
    if (arr && CFGetTypeID(arr) == CFArrayGetTypeID()) {
        CFIndex count = CFArrayGetCount(arr);
        for (CFIndex i = 0; i < count; i++) {
            CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(arr, i);
            CFStringRef name = reader->getName(item);
            if (!name) continue;
            if (CFStringCompare(name, CFSTR("GPU Energy"), 0) == kCFCompareEqualTo) {
                int64_t raw = reader->getVal(item, 0);
                CFStringRef unit = reader->getUnit(item);
                double scale = 1e-9; // default nJ
                if (unit) {
                    if (CFStringFind(unit, CFSTR("mJ"), 0).location != kCFNotFound) scale = 1e-3;
                    else if (CFStringFind(unit, CFSTR("uJ"), 0).location != kCFNotFound) scale = 1e-6;
                    else if (CFStringFind(unit, CFSTR("nJ"), 0).location != kCFNotFound) scale = 1e-9;
                }
                if (raw >= 0) {
                    gpuWatts = ((double)raw * scale) / dt;
                }
                break;
            }
        }
    }

    CFRelease(delta);
    return gpuWatts;
}
