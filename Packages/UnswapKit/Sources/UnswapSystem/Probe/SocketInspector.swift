import Darwin

enum SocketInspector {
    private static let maxFDBytes = 1_048_576

    typealias Socket = (state: Int32, localPort: UInt16)

    struct Counts {
        let listeningPorts: [UInt16]
        let establishedConnections: Int
        let inboundConnections: Int
    }

    /// nil when the descriptor list cannot be read; that is not the same as "no sockets".
    static func read(_ pid: pid_t) -> Counts? {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let maxFDCapacity = Self.maxFDBytes / stride
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return nil }

        let initial = Int(size) / stride + 16
        guard initial > 0, initial <= maxFDCapacity else { return nil }
        var capacity = initial
        var fds: [proc_fdinfo]
        var count: Int
        while true {
            fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
            let sizeRead = fds.withUnsafeMutableBytes {
                proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
            }
            guard sizeRead > 0 else { return nil }
            count = Int(sizeRead) / stride
            if count < capacity { break }
            guard capacity < maxFDCapacity else { return nil }
            capacity = min(capacity * 2, maxFDCapacity)
        }

        var sockets: [Socket] = []
        let socketSize = Int32(MemoryLayout<socket_fdinfo>.size)
        for descriptor in fds.prefix(count) where descriptor.proc_fdtype == PROX_FDTYPE_SOCKET {
            var socket = socket_fdinfo()
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &socket, socketSize) == socketSize,
                  socket.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = socket.psi.soi_proto.pri_tcp
            let localPort = UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))
            sockets.append((tcp.tcpsi_state, localPort))
        }
        return classify(sockets)
    }

    static func classify(_ sockets: [Socket]) -> Counts {
        let ports = Set(sockets.lazy.filter { $0.state == TSI_S_LISTEN }.map(\.localPort))
        var established = 0
        var inbound = 0
        for socket in sockets where socket.state == TSI_S_ESTABLISHED {
            established += 1
            if ports.contains(socket.localPort) { inbound += 1 }
        }
        return Counts(listeningPorts: ports.sorted(), establishedConnections: established, inboundConnections: inbound)
    }
}
