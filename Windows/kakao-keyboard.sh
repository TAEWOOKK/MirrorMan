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
