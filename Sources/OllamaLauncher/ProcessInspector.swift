import Darwin
import Foundation

/// Enough about a process to tell it apart from a later one that got the same PID.
struct ProcessIdentity: Codable, Equatable {
    let pid: Int32
    let name: String
    /// When the process started, in microseconds since 1970.
    let startTime: UInt64
}

enum ProcessInspector {
    /// The identity of the running process with this PID, or `nil` if there is none
    /// or it can't be read.
    static func identity(of pid: Int32) -> ProcessIdentity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }

        let name = withUnsafeBytes(of: info.pbi_comm) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        let startTime = UInt64(info.pbi_start_tvsec) * 1_000_000 + UInt64(info.pbi_start_tvusec)

        return ProcessIdentity(pid: pid, name: name, startTime: startTime)
    }
}
