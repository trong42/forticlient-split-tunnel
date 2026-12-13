import Darwin
import Foundation

struct InterfaceBytes: Sendable, Equatable {
    var rx: UInt64
    var tx: UInt64
}

enum NetTraffic {
    /// 透過 getifaddrs 讀取指定網路介面目前的累計收發位元組數（免 root）。
    static func bytes(for interfaceName: String) -> InterfaceBytes? {
        guard !interfaceName.isEmpty else { return nil }
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let addr = current.pointee
            if let namePtr = addr.ifa_name,
               String(cString: namePtr) == interfaceName,
               let ifaAddr = addr.ifa_addr,
               ifaAddr.pointee.sa_family == UInt8(AF_LINK),
               let dataPtr = addr.ifa_data {
                let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                return InterfaceBytes(rx: UInt64(data.ifi_ibytes), tx: UInt64(data.ifi_obytes))
            }
            ptr = addr.ifa_next
        }
        return nil
    }

    static func delta(previous: InterfaceBytes?, current: InterfaceBytes?) -> InterfaceBytes {
        guard let previous, let current else { return InterfaceBytes(rx: 0, tx: 0) }
        let rx = current.rx >= previous.rx ? current.rx - previous.rx : 0
        let tx = current.tx >= previous.tx ? current.tx - previous.tx : 0
        return InterfaceBytes(rx: rx, tx: tx)
    }
}
