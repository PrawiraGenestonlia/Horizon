#include "LocalSensors.h"
#include <IOKit/IOKitLib.h>
#include <math.h>
#include <string.h>

// AppleSMC user-client layout. Restrict access to key metadata and reads.
// Key names and encodings differ across Macs. NAN means unavailable.
typedef struct {
    uint32_t key;
    uint8_t version[6];
    uint16_t padding;
    uint32_t limits[4];
    uint32_t length, type;
    uint8_t attributes, reserved[3];
    uint8_t result, status, command, pad;
    uint32_t index;
    uint8_t bytes[32];
} Record;
_Static_assert(sizeof(Record) == 80, "Unexpected IOKit interface");

static uint32_t code(const char *s) {
    return ((uint32_t)s[0] << 24) | ((uint32_t)s[1] << 16) | ((uint32_t)s[2] << 8) | (uint8_t)s[3];
}

static int query(io_connect_t port, const Record *in, Record *out) {
    size_t length = sizeof(*out);
    if (in->command != 9 && in->command != 5) return 0;
    return IOConnectCallStructMethod(port, 2, in, sizeof(*in), out, &length) == KERN_SUCCESS
        && length == sizeof(*out) && out->result == 0;
}

static double sensor(io_connect_t port, const char *key, double min, double max) {
    Record request = {.key = code(key), .command = 9}, meta = {0}, value = {0};
    if (!query(port, &request, &meta) || (meta.length != 2 && meta.length != 4)) return NAN;
    request.command = 5;
    request.length = meta.length;
    if (!query(port, &request, &value)) return NAN;
    double number = NAN;
    if (meta.type == code("flt ") && meta.length == 4) {
        float x;
        memcpy(&x, value.bytes, sizeof(x));
        number = x;
    } else if (meta.length == 2) {
        uint16_t n = (uint16_t)value.bytes[0] << 8 | value.bytes[1];
        if (meta.type == code("fpe2")) number = n / 4.0;
        if (meta.type == code("sp78")) number = (int16_t)n / 256.0;
        if (meta.type == code("ui16")) number = n;
    }
    return isfinite(number) && number >= min && number <= max ? number : NAN;
}

static double temp(io_connect_t port, const char **keys) {
    double peak = NAN;
    for (; *keys; keys++) peak = fmax(peak, sensor(port, *keys, 1, 125));
    return peak;
}
#define TEMPS(...) temp(port, (const char *[]){__VA_ARGS__, NULL})

HZSensorValues HZReadSensors(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    io_connect_t port = IO_OBJECT_NULL;
    HZSensorValues v;
    memset(&v, 0xff, sizeof(v));
    if (!service) return v;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, &port);
    IOObjectRelease(service);
    if (result != KERN_SUCCESS) return v;
    v.cpu = TEMPS("Tp00","Tp01","Tp04","Tp05","Tp08","Tp09","Tp0C","Tp0D","Tp0G","Tp0K","Tp0O","Tp0R","Tp0U","Tp0X","Tp0a","Tp0d","Tp0g","Tp0j","Tp0m","Tp0p","Tp0u","Tp0y","Te05","Te0L","TC0P");
    v.gpu = TEMPS("Tg00","Tg01","Tg04","Tg05","Tg08","Tg0A","Tg0C","Tg0D","Tg0G","Tg0H","Tg0L","Tg0P","Tg0T","TG0P");
    v.battery = TEMPS("TB0T","TB1T","TB2T","TB3T");
    v.ssd = TEMPS("TH0x","TH0a","TH0b","TH0c","TH0A","TH0B");
    v.palm = TEMPS("Ts0P","Ts1P");
    v.wifi = TEMPS("TW0P");
    v.fan1 = sensor(port, "F0Ac", 0, 16000);
    v.fan2 = sensor(port, "F1Ac", 0, 16000);
    v.max1 = sensor(port, "F0Mx", 100, 16000);
    v.max2 = sensor(port, "F1Mx", 100, 16000);
    v.adapter = sensor(port, "PDTR", 0, 150);
    v.total = sensor(port, "PSTR", 0.1, 1500);
    IOServiceClose(port);
    return v;
}
