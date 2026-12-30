#pragma once
#include <stdint.h>

// Optional Mac development build only. No commands or writable interface.
typedef struct {
    double cpu, gpu, battery, ssd, palm, wifi, fan1, fan2, max1, max2, adapter, total;
} HZSensorValues;

HZSensorValues HZReadSensors(void);
