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

# ── hushlogin: по умолчанию создаётся пустой файл ──────────────────────────
saved_home="$HOME"
saved_live="$UI_LIVE_TTY"
saved_tty="$UI_TTY"
saved_verbose="$VERBOSE"
UI_LIVE_TTY=0
UI_TTY=0
NO_TUI=1
VERBOSE=0
LOG_FILE=/dev/null
TOTAL_STEPS=1

HOME="$WORK/hush-home"
mkdir -p "$HOME"
ensure_hushlogin >/dev/null 2>&1
check_eq "termux hushlogin created" "$([[ -f "$HOME/.hushlogin" ]] && echo 1 || echo 0)" "1"
check_eq "termux hushlogin empty" "$(wc -c < "$HOME/.hushlogin" | tr -d ' ')" "0"

printf 'старое содержимое' > "$HOME/.hushlogin"
ensure_hushlogin >/dev/null 2>&1
check_eq "termux hushlogin truncated empty" "$(wc -c < "$HOME/.hushlogin" | tr -d ' ')" "0"

DRY_RUN=1
HOME="$WORK/hush-dry"
mkdir -p "$HOME"
ensure_hushlogin >/dev/null 2>&1
check_eq "termux hushlogin dry-run" "$([[ -e "$HOME/.hushlogin" ]] && echo 1 || echo 0)" "0"
DRY_RUN=0

HOME="$saved_home"
UI_LIVE_TTY="$saved_live"
UI_TTY="$saved_tty"
VERBOSE="$saved_verbose"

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
narrow_second="${narrow_out#*$'\n'}"
check_contains "termux narrow keeps phase" "$narrow_out" "настройка"
check_contains "termux narrow keeps count" "$narrow_out" "1/5"
check_contains "termux narrow keeps package" "$narrow_out" "пакет ffmpeg"
check_contains "termux narrow keeps elapsed" "$narrow_out" "прошло 12s"
check_eq "termux narrow first line fits" "$(( ${#narrow_first} <= UI_COLS - 1 ))" "1"
check_eq "termux narrow second line fits" "$(( ${#narrow_second} <= UI_COLS - 1 ))" "1"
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

# apt/pkg: зеркало, размер загрузки, проценты, скорость и ETA
_ui_progress_reset apt "Обновление пакетов" 82
_ui_progress_feed 'Checking availability of current mirror:'
check_eq "termux apt mirror phase" "$_UI_P_PHASE" "проверка зеркала"
_ui_progress_feed '82 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.'
_ui_progress_feed 'Need to get 12.3 MB of archives.'
check_eq "termux apt total bytes label" "$_UI_P_TOTAL_SIZE" "12.3MB"
check_eq "termux apt total bytes value" "$_UI_P_TOTAL_BYTES" "12897484"
SECONDS=100
_UI_P_DOWNLOAD_START=$((SECONDS - 10))
_ui_progress_feed 'Get:1 https://example/termux stable/main aarch64 ffmpeg 8:0.1 [2.0 MB]'
check_eq "termux apt download active" "$(_ui_progress_active_text)" "ffmpeg"
check_eq "termux apt download pkg size" "${_UI_P_PKG_EXTRA[ffmpeg]:-}" "2.0MB"
check_eq "termux apt download pct" "$_UI_P_PCT" "16%"
check_contains "termux apt download speed" "$_UI_P_SPEED" "/s"
check_eq "termux apt download eta present" "$([[ -n "$_UI_P_ETA" ]] && echo 1 || echo 0)" "1"
_ui_progress_feed 'Get:2 https://example/termux stable/main aarch64 curl 8.0.1 [2.4 MB]'
check_eq "termux apt download active next" "$(_ui_progress_active_text)" "curl"
check_eq "termux apt download count next" "$(_ui_progress_count)" "2/82"
check_eq "termux apt download pct next" "$_UI_P_PCT" "35%"
_ui_progress_feed 'Fetched 12.3 MB in 2s (6,150 kB/s)'
check_eq "termux apt fetched pct" "$_UI_P_PCT" "100%"
check_eq "termux apt fetched speed" "$_UI_P_SPEED" "6,150kB/s"
check_eq "termux apt fetched clears eta" "$_UI_P_ETA" ""
_ui_progress_render "Обновление пакетов" 2 2>/dev/null
apt_dl_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux apt render package size" "$apt_dl_out" "пакет curl 2.4MB"
check_contains "termux apt render total size" "$apt_dl_out" "всего скачать 12.3MB"

