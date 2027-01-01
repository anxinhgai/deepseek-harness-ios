import Foundation

/// A heuristic, deny-by-default-for-system-paths guard for shell commands that
/// the agent sends to the iSH guest. The guest is a full Alpine root, so an
/// accidental (or injected) `rm -rf /` style command could destroy the guest
/// filesystem and wedge the app. The guard never tries to prove an arbitrary
/// script benign; it blocks clear system-destruction patterns and flags
/// suspicious ones so the approval prompt can name the boundary.
enum ISHSystemGuard {
    enum Verdict: Sendable, Equatable {
        /// Nothing suspicious: let the normal risk/approval flow decide.
        case allowed
        /// Suspicious but possibly legitimate: run only behind an explicit,
        /// scoped approval that names the guard.
        case flagged(reason: String)
        /// Clear attempt to destroy or take over the guest system: refuse.
        case denied(reason: String)
    }

    /// Guest paths the agent is allowed to modify freely.
    private static let writablePrefixes = ["/workspace", "/tmp", "/root", "/home"]

    private static let deniedCommands: Set<String> = [
        "mkfs", "mkfs.ext4", "mkfs.vfat", "fdisk", "sfdisk", "parted",
        "shutdown", "poweroff", "halt", "reboot", "init",
        "kexec", "mke2fs"
    ]

    static func evaluate(_ rawCommand: String) -> Verdict {
        let command = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return .allowed }
        let lower = command.lowercased()

        // Fork bomb and obvious pipe-into-self bombs.
        if lower.contains(":|:&") || lower.contains(":|:&};:") {
            return .denied(reason: "phát hiện mẫu fork bomb")
        }

        let tokens = lower.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        guard let first = tokens.first else { return .allowed }
        let baseCommand = first.split(separator: "/").last.map(String.init) ?? first

        // Writing raw blocks to devices destroys the guest.
        if baseCommand == "dd" || lower.contains(" dd ") {
            if lower.contains("of=/dev/") {
                return .denied(reason: "dd ghi trực tiếp vào thiết bị /dev")
            }
        }
        if lower.contains("> /dev/sda") || lower.contains("> /dev/mmcblk") || lower.contains("of=/dev/mmcblk") {
            return .denied(reason: "ghi trực tiếp vào thiết bị lưu trữ")
        }
        // Any shell redirection into /dev/* (e.g. cat x > /dev/kmem) is a raw
        // device write; the guest has no business doing that.
        if lower.contains("> /dev/") || lower.contains(">> /dev/") {
            return .denied(reason: "ghi trực tiếp vào thiết bị /dev")
        }

        if deniedCommands.contains(baseCommand) {
            return .denied(reason: "lệnh \(baseCommand) có thể phá hoặc khởi động lại hệ thống khách")
        }

        // Killing PID 1 takes down the guest init and wedges the app.
        if baseCommand == "kill" || baseCommand == "killall" {
            let joined = tokens.joined(separator: " ")
            if baseCommand == "kill", tokens.contains("1") || joined.contains(" -9 1") || joined.hasSuffix(" 1") {
                return .denied(reason: "kill tiến trình 1 (init) của khách sẽ treo iSH")
            }
            if baseCommand == "killall", tokens.contains("init") || tokens.contains("-1") {
                return .denied(reason: "killall init sẽ treo iSH")
            }
        }

        // Recursive permission/owner changes on absolute system roots.
        if Set(["chmod", "chown", "chattr"]).contains(baseCommand) {
            let recursive = tokens.contains("-r") || tokens.contains("--recursive")
            let targets = tokens.dropFirst().filter { $0.hasPrefix("/") && !$0.hasPrefix("//") }
            if recursive {
                for target in targets {
                    if !writablePrefixes.contains(where: { target == $0 || target.hasPrefix($0 + "/") }) {
                        return .denied(reason: "\(baseCommand) -R trên đường dẫn hệ thống \(target)")
                    }
                }
            }
        }

        // rm is the classic guest-killer. Allow it inside writable areas and
        // with relative paths (cwd is /workspace); deny absolute system paths.
        if baseCommand == "rm" {
            let recursive = tokens.contains("-r") || tokens.contains("-f") || tokens.contains("-rf") || tokens.contains("-fr")
            let targets = tokens.dropFirst().filter { !$0.hasPrefix("-") }
            for target in targets {
                if target.hasPrefix("/") && !target.hasPrefix("//") {
                    let allowed = writablePrefixes.contains { target == $0 || target.hasPrefix($0 + "/") }
                    if !allowed {
                        if recursive || target == "/" || target == "/bin" || target == "/sbin" || target == "/usr"
                            || target == "/etc" || target == "/lib" || target == "/lib64" || target == "/var"
                            || target == "/dev" || target == "/boot" || target == "/proc" || target == "/sys" {
                            return .denied(reason: "rm đệ quy/ghi đè lên đường dẫn hệ thống \(target)")
                        }
                        return .flagged(reason: "rm trên đường dẫn tuyệt đối \(target) ngoài vùng cho phép")
                    }
                }
            }
        }

        // Overwriting guest system config in bulk.
        if lower.contains("> /etc/") || lower.contains(">> /etc/") {
            return .flagged(reason: "ghi đè cấu hình trong /etc của khách")
        }

        // Removing Alpine base packages can brick the rootfs the app depends on.
        if baseCommand == "apk" {
            let joined = tokens.joined(separator: " ")
            if joined.contains(" apk del ") || joined.hasPrefix("apk del ") {
                let protectedPackages: Set<String> = [
                    "alpine-base", "alpine-baselayout", "busybox", "musl", "sh", "binutils"
                ]
                let removed = tokens.dropFirst(2).filter { !$0.hasPrefix("-") && !protectedPackages.isDisjoint(with: [$0]) }
                if !removed.isEmpty {
                    return .denied(reason: "apk del gói nền tảng \(removed.joined(separator: ", ")) có thể làm hỏng rootfs")
                }
            }
        }

        return .allowed
    }
}
