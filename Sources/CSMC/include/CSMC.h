#ifndef CSMC_H
#define CSMC_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct CSMCReader CSMCReader;

typedef struct {
    char name[5];
    char kind;      // 'P', 'V', or 'I'
    double value;
} CSMCRawReading;

CSMCReader *csmc_open(void);
void csmc_close(CSMCReader *reader);
int csmc_key_count(const CSMCReader *reader);
int csmc_read_all(CSMCReader *reader, CSMCRawReading *outReadings, int maxReadings);

typedef struct CIOReportReader CIOReportReader;

CIOReportReader *cioreport_open(void);
void cioreport_close(CIOReportReader *reader);
/// Returns instantaneous GPU watts from IOReport Energy Model delta, or -1.0 if unavailable.
double cioreport_sample_gpu_watts(CIOReportReader *reader);

#ifdef __cplusplus
}
#endif

#endif /* CSMC_H */
