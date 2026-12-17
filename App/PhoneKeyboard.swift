import Darwin
import Foundation
import os

/// Controls the Android soft keyboard while the mirroring session has a hardware keyboard.
/// Closing the local pipe lets the device restore its setting even as mirroring disconnects.
final class PhoneKeyboard {
    private let process = Process()
    private let input = Pipe()
    private let heartbeat: Task<Void, Never>
    private let hidden: OSAllocatedUnfairLock<Bool>

    init(adb: URL, device: String, hidden: Bool) throws {
        let policy = OSAllocatedUnfairLock(initialState: hidden)
        self.hidden = policy
        process.executableURL = adb
        process.environment = Bridge.processEnvironment
        process.arguments = ["-s", device, "shell", "-T", Self.watchScript]
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        try process.run()
        heartbeat = Task.detached {
            while !Task.isCancelled {
                let mode = policy.withLock { $0 ? Data([49, 10]) : Data([48, 10]) }
                do { try writer.write(contentsOf: mode) } catch { return }
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
    }

    func setHidden(_ value: Bool) {
        hidden.withLock { $0 = value }
    }

    deinit {
        heartbeat.cancel()
        try? input.fileHandleForWriting.close()
    }

    private static let watchScript = #"""
    user=$(am get-current-user)
    case "$user" in ''|*[!0-9]*) exit 1 ;; esac
    setting=show_ime_with_hard_keyboard
    restore_value=

    restore_keyboard() {
        [ -n "$restore_value" ] || return 0
        current=$(settings --user "$user" get secure "$setting")
        if [ "$current" = 0 ]; then
            if [ "$restore_value" = null ]; then
                settings --user "$user" delete secure "$setting"
            else
                settings --user "$user" put secure "$setting" "$restore_value"
            fi
        fi
        restore_value=
    }

    trap restore_keyboard EXIT
    trap 'exit 0' HUP INT TERM

    # Each heartbeat also carries the current Mac preference.
    while IFS= read -r -t 3 hidden; do
        if [ "$hidden" = "$previous" ]; then continue; fi
        previous=$hidden
        case "$hidden" in
            1)
                original=$(settings --user "$user" get secure "$setting")
                case "$original" in
                    1|null)
                        restore_value=$original
                        settings --user "$user" put secure "$setting" 0
                        ;;
                esac
                ;;
            0) restore_keyboard ;;
        esac
    done
    """#
}
