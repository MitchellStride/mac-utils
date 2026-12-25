#ifndef PULSEBAR_USB_TRANSPORT_H
#define PULSEBAR_USB_TRANSPORT_H

#include <stdint.h>

// Send one synchronous vendor request to the selected Dot. Returns an IOReturn
// (zero on success) and the number of bytes transferred, including short reads.
int32_t PBTransfer(uint64_t registryID, uint8_t requestType, uint8_t request,
                   uint16_t value, uint16_t index, void *bytes, uint16_t length,
                   uint16_t *actual);

#endif
