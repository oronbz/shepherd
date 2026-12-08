import Foundation

nonisolated enum LocalProcesses {
    struct Process {
        let pid: pid_t
        let parent: pid_t
        let name: String
        let tty: String?
        let startedAt: TimeInterval
    }

    static func parentTable(_ processes: [Process]) -> [pid_t: pid_t] {
        Dictionary(processes.map { ($0.pid, $0.parent) }, uniquingKeysWith: { first, _ in first })
    }

    static func ancestors(of pid: pid_t, parents: [pid_t: pid_t]) -> [pid_t] {
        var chain: [pid_t] = []
        var current = pid
        while let parent = parents[current], parent > 1, chain.count < 64 {
            chain.append(parent)
            current = parent
        }
        return chain
    }

    static func bundleID(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        var url = URL(fileURLWithPath: path)
        while url.pathComponents.count > 1 {
            if url.pathExtension == "app" { return Bundle(url: url)?.bundleIdentifier }
            url.deleteLastPathComponent()
        }
        return nil
    }

    static func all() -> [Process] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = buffer.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &buffer, &size, nil, 0) == 0 else { return [] }
        let count = size / MemoryLayout<kinfo_proc>.stride
        return buffer.prefix(count).map { info in
            let name = withUnsafeBytes(of: info.kp_proc.p_comm) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            let device = info.kp_eproc.e_tdev
            let tty = device == dev_t(bitPattern: UInt32.max) ? nil : devname(device, mode_t(S_IFCHR)).map { "/dev/" + String(cString: $0) }
            let started = info.kp_proc.p_starttime
            return Process(
                pid: info.kp_proc.p_pid, parent: info.kp_eproc.e_ppid, name: name, tty: tty,
                startedAt: TimeInterval(started.tv_sec) + TimeInterval(started.tv_usec) / 1_000_000
            )
        }
    }
}
