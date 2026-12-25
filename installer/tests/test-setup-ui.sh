#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/setup.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fails=0
check_eq() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == "$want" ]]; then
        printf 'ok   %s\n' "$name"
    else
        printf 'FAIL %s (got: %q, want: %q)\n' "$name" "$got" "$want" >&2
        fails=$((fails + 1))
    fi
}
check_contains() {
    local name="$1" got="$2" want="$3"
    if [[ "$got" == *"$want"* ]]; then
        printf 'ok   %s\n' "$name"
    else
        printf 'FAIL %s (нет: %q)\n---\n%s\n---\n' "$name" "$want" "$got" >&2
        fails=$((fails + 1))
    fi
}
check_not_contains() {
    local name="$1" got="$2" bad="$3"
    if [[ "$got" != *"$bad"* ]]; then
        printf 'ok   %s\n' "$name"
    else
        printf 'FAIL %s (лишнее: %q)\n---\n%s\n---\n' "$name" "$bad" "$got" >&2
        fails=$((fails + 1))
    fi
}

# ── лог: путь, перезапись, fallback, dry-run ───────────────────────────────
old_prefix="${PREFIX:-}"
old_prefix_set="${PREFIX+x}"
old_xdg="${XDG_CACHE_HOME:-}"
old_xdg_set="${XDG_CACHE_HOME+x}"
old_dotlog="${DOTFILES_SETUP_LOG:-}"
old_dotlog_set="${DOTFILES_SETUP_LOG+x}"
unset DOTFILES_SETUP_LOG

PREFIX="$WORK/prefix"
mkdir -p "$PREFIX/tmp"
printf 'old-content\n' > "$PREFIX/tmp/termux-dotfiles-setup.log"
DRY_RUN=0
init_logging
check_eq "termux log path" "$LOG_FILE" "$PREFIX/tmp/termux-dotfiles-setup.log"
check_not_contains "termux log overwritten" "$(cat "$LOG_FILE")" "old-content"
check_contains "termux log header" "$(cat "$LOG_FILE")" "setup.sh:"

unset PREFIX
XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$XDG_CACHE_HOME"
init_logging
check_eq "termux log fallback path" "$LOG_FILE" "$WORK/cache/termux-dotfiles-setup.log"

DRY_RUN=1
init_logging
check_eq "termux dry-run no log" "$LOG_FILE" "/dev/null"
DRY_RUN=0

[[ -n "$old_prefix_set" ]] && PREFIX="$old_prefix" || unset PREFIX
[[ -n "$old_xdg_set" ]] && XDG_CACHE_HOME="$old_xdg" || unset XDG_CACHE_HOME
[[ -n "$old_dotlog_set" ]] && DOTFILES_SETUP_LOG="$old_dotlog" || unset DOTFILES_SETUP_LOG

# ── run_quiet: потоковый прогресс, полный лог, ошибка ──────────────────────
mkdir -p "$WORK/bin"
cat > "$WORK/bin/pkg" <<'MOCK'
#!/usr/bin/env bash
if [[ "${MOCK_PKG_MODE:-ok}" == "fail" ]]; then
    printf 'pkg-fail-out\n'
    printf 'pkg-fail-err\n' >&2
    exit 4
fi
printf 'Get:1 https://example foo 1.0 [10 kB]\n'
printf '(Reading database ... 5 files and directories currently installed.)\n'
printf 'Unpacking foo (1.0) ...\n'
printf 'Setting up foo (1.0) ...\n'
printf 'Setting up bar (2.0) ...\n'
MOCK
chmod +x "$WORK/bin/pkg"

PATH="$WORK/bin:$PATH"
UI_LIVE_TTY=0
UI_TTY=0
NO_TUI=1
LOG_FILE="$WORK/pkg.log"
: > "$LOG_FILE"
out="$(run_quiet "Установка пакетов" pkg install -y foo bar)"
check_contains "termux run_quiet label" "$out" "Установка пакетов"
check_contains "termux run_quiet fetch package" "$out" "пакет foo"
check_contains "termux run_quiet unpacking" "$out" "распаковка"
check_contains "termux run_quiet setup" "$out" "настройка"
check_contains "termux run_quiet done" "$out" "2"
check_not_contains "termux run_quiet no cr" "$out" $'\r'
check_not_contains "termux run_quiet no ansi" "$out" $'\033'
check_contains "termux log raw output" "$(cat "$LOG_FILE")" "Setting up bar (2.0)"
check_contains "termux log command" "$(cat "$LOG_FILE")" "pkg install -y foo bar"

# компактный live-блок: одна-две строки, как в медиа-командах
UI_LIVE_TTY=1
UI_TTY=1
UI_UTF8=1
UI_COLS=80
_UI_STEP_LIVE=1
_UI_STEP_TITLE="Тест"
_UI_STEP_NUM="1/1"
_ui_progress_reset pacman "Установка" 5
_ui_progress_feed 'Total Download Size:   123.45 MiB'
_ui_progress_feed 'Packages (5) a b c d e'
_ui_progress_feed '( 1/5) downloading a-1-1-x86_64'
_ui_progress_feed ' b-2-1-x86_64 50% 2.0MiB/s 00:05 [###-]'
_ui_progress_feed ' a-1-1-x86_64 25% 1.5MiB/s 00:10 [##--]'
_ui_progress_render "Установка пакетов" 0 2>/dev/null
check_eq "termux compact block max 2 lines" "${#_UI_STATUS_BLOCK[@]}" "2"
compact_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux compact block label" "$compact_out" "Установка пакетов"
check_contains "termux compact block active pct" "$compact_out" "a 25%, b 50%"
check_contains "termux compact block package label" "$compact_out" "пакеты a 25%, b 50%"
check_contains "termux compact block speed" "$compact_out" "1.5MiB/s"
check_contains "termux compact block eta" "$compact_out" "осталось 00:10"
check_contains "termux compact block total" "$compact_out" "всего скачать 123.45MiB"