# метаданные репозитория подписываются как файл, а не пакет
_ui_progress_reset apt "Обновление списков" 0
_ui_progress_feed 'Get:1 https://example/termux stable InRelease [3780 B]'
check_eq "termux apt metadata kind" "$_UI_P_ACTIVE_KIND" "file"
check_eq "termux apt metadata active" "$(_ui_progress_active_text)" "InRelease"
_ui_progress_render "Обновление списков" 0 2>/dev/null
file_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux apt metadata file label" "$file_out" "файл InRelease 3780B"

# версии пакетов при распаковке/настройке и процент чтения базы
_ui_progress_reset apt "Установка" 2
_ui_progress_feed 'Preparing to unpack .../archives/zlib_1.4_aarch64.deb ...'
check_eq "termux apt prepare phase" "$_UI_P_PHASE" "распаковка"
check_eq "termux apt prepare active" "$(_ui_progress_active_text)" "zlib"
check_eq "termux apt prepare version" "${_UI_P_PKG_EXTRA[zlib]:-}" "1.4"
_ui_progress_feed 'Unpacking zlib (1.4) over (1.3) ...'
check_eq "termux apt unpack version" "${_UI_P_PKG_EXTRA[zlib]:-}" "1.4"
_ui_progress_feed 'Setting up zlib (1.4) ...'
check_eq "termux apt setup version" "${_UI_P_PKG_EXTRA[zlib]:-}" "1.4"
check_eq "termux apt setup count" "$(_ui_progress_count)" "1/2"
_ui_progress_render "Установка" 0 2>/dev/null
setup_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux apt render package version" "$setup_out" "пакет zlib 1.4"
_ui_progress_feed '(Reading database ... 50%'
check_eq "termux apt database phase" "$_UI_P_PHASE" "база"
check_eq "termux apt database pct" "$_UI_P_PCT" "50%"
check_eq "termux apt database clears active" "$(_ui_progress_active_text)" ""

# apt/pkg: зеркала Termux, заметка о текущем действии и не приглушённая строка деталей
saved_dim="$C_DIM"; saved_grey="$C_GREY"; saved_reset="$C_RESET"
C_DIM=$'\033[2m'; C_GREY=$'\033[38;5;243m'; C_RESET=$'\033[0m'
_ui_progress_reset apt "Обновление установленных пакетов" 0
_ui_progress_feed 'Testing the available mirrors:'
check_eq "termux apt mirror testing phase" "$_UI_P_PHASE" "проверка зеркала"
check_contains "termux apt mirror testing note" "$_UI_P_NOTE" "подбор"
check_not_contains "termux apt mirror testing not a package" "$_UI_P_NOTE" "пакет"
_ui_progress_feed '[*] (1) https://mirror.example/apt/termux-main: ok'
check_eq "termux apt mirror tested note" "$_UI_P_NOTE" "проверено зеркал: 1"
_ui_progress_render "Обновление установленных пакетов" 3 2>/dev/null
mirror_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux apt mirror render phase" "$mirror_out" "проверка зеркала"
check_contains "termux apt mirror render note" "$mirror_out" "проверено зеркал: 1"
check_not_contains "termux apt detail not dim" "${_UI_STATUS_BLOCK[1]}" $'\033[2m'
check_eq "termux apt detail starts at left" "${_UI_STATUS_BLOCK[1]:0:4}" "    "
check_contains "termux apt detail shows elapsed" "$mirror_out" "прошло 3s"
_ui_progress_feed 'Picking mirror: (1) https://mirror.example/apt/termux-main'
check_eq "termux apt picking mirror phase" "$_UI_P_PHASE" "выбор зеркала"
check_eq "termux apt picking mirror note" "$_UI_P_NOTE" "зеркало выбрано"
_ui_progress_feed 'Do you want to continue? [Y/n] '
check_eq "termux apt prompt line does not clear phase" "$_UI_P_PHASE" "выбор зеркала"
C_DIM="$saved_dim"; C_GREY="$saved_grey"; C_RESET="$saved_reset"

# Termux pkg поверх pacman: определяем backend и переключаемся по выводу
check_eq "termux pkg detects pacman backend" \
    "$(TERMUX_APP_PACKAGE_MANAGER=pacman _ui_detect_engine pkg upgrade -y)" "pacman"
check_eq "termux pkg defaults to apt backend" \
    "$(TERMUX_APP_PACKAGE_MANAGER= TERMUX_MAIN_PACKAGE_FORMAT= _ui_detect_engine pkg upgrade -y)" "apt"
