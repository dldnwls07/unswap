import Darwin

enum SocketInspector {
    static func read(_ pid: pid_t) -> (listeningPorts: [UInt16], establishedConnections: Int) {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return ([], 0) }

        var capacity = Int(size) / stride + 16
        var fds: [proc_fdinfo]
        var count: Int
        while true {
            fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
            let sizeRead = fds.withUnsafeMutableBytes {
                proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
            }
            guard sizeRead > 0 else { return ([], 0) }
            count = Int(sizeRead) / stride
            if count < capacity { break }
            capacity *= 2
        }

        var ports: Set<UInt16> = []
        var established = 0
        let socketSize = Int32(MemoryLayout<socket_fdinfo>.size)
        for fd in fds.prefix(count) where fd.proc_fdtype == PROX_FDTYPE_SOCKET {
            var socket = socket_fdinfo()
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &socket, socketSize) == socketSize,
                  socket.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = socket.psi.soi_proto.pri_tcp
            switch tcp.tcpsi_state {
            case TSI_S_LISTEN:
                ports.insert(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
            case TSI_S_ESTABLISHED:
                established += 1
            default:
                break
            }
        }
        return (ports.sorted(), established)
    }
}
