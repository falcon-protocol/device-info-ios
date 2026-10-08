// Darwin, Mach and Apple-only Foundation API the library uses, with their Apple signatures;
// compiled into the library module for typechecking on Linux only.
import Foundation

typealias integer_t = Int32
typealias natural_t = UInt32
typealias mach_msg_type_number_t = natural_t
typealias mach_port_t = UInt32
typealias host_t = mach_port_t
typealias host_flavor_t = integer_t
typealias kern_return_t = Int32
typealias vm_size_t = UInt

struct vm_statistics64 {
    var free_count: natural_t = 0
    var active_count: natural_t = 0
    var inactive_count: natural_t = 0
    var wire_count: natural_t = 0
    var zero_fill_count: UInt64 = 0
    var speculative_count: natural_t = 0
    var purgeable_count: natural_t = 0
    init() {}
}
typealias vm_statistics64_data_t = vm_statistics64

let HOST_VM_INFO64: Int32 = 4
let KERN_SUCCESS: Int32 = 0

func mach_host_self() -> mach_port_t { 0 }
func host_statistics64(
    _ host_priv: host_t, _ flavor: host_flavor_t, _ host_info64_out: UnsafeMutablePointer<integer_t>!,
    _ host_info64_outCnt: UnsafeMutablePointer<mach_msg_type_number_t>!
) -> kern_return_t { 0 }
func host_page_size(_ host: host_t, _ out_page_size: UnsafeMutablePointer<vm_size_t>!) -> kern_return_t { 0 }
func sysctlbyname(
    _ name: UnsafePointer<CChar>!, _ oldp: UnsafeMutableRawPointer!, _ oldlenp: UnsafeMutablePointer<Int>!,
    _ newp: UnsafeMutableRawPointer!, _ newlen: Int
) -> Int32 { 0 }

extension ProcessInfo {
    var isLowPowerModeEnabled: Bool { false }
    var isMacCatalystApp: Bool { false }
    var isiOSAppOnMac: Bool { false }
}
