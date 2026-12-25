#include "USBTransport.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>

static bool matchesNumber(CFDictionaryRef properties, CFStringRef key, int expected) {
    CFNumberRef number = CFDictionaryGetValue(properties, key);
    int value;
    return number && CFGetTypeID(number) == CFNumberGetTypeID() &&
           CFNumberGetValue(number, kCFNumberIntType, &value) && value == expected;
}

static bool isDot(io_service_t service) {
    if (!IOObjectConformsTo(service, "IOUSBHostDevice") &&
        !IOObjectConformsTo(service, "IOUSBDevice")) return false;

    CFMutableDictionaryRef properties = NULL;
    if (IORegistryEntryCreateCFProperties(service, &properties, NULL, 0) != KERN_SUCCESS ||
        !properties) return false;
    CFStringRef name = CFDictionaryGetValue(properties, CFSTR("USB Product Name"));
    if (!name) name = CFDictionaryGetValue(properties, CFSTR("kUSBProductString"));
    bool matches = name && CFEqual(name, CFSTR("SidePulseDot")) &&
                   matchesNumber(properties, CFSTR("idVendor"), 0x1a86) &&
                   matchesNumber(properties, CFSTR("idProduct"), 0xfe10);
    CFRelease(properties);
    return matches;
}

int32_t PBTransfer(uint64_t registryID, uint8_t requestType, uint8_t request,
                   uint16_t value, uint16_t index, void *bytes, uint16_t length,
                   uint16_t *actual) {
    if (!actual) return kIOReturnBadArgument;
    *actual = 0;
    if (!registryID || (length && !bytes) ||
        (requestType != 0x40 && requestType != 0xc0)) return kIOReturnBadArgument;

    // Never fall back to the first attached device if the chosen Dot disconnects.
    CFMutableDictionaryRef match = IORegistryEntryIDMatching(registryID);
    if (!match) return kIOReturnNoMemory;
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, match);
    if (!service) return kIOReturnNoDevice;
    if (!isDot(service)) {
        IOObjectRelease(service);
        return kIOReturnNoDevice;
    }

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOReturn result = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                                       kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (result != kIOReturnSuccess) return result;
    if (!plugin) return kIOReturnUnsupported;

    IOUSBDeviceInterface500 **device = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID500),
                                           (LPVOID *)&device);
    (*plugin)->Release(plugin);
    if (hr != S_OK || !device) return kIOReturnUnsupported;

    // Endpoint zero accepts vendor requests without taking exclusive ownership
    // of the device or disturbing the macOS storage driver.
    IOUSBDevRequestTO transfer = {
        .bmRequestType = requestType, .bRequest = request,
        .wValue = value, .wIndex = index, .wLength = length, .pData = bytes,
        .noDataTimeout = 1200, .completionTimeout = 1200
    };
    result = (*device)->DeviceRequestTO(device, &transfer);
    (*device)->Release(device);
    if (result != kIOReturnSuccess) return result;
    if (transfer.wLenDone > length) return kIOReturnOverrun;
    *actual = (uint16_t)transfer.wLenDone;
    return kIOReturnSuccess;
}
