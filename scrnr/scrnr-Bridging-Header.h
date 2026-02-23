// Bridging header: gives Swift access to IOKit graphics struct definitions.
// The private function IOFBGetDisplayModeInformation is bound via dlsym at runtime.
#import <IOKit/graphics/IOGraphicsLib.h>
#import <IOKit/graphics/IOGraphicsTypes.h>