_ui_progress_reset apt "Обновление установленных пакетов" 0
_ui_progress_feed ':: Synchronizing package databases...'
check_eq "termux pkg switches to pacman" "$_UI_P_ENGINE" "pacman"
check_eq "termux pkg pacman sync phase" "$_UI_P_PHASE" "синхронизация баз"
_ui_progress_feed ':: Starting full system upgrade...'
check_eq "termux pkg pacman upgrade phase" "$_UI_P_PHASE" "обновление системы"
_ui_progress_feed 'Packages (82) foo bar'
check_eq "termux pkg pacman total" "$_UI_P_TOTAL" "82"
_ui_progress_feed 'Total Download Size: 12.00 MiB'
check_eq "termux pkg pacman total size" "$_UI_P_TOTAL_SIZE" "12.00MiB"
_ui_progress_feed '( 1/82) downloading foo-1.0-1-aarch64'
check_eq "termux pkg pacman active" "$(_ui_progress_active_text)" "foo"
check_eq "termux pkg pacman count" "$(_ui_progress_count)" "0/82"
_ui_progress_feed ':: Retrieving packages...'
check_eq "termux pkg pacman download phase" "$_UI_P_PHASE" "загрузка"
_ui_progress_render "Обновление установленных пакетов" 4 2>/dev/null
pacman_out="$(printf '%s\n' "${_UI_STATUS_BLOCK[@]}" | sed $'s/\033\\[[0-9;]*[mK]//g')"
check_contains "termux pkg pacman render phase" "$pacman_out" "загрузка"
check_contains "termux pkg pacman render count" "$pacman_out" "0/82"
check_contains "termux pkg pacman render total" "$pacman_out" "всего скачать 12.00MiB"

# заголовок шага на узком терминале тоже помещается в ширину и оставляет край
UI_COLS=28
_UI_STEP_TITLE="Очень длинное название шага установки"
UI_STEP_TMP="$WORK/step.err"
_UI_STATUS_SHOWN=0
: > "$UI_STEP_TMP"
_ui_step_draw 2>"$UI_STEP_TMP"
step_out="$(sed $'s/\033\\[[0-9;]*[mK]//g' "$UI_STEP_TMP" | tr -d '\r')"
step_first="${step_out%%$'\n'*}"
check_eq "termux narrow step first line fits" "$(( ${#step_first} <= UI_COLS - 1 ))" "1"
check_contains "termux narrow step truncates title" "$step_first" "…"
check_contains "termux narrow step keeps number" "$step_out" "1/1"
UI_COLS=80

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

# потоковый фильтр: склеивает части строки и показывает скрытые приглашения
mirror_partial_err="$WORK/mirror-partial.err"
: > "$mirror_partial_err"
saved_log="$LOG_FILE"
LOG_FILE=/dev/null
UI_LIVE_TTY=1
UI_TTY=1
UI_UTF8=1
UI_COLS=80
{
    printf 'Testing the available mirrors:\n[*] https://mirror.example/apt/termux-main: '
    sleep 0.3
    printf 'ok\n'
} | ui__stream_filter apt "Обновление установленных пакетов" "$WORK/mirror-partial.raw" 0 2> "$mirror_partial_err"
mirror_partial_out="$(sed $'s/\033\\[[0-9;?]*[a-zA-Z]//g' "$mirror_partial_err" | tr -d '\r')"
check_contains "termux stream accumulates partial mirror line" "$mirror_partial_out" "проверено зеркал: 1"
check_contains "termux stream partial mirror phase" "$mirror_partial_out" "проверка зеркала"

prompt_err="$WORK/prompt.err"
: > "$prompt_err"
{
    printf "Configuration file '/data/x':\n ==> Modified (by you or by a script) since installation.\n*** x (Y/I/N/O/D/Z) [default=N] ? "
    sleep 0.35
    printf '\nPreparing to unpack .../archives/zlib_1.4_aarch64.deb ...\n'
} | ui__stream_filter apt "Обновление установленных пакетов" "$WORK/prompt.raw" 0 2> "$prompt_err"
prompt_out="$(sed $'s/\033\\[[0-9;?]*[a-zA-Z]//g' "$prompt_err" | tr -d '\r')"
check_contains "termux hidden prompt configuration shown" "$prompt_out" "Configuration file '/data/x':"
check_contains "termux hidden prompt choices shown" "$prompt_out" "(Y/I/N/O/D/Z)"
check_contains "termux hidden prompt question shown" "$prompt_out" "[default=N] ?"
check_contains "termux stream resumes after prompt" "$prompt_out" "распаковка"
check_contains "termux prompt logged" "$(cat "$WORK/prompt.raw")" "Configuration file '/data/x':"
LOG_FILE="$saved_log"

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
