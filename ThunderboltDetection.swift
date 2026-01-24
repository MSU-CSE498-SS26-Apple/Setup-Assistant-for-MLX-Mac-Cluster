import IOKit
import Foundation


func NumThunderboltConnectedDevices() -> Int{

    //get only devices connected via Thunderbolt
    let thunderboltDevices = IOServiceMatching("IOThunderboltXDomainLink")
    
    //initalize iterator
    var iterator: io_iterator_t = 0
    
    //initalize connected devices to 0
    var numConnected = 0;
    
    //attempt to create the iterator
    let success = IOServiceGetMatchingServices(kIOMainPortDefault, thunderboltDevices, &iterator)
    
    //check for errors
    guard success == KERN_SUCCESS else{
        return -1
    }
    
    
    while true {
        
        //iterate through each Thunderbolt connection
        let service = IOIteratorNext(iterator)
        
        //Exit the loop if there are no services left
        if service == 0 {
            break
        }
        
        // Get Device Name property from IOThunderboltXDomainLink
        let cfDeviceName = IORegistryEntryCreateCFProperty(service, "Device Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        
        // Cast cf data type to String
        let name = (cfDeviceName as? String) ?? "(no name)"
        print("USB device detected:", name)

        numConnected += 1
        IOObjectRelease(service) //Release memory
    }

    
    //Release iterator memory
    IOObjectRelease(iterator)
    
    return numConnected
}

let devices = NumThunderboltConnectedDevices()

print("Connected Devices via Thunderbolt: \(devices)")
