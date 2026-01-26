//
//  USBDetectionNotification.swift
//
//  Created by Marco Antonio de Oliveira Batista on 1/24/26.
//  This script is a modication of ThunderboltDetection.swift
//  Subscribes to detect for new IOService node creation
//  TODO: It is still a bit faulty. Figure out why it does not detect it sometimes

import Foundation
import IOKit
import IOKit.usb

func usbDeviceAddedCallback(
    _ reference: UnsafeMutableRawPointer?,
    _ iterator: io_iterator_t
) {
    while true {
        let service = IOIteratorNext(iterator)
        
        // Calls release even if break is called
        defer { IOObjectRelease(service) }
        
        if service == 0 {
            break
        }

        // Get node properties
        let cfDeviceName = IORegistryEntryCreateCFProperty(
            service,
            "Device Name" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
        
        let cfVendorName = IORegistryEntryCreateCFProperty(
            service,
            "Vendor Name" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
        
        if cfDeviceName == nil && cfVendorName == nil{
            print("USB device detected: still being loaded at notification")
            return
        }
        
        let deviceName = (cfDeviceName as? String) ?? "(no name)"
        let vendorName = (cfVendorName as? String) ?? "(no vendor)"
        
        
        print("USB device detected:", deviceName, vendorName)
    }
}



// Creates and returns a notification object for receiving IOKit notifications of new devices or state changes. (https://developer.apple.com/documentation/iokit/1514480-ionotificationportcreate)
// kIOMainPortDefault means use the default main IOKit communcation port
guard let notifyPort = IONotificationPortCreate(kIOMainPortDefault) else {
    fatalError("IONotificationPortCreate returned nil")
}

// Returns a CFRunLoopSource to be used to listen for notifications. (https://developer.apple.com/documentation/iokit/1514599-ionotificationportgetrunloopsour)
// .takeUnretainedValue() gets the object without taking ownership (https://developer.apple.com/documentation/swift/unmanaged/takeunretainedvalue())
let runLoopSource = IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue()

// Adds a CFRunLoopSource object to a run loop mode. (https://developer.apple.com/documentation/corefoundation/cfrunloopaddsource(_:_:_:))
CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .defaultMode)

//get only devices connected via Thunderbolt
let matching = IOServiceMatching("IOThunderboltXDomainLink")

//initalize iterator
var iterator: io_iterator_t = 0

//attempt to create the iterator
let kr = IOServiceAddMatchingNotification(notifyPort, kIOFirstMatchNotification, matching, usbDeviceAddedCallback, nil, &iterator)

//check for errors
if kr != KERN_SUCCESS {
    exit(EXIT_FAILURE)
}

// You need to empty the iterator to before it returns something again. (https://stackoverflow.com/questions/5612007/problems-receiving-notifications-from-iokit-corefoundation-for-plugged-devices)
usbDeviceAddedCallback(nil, iterator)

// This makes it so the callbacks can still be run after everything has been run once.
RunLoop.current.run()
