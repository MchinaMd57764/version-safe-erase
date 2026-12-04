import Foundation
import Darwin

/// 在伪终端（PTY）中运行命令行程序。
/// 目的：nearby_eacs / nearby_basicconfig 要求 stdin 是交互式 tty（isatty 检查 +
/// getpass 读取验证码），普通 Pipe 会被直接拒绝，所以必须给它们一个真 PTY。
final class PTYRunner {
    private var masterFD: Int32 = -1
    private var pid: pid_t = 0
    private var source: DispatchSourceRead?
    private(set) var isRunning = false

    var onOutput: ((String) -> Void)?
    var onExit: ((Int32) -> Void)?

    func run(executable: String, args: [String]) throws {
        var master: Int32 = 0
        var slave: Int32 = 0
        guard openpty(&master, &slave, nil, nil, nil) == 0 else {
            throw NSError(domain: "PTYRunner", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "openpty 失败"])
        }
        masterFD = master

        var fa: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_adddup2(&fa, slave, 0)
        posix_spawn_file_actions_adddup2(&fa, slave, 1)
        posix_spawn_file_actions_adddup2(&fa, slave, 2)
        posix_spawn_file_actions_addclose(&fa, slave)
        posix_spawn_file_actions_addclose(&fa, master)

        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(executable)]
        for a in args { argv.append(strdup(a)) }
        argv.append(nil)

        var pidOut: pid_t = 0
        let rc = posix_spawn(&pidOut, executable, &fa, nil, argv, environ)

        posix_spawn_file_actions_destroy(&fa)
        for p in argv { if let p = p { free(p) } }

        guard rc == 0 else {
            close(master)
            close(slave)
            throw NSError(domain: "PTYRunner", code: Int(rc),
                          userInfo: [NSLocalizedDescriptionKey: "posix_spawn 失败: \(rc)"])
        }

        pid = pidOut
        close(slave)
        isRunning = true
        startReading()
    }

    /// 向 PTY 写入内容（模拟键盘输入）。
    func write(_ text: String) {
        guard masterFD >= 0 else { return }
        var data = Array(text.utf8)
        data.withUnsafeMutableBytes { ptr in
            _ = Darwin.write(masterFD, ptr.baseAddress, ptr.count)
        }
    }

    func terminate() {
        if pid > 0 { kill(pid, SIGTERM) }
    }

    private func startReading() {
        let fd = masterFD
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .userInitiated))
        src.setEventHandler { [weak self] in
            var buf = [UInt8](repeating: 0, count: 4096)
            let n = read(fd, &buf, buf.count)
            if n > 0 {
                let data = Data(bytes: buf, count: n)
                let s = String(data: data, encoding: .utf8) ?? ""
                DispatchQueue.main.async { self?.onOutput?(s) }
            } else if n == 0 || (n < 0 && (errno == EIO || errno == EBADF)) {
                self?.finish()
            }
        }
        source = src
        src.resume()
    }

    private func finish() {
        guard isRunning else { return }
        isRunning = false
        source?.cancel()
        source = nil
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }
        if pid > 0 {
            var status: Int32 = 0
            waitpid(pid, &status, 0)
            let code: Int32 = (status & 0x7f) == 0 ? ((status >> 8) & 0xff) : -1
            pid = 0
            DispatchQueue.main.async { [weak self] in self?.onExit?(code) }
        }
    }
}
