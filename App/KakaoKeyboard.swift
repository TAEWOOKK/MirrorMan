import Darwin
import Foundation

/// Temporarily suppresses the Android soft keyboard while KakaoTalk is in front.
/// Closing the local pipe lets the device restore its setting even as mirroring disconnects.
final class KakaoKeyboard {
    private let process = Process()
    private let input = Pipe()
    private let heartbeat: Task<Void, Never>

    init(adb: URL, device: String) throws {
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
            let tick = Data([10])
            while !Task.isCancelled {
                do { try writer.write(contentsOf: tick) } catch { return }
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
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

    # EOF or a missing heartbeat also restores the setting after a dropped session.
    while IFS= read -r -t 3 keep_open; do
        foreground=$(dumpsys activity activities 2>/dev/null |
            grep -m 1 'topResumedActivity=')
        if [ -z "$foreground" ]; then
            foreground=$(dumpsys activity activities 2>/dev/null | grep 'mResumedActivity:')
        fi
        case "$foreground" in
            *' com.kakao.talk/'*)
                unlocked=$(dumpsys trust 2>/dev/null | grep -m 1 '(current):')
                case "$unlocked" in
                    *'deviceLocked=0'*)
                        if [ -z "$restore_value" ]; then
                            original=$(settings --user "$user" get secure "$setting")
                            case "$original" in
                                1|null)
                                    restore_value=$original
                                    settings --user "$user" put secure "$setting" 0
                                    ;;
                            esac
                        fi
                        ;;
                    *) restore_keyboard ;;
                esac
                ;;
            *) restore_keyboard ;;
        esac
    done
    """#
}
