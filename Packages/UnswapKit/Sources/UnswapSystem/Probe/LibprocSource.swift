import Darwin
import Foundation
import UnswapCore

public struct LibprocSource: ProcessSource {
    private static let maxPIDCapacity = 1_048_576

    public init() {}

    public func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        try await snapshot(collectArguments: selector.matches)
    }

    public func snapshot(collectArguments: (String) -> Bool) async throws -> [ProcessSnapshot] {
        try await snapshot(collectArguments: collectArguments, collectSockets: collectArguments)
    }

    func snapshot(
        collectArguments: (String) -> Bool,
        collectSockets: (String) -> Bool
    ) async throws -> [ProcessSnapshot] {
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
        let context = ScanContext(uid: uid, argMax: argMax)
        var buffers = ScanBuffers(
            path: [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN)),
            args: []
        )
        return try pids.prefix(count).compactMap { pid in
            try Task.checkCancellation()
            return read(
                pid,
                context: context,
                buffers: &buffers,
                collectArguments: collectArguments,
                collectSockets: collectSockets
            )
        }
    }

    private struct ScanContext {
        let uid: uid_t
        let argMax: Int
    }

    private struct ScanBuffers {
        var path: [UInt8]
        var args: [UInt8]
    }

    private func read(
        _ pid: PID,
        context: ScanContext,
        buffers: inout ScanBuffers,
        collectArguments: (String) -> Bool,
        collectSockets: (String) -> Bool
    ) -> ProcessSnapshot? {
        guard pid > 0, let info = bsdInfo(pid), info.pbi_uid == context.uid else { return nil }

        let pathLen = buffers.path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard pathLen > 0 else { return nil }
        let executable = String(decoding: buffers.path.prefix(Int(pathLen)).prefix { $0 != 0 }, as: Unicode.UTF8.self)
        let name = executable.split(separator: "/").last.map(String.init) ?? executable

        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }

        let needArguments = collectArguments(name)
        let needSockets = collectSockets(name)
        let arguments = needArguments ? readArguments(pid, capacity: context.argMax, buffer: &buffers.args) : []
        let workingDirectory = needArguments ? readWorkingDirectory(pid) : nil
        let sockets = needSockets ? SocketInspector.read(pid) : nil
        let session = getsid(pid)
        guard let latest = bsdInfo(pid), latest.pbi_uid == context.uid,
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
            socketsUnreadable: needSockets ? (sockets == nil) : true,
            mayBeService: Self.mayBeService(
                pid: pid, group: PID(bitPattern: latest.pbi_pgid), session: session)
        )
    }

    /// What launchd starts leads its own process group, in launchd's session or its own. A server a shell or app
    /// launched keeps that launcher's session, or (as a plain child) its group, after the launcher exits.
    /// Missed on purpose: a server detached with setsid, or given its own group by an app in launchd's session.
    static func mayBeService(pid: PID, group: PID, session: PID) -> Bool {
        group == pid && (session == pid || session <= 1)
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
    private func readArguments(_ pid: PID, capacity: Int, buffer: inout [UInt8]) -> [String]? {
        guard capacity > 0 else { return nil }
        let needed = capacity + MemoryLayout<Int32>.size
        if buffer.count < needed {
            buffer = [UInt8](repeating: 0, count: needed)
        }
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = needed
        let result = buffer.withUnsafeMutableBytes {
            sysctl(&mib, UInt32(mib.count), $0.baseAddress, &size, nil, 0)
        }
        guard result == 0, size <= needed else { return nil }
        return ProcArgs.parse(buffer[..<size])
    }
}