# узкий терминал: название шага укорачивается, но этап, счётчик и пакет видны
UI_COLS=42
_ui_progress_reset apt "Установка пакетов Termux (15)" 5
_ui_progress_feed 'Setting up ffmpeg (1.0) ...'
_UI_STREAM_FRAME=0
_ui_progress_render "Установка пакетов Termux (15)" 12 2>/dev/null
narrow_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
narrow_first="${narrow_out%%$'\n'*}"
check_contains "termux narrow keeps phase" "$narrow_out" "настройка"
check_contains "termux narrow keeps count" "$narrow_out" "1/5"
check_contains "termux narrow keeps package" "$narrow_out" "пакет ffmpeg"
check_eq "termux narrow first line fits" "$(( ${#narrow_first} <= UI_COLS ))" "1"
UI_COLS=80

# apt/pkg: общее число пакетов берётся из сводки apt, а не из числа missing
_ui_progress_reset apt "Установка пакетов" 15
_ui_progress_feed 'Get:1 https://example termux/main aarch64 ffmpeg 8:0.1 [10 MB]'
check_eq "termux apt fetch active" "$(_ui_progress_active_text)" "ffmpeg"
_ui_progress_feed 'Get:1 https://example termux/main aarch64 InRelease [3 kB]'
check_eq "termux apt release keeps active" "$(_ui_progress_active_text)" "ffmpeg"
_ui_progress_feed '0 upgraded, 2 newly installed, 0 to remove and 0 not upgraded.'
_ui_progress_feed 'Setting up libfoo (1.0) ...'
_ui_progress_feed 'Setting up ffmpeg (1.0) ...'
check_eq "termux apt total from summary" "$(_ui_progress_count)" "2/2"
check_eq "termux apt phase setup" "$_UI_P_PHASE" "настройка"
check_eq "termux apt done count" "$_UI_P_DONE" "2"
_ui_progress_feed 'Processing triggers for termux-tools (1.0) ...'
check_eq "termux apt triggers phase" "$_UI_P_PHASE" "завершение"
check_eq "termux apt triggers clear active" "$(_ui_progress_active_text)" ""

# во время обычного шага под заголовком идёт живая строка действия
_UI_STEP_LIVE=1
_UI_STEP_TITLE="Пакеты Termux"
_UI_STEP_NUM="1/5"
_UI_STEP_NOTE=""
_UI_STATUS_SHOWN=0
_ui_step_note "проверяю пакеты: 12/87" 2>/dev/null
check_eq "termux step note max 2 lines" "${#_UI_STATUS_BLOCK[@]}" "2"
note_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux step note title" "$note_out" "Пакеты Termux"
check_contains "termux step note action" "$note_out" "проверяю пакеты: 12/87"
_UI_STEP_LIVE=0

# live-поток затирает заголовок этапа, а не дописывает прогресс рядом
stage_err="$WORK/stage-title.err"
: > "$stage_err"
saved_log="$LOG_FILE"
UI_LIVE_TTY=1
UI_TTY=1
UI_UTF8=1
UI_COLS=80
LOG_FILE=/dev/null
_UI_STATUS_SHOWN=0
_UI_STATUS_BLOCK=("  step-title")
_ui_status_draw_block 2> "$stage_err"
ui_stream_run pacman "Установка" "$WORK/stage.raw" 5 bash -c '
printf " a-1-1-x86_64 25%% 1.0MiB/s 00:10 [##--]\r"
' 2>> "$stage_err" >/dev/null
stage_out="$(cat "$stage_err")"
check_contains "termux stream clears step title before draw" "$stage_out" $'  step-title\r\033[K'
check_eq "termux stream resets status after finish" "$_UI_STATUS_SHOWN" "0"
LOG_FILE="$saved_log"
UI_LIVE_TTY=0
UI_TTY=0
NO_TUI=1

# dry-run не запускает команду
DRY_RUN=1
out="$(run_quiet "Установка пакетов" pkg install -y foo)"
DRY_RUN=0
check_contains "termux run_quiet dry-run" "$out" "[dry]"
check_contains "termux run_quiet dry-run label" "$out" "Установка пакетов"

# ошибка: код возврата, хвост, лог
: > "$LOG_FILE"
set +e
export MOCK_PKG_MODE=fail
fail_out="$(run_quiet "Падение pkg" pkg install -y foo 2>&1)"
fail_rc=$?
unset MOCK_PKG_MODE
set -e
check_eq "termux run_quiet failure code" "$fail_rc" "4"
check_contains "termux run_quiet failure line" "$fail_out" "Падение pkg: код 4"
check_contains "termux run_quiet failure tail" "$fail_out" "pkg-fail-out"
check_contains "termux run_quiet failure log hint" "$fail_out" "полный лог: $LOG_FILE"
check_contains "termux failure raw logged" "$(cat "$LOG_FILE")" "pkg-fail-err"

if (( fails > 0 )); then
    printf '%s checks failed\n' "$fails" >&2
    exit 1
fi
echo "all termux setup UI checks passed"
