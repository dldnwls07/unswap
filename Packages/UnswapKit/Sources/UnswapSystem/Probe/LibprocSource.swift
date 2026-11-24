import Darwin
import Foundation
import UnswapCore

public struct LibprocSource: ProcessSource {
    public init() {}

    public func snapshot(argvFor executableNames: Set<String>) async throws -> [ProcessSnapshot] {
        try await snapshot(collectArguments: executableNames.contains)
    }

    public func snapshot(collectArguments: (String) -> Bool) async throws -> [ProcessSnapshot] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        var capacity = Int(estimate) + 32
        var pids: [PID]
        var count: Int32
        while true {
            try Task.checkCancellation()
            pids = [PID](repeating: 0, count: capacity)
            count = pids.withUnsafeMutableBytes {
                proc_listallpids($0.baseAddress, Int32($0.count))
            }
            guard count > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            if count < capacity { break }
            capacity *= 2
        }

        let uid = getuid()
        let argMax = sysconf(_SC_ARG_MAX)
        return try pids.prefix(Int(count)).compactMap { pid in
            try Task.checkCancellation()
            return read(pid, ownedBy: uid, argMax: argMax, collectArguments: collectArguments)
        }
    }

    private func read(
        _ pid: PID, ownedBy uid: uid_t, argMax: Int, collectArguments: (String) -> Bool
    ) -> ProcessSnapshot? {
        guard pid > 0, let info = bsdInfo(pid), info.pbi_uid == uid else { return nil }

        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard path.withUnsafeMutableBytes({ proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }) > 0 else {
            return nil
        }
        let executable = String(decoding: path.prefix { $0 != 0 }, as: Unicode.UTF8.self)
        let name = executable.split(separator: "/").last.map(String.init) ?? executable

        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }

        let arguments = collectArguments(name) ? readArguments(pid, capacity: argMax) : []
        let sockets = SocketInspector.read(pid)
        guard let latest = bsdInfo(pid), latest.pbi_uid == uid,
              latest.pbi_start_tvsec == info.pbi_start_tvsec,
              latest.pbi_start_tvusec == info.pbi_start_tvusec else { return nil }

        return ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec),
            parentPID: PID(bitPattern: latest.pbi_ppid),
            executablePath: executable,
            arguments: arguments,
            cpuTime: .nanoseconds(MachTime.nanoseconds(forTicks: usage.ri_user_time + usage.ri_system_time)),
            diskIOBytes: usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten,
            physFootprint: usage.ri_phys_footprint,
            listeningPorts: sockets.listeningPorts,
            establishedConnections: sockets.establishedConnections,
            inboundConnections: sockets.inboundConnections
        )
    }

    private func bsdInfo(_ pid: PID) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private func readArguments(_ pid: PID, capacity: Int) -> [String] {
        guard capacity > 0 else { return [] }
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var bytes = [UInt8](repeating: 0, count: capacity + MemoryLayout<Int32>.size)
        var size = bytes.count
        let result = bytes.withUnsafeMutableBytes {
            sysctl(&mib, UInt32(mib.count), $0.baseAddress, &size, nil, 0)
        }
        guard result == 0, size <= bytes.count else { return [] }
        bytes.removeLast(bytes.count - size)
        return ProcArgs.parse(bytes) ?? []
    }
}
