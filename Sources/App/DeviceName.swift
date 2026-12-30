import Foundation

#if SWIFT_PACKAGE
    import HorizonKit
#endif
#if os(macOS)
    import SystemConfiguration
#else
    import UIKit
#endif

@MainActor
enum LocalDevice {
    #if os(macOS)
        static var computerName: String {
            DeviceLabel.computerName(SCDynamicStoreCopyComputerName(nil, nil) as String?)
                ?? DeviceLabel.computerName(Host.current().localizedName) ?? "Mac"
        }
    #endif
    static var name: String {
        #if os(macOS)
            DeviceLabel.clean(computerName) ?? "Mac"
        #else
            let device = UIDevice.current
            var info = utsname()
            uname(&info)
            let model = withUnsafeBytes(of: &info.machine) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            return DeviceLabel.mobile(
                systemName: device.name, family: device.userInterfaceIdiom == .pad ? "iPad" : "iPhone",
                machine: model)
        #endif
    }
}
