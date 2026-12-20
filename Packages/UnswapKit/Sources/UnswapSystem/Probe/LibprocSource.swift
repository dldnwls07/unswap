import Darwin
import Foundation
import UnswapCore

public struct LibprocSource: ProcessSource {
    private static let maxPIDCapacity = 1_048_576

    public init() {}

    public func snapshot(argvFor executableNames: Set<String>) async throws -> [ProcessSnapshot] {
        try await snapshot(collectArguments: executableNames.contains)
    }

    public func snapshot(collectArguments: (String) -> Bool) async throws -> [ProcessSnapshot] {
        let uid = getuid()
        let pidSize = MemoryLayout<PID>.stride
        // Filter at the kernel boundary so we only inspect current-UID processes and avoid EPERM scans.
        let estimateBytes = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
        guard estimateBytes >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        var capacity = max(estimateBytes > 0 ? Int(estimateBytes) / pidSize + 32 : 128, 128)
        var pids: [PID]
        var count: Int
        while true {
            try Task.checkCancellation()
            pids = [PID](repeating: 0, count: capacity)
            let bytesRead = pids.withUnsafeMutableBytes {
                proc_listpids(UInt32(PROC_UID_ONLY), uid, $0.baseAddress, Int32($0.count))
            }
            guard bytesRead >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            count = Int(bytesRead) / pidSize
            if count < capacity { break }
            guard capacity < Self.maxPIDCapacity else { throw POSIXError(.ENOMEM) }
            capacity = min(capacity * 2, Self.maxPIDCapacity)
        }

        let argMax = sysconf(_SC_ARG_MAX)
        return try pids.prefix(count).compactMap { pid in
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

        let needContext = collectArguments(name)
        let arguments = needContext ? readArguments(pid, capacity: argMax) : []
        let workingDirectory = needContext ? readWorkingDirectory(pid) : nil
        let sockets = SocketInspector.read(pid)
        guard let latest = bsdInfo(pid), latest.pbi_uid == uid,
              latest.pbi_start_tvsec == info.pbi_start_tvsec,
              latest.pbi_start_tvusec == info.pbi_start_tvusec else { return nil }

        return ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec),
            parentPID: PID(bitPattern: latest.pbi_ppid),
            executablePath: executable,
            arguments: arguments ?? [],
            cpuTime: .nanoseconds(MachTime.nanoseconds(forTicks: usage.ri_user_time + usage.ri_system_time)),
            diskIOBytes: usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten,
            physFootprint: usage.ri_phys_footprint,
            listeningPorts: sockets?.listeningPorts ?? [],
            establishedConnections: sockets?.establishedConnections ?? 0,
            inboundConnections: sockets?.inboundConnections ?? 0,
            workingDirectory: workingDirectory,
            argumentsUnreadable: arguments == nil,
            socketsUnreadable: sockets == nil
        )
    }

    private func bsdInfo(_ pid: PID) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private func readWorkingDirectory(_ pid: PID) -> String? {
        var vnodeInfo = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnodeInfo, size) == size else {
            return nil
        }
        let path = withUnsafeBytes(of: vnodeInfo.pvi_cdir.vip_path) { raw in
            String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8)
        }
        return path?.isEmpty == false ? path : nil
    }

    /// nil when argv cannot be read or parsed; that is not the same as "no arguments".
    private func readArguments(_ pid: PID, capacity: Int) -> [String]? {
        guard capacity > 0 else { return nil }
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var bytes = [UInt8](repeating: 0, count: capacity + MemoryLayout<Int32>.size)
        var size = bytes.count
        let result = bytes.withUnsafeMutableBytes {
            sysctl(&mib, UInt32(mib.count), $0.baseAddress, &size, nil, 0)
        }
        guard result == 0, size <= bytes.count else { return nil }
        bytes.removeLast(bytes.count - size)
        return ProcArgs.parse(bytes)
    }
}
