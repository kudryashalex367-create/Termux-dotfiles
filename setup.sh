#!/usr/bin/env bash
# Установщик Termux-дотфайлов zev1ce: пакеты, oh-my-zsh, конфиги (GNU Stow), медиа-папки.
# Идемпотентный: повторный запуск безопасен. Конфликты не удаляются — уходят в бэкап.
#
#   ./setup.sh [--dry-run] [--yes] [--skip-packages] [--skip-omz]
#              [--skip-configs] [--skip-media] [--skip-chsh] [--unstow]
set -Eeuo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=installer/lib/ui.sh
source "$REPO_DIR/installer/lib/ui.sh"
UI_TITLE="zev1ce / termux"
UI_SUBTITLE="Android ${UI_SEP} Termux"

DRY_RUN=0
VERBOSE=0
ASSUME_YES=0
UNSTOW=0
DO_PKGS=1
DO_OMZ=1
DO_CONFIGS=1
DO_MEDIA=1
DO_CHSH=1
BACKUP_ROOT="${DOTFILES_BACKUP_ROOT:-$HOME/dotfiles-backup}"
PKGLIST="$REPO_DIR/pkglists/.config/pkglist_termux.txt"
STOW_PACKAGES="zsh starship fastfetch yt-dlp pkglists"
PKGS=()
TOTAL_START=0
STEP=0; TOTAL_STEPS=1; DONE=0; SKIPPED=0; FAILED=0; PROCESSED=0
STEP_RESULTS=()
LOG_FILE="/dev/null"

log() {
    local line="$*" plain="$*"
    if (( UI_LIVE_TTY && _UI_STEP_LIVE )) && [[ "${_UI_LOG_FORCE:-0}" != 1 ]]; then
        if [[ "$line" == *$'\033'* ]]; then
            plain="$(printf '%s' "$line" | sed $'s/\033\\[[0-9;]*[mK]//g')"
        fi
        if [[ -n "${LOG_FILE:-}" && "$LOG_FILE" != "/dev/null" ]]; then
            printf '%s\n' "$plain" >> "$LOG_FILE" 2>/dev/null || true
        fi
        if declare -F _ui_step_note >/dev/null 2>&1; then
            _ui_step_note "$plain"
        fi
        return 0
    fi
    if declare -F _ui_before_log >/dev/null 2>&1; then _ui_before_log; fi
    if [[ "$line" == *$'\033'* ]] && { [[ ! -t 1 ]] || [[ "$LOG_FILE" != /dev/null ]]; }; then
        plain="$(printf '%s' "$line" | sed $'s/\033\\[[0-9;]*[mK]//g')"
    fi
    if [[ -t 1 ]]; then printf '%s\n' "$line"; else printf '%s\n' "$plain"; fi
    if [[ -n "${LOG_FILE:-}" && "$LOG_FILE" != "/dev/null" ]]; then
        printf '%s\n' "$plain" >> "$LOG_FILE" 2>/dev/null || true
    fi
}

info() {
    log "  ${C_GREY}${UI_INFO}${C_RESET} $*"
}
warn() { log "  ${C_YELLOW}${UI_WARN} $*${C_RESET}"; }
err()  { _UI_LOG_FORCE=1 log "  ${C_RED}${UI_FAIL} $*${C_RESET}" >&2; }
die()  {
    err "$*"
    [[ -n "${LOG_FILE:-}" && "$LOG_FILE" != "/dev/null" ]] && err "лог: $LOG_FILE"
    exit 1
}

init_logging() {
    if (( DRY_RUN )); then
        LOG_FILE="/dev/null"
        return 0
    fi
    local default_log=""
    if [[ -n "${PREFIX:-}" ]]; then
        default_log="$PREFIX/tmp/termux-dotfiles-setup.log"
    else
        default_log="${XDG_CACHE_HOME:-$HOME/.cache}/termux-dotfiles-setup.log"
    fi
    LOG_FILE="${DOTFILES_SETUP_LOG:-$default_log}"
    mkdir -p "$(dirname -- "$LOG_FILE")" 2>/dev/null || true
    printf 'setup.sh: %s\n' "$(date '+%F %T %Z')" > "$LOG_FILE" 2>/dev/null || LOG_FILE="/dev/null"
}

run() {
    if (( DRY_RUN )); then
        log "  ${C_YELLOW}${UI_DRY}${C_RESET} $*"
        return 0
    fi
    if (( UI_LIVE_TTY && _UI_STEP_LIVE )); then
        run_quiet "$*" "$@"
        return $?
    fi
    [[ -n "${LOG_FILE:-}" && "$LOG_FILE" != "/dev/null" ]] && {
        printf '\n[%s] ' "$(date '+%T')"
        printf '%q ' "$@"
        printf '\n'
    } >> "$LOG_FILE" 2>/dev/null || true
    local rc=0
    set +e
    "$@" 2>&1 | tee -a "$LOG_FILE"
    rc=${PIPESTATUS[0]}
    set -e
    (( rc == 0 )) || err "команда завершилась с кодом $rc: $*"
    return "$rc"
}

run_quiet() {
    local label="$1"; shift
    if (( DRY_RUN )); then
        log "  ${C_YELLOW}${UI_DRY}${C_RESET} $label: $*"
        return 0
    fi
    { printf '\n[%s] ' "$label"; printf '%q ' "$@"; printf '\n'; } >> "$LOG_FILE" 2>/dev/null || true
    local tmp engine rc=0
    tmp="$(mktemp)"
    engine="$(_ui_detect_engine "$@")"
    if (( ! UI_LIVE_TTY )); then
        log "  ${C_GREY}${UI_INFO}${C_RESET} $label"
    fi
    if ui_stream_run "$engine" "$label" "$tmp" "${UI_STREAM_TOTAL_HINT:-0}" "$@"; then
        rc=0
    else
        rc=$?
    fi
    if (( rc != 0 )); then
        err "$label: код $rc"
        if [[ -s "$tmp" ]]; then
            err "последние строки вывода:"
            tail -n 20 "$tmp" | sed 's/^/  /' >&2
        fi
        err "полный лог: $LOG_FILE"
        rm -f "$tmp"
        return "$rc"
    fi
    rm -f "$tmp"
    return 0
}

usage() {
    cat <<'EOF'
Использование: ./setup.sh [опции]

Опции:
  --dry-run              показать действия, ничего не менять
  --yes, -y              без вопросов, значения по умолчанию
  --skip-packages        не устанавливать пакеты Termux из pkglist
  --skip-omz             не ставить oh-my-zsh и плагины
  --skip-configs         не разворачивать конфиги через Stow
  --skip-media           не создавать медиа-папки в /sdcard/Download
  --skip-chsh            не менять shell на zsh
  --unstow               только снять ссылки выбранных пакетов
  -h, --help             эта справка

Без флагов: интерактивный план с подтверждением. Пакеты читаются из
pkglists/.config/pkglist_termux.txt. Бэкап конфликтов: $DOTFILES_BACKUP_ROOT
(по умолчанию ~/dotfiles-backup).
EOF
}

parse_args() {
    while (($#)); do
        case "$1" in
            --dry-run) DRY_RUN=1; shift ;;
            --yes|-y) ASSUME_YES=1; shift ;;
            --unstow) UNSTOW=1; shift ;;
            --skip-packages) DO_PKGS=0; shift ;;
            --skip-omz) DO_OMZ=0; shift ;;
            --skip-configs) DO_CONFIGS=0; shift ;;
            --skip-media) DO_MEDIA=0; shift ;;
            --skip-chsh) DO_CHSH=0; shift ;;
            --chsh) DO_CHSH=1; shift ;;
            -h|--help) usage; exit 0 ;;
            *) die "неизвестная опция: $1 (см. --help)" ;;
        esac
    done
}

preflight() {
    if [[ -z "${TERMUX_VERSION:-}" ]]; then
        warn "это не Termux (нет TERMUX_VERSION) — продолжаю"
    fi
    if [[ ! -f "$PKGLIST" ]]; then
        warn "нет списка пакетов: $PKGLIST"
        DO_PKGS=0
    fi
}

load_pkglist() {
    PKGS=()
    [[ -f "$PKGLIST" ]] || return 0
    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        line="${line//[[:space:]]/}"
        [[ -n "$line" ]] && PKGS+=("$line")
    done < "$PKGLIST"
}

pkg_installed() {
    command -v dpkg-query >/dev/null 2>&1 || return 1
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
}

install_packages() {
    step "Пакеты Termux"
    local -a missing=()
    local p
    for p in "${PKGS[@]}"; do
        pkg_installed "$p" || missing+=("$p")
    done

    if ((${#missing[@]} == 0)); then
        step_skip "все пакеты уже установлены (${#PKGS[@]})"
        return 0
    fi

    if (( DRY_RUN )); then
        info "будут установлены (${#missing[@]}): ${missing[*]}"
        step_done "установка запланирована"
        return 0
    fi

    command -v pkg >/dev/null 2>&1 || { step_fail "pkg не найден (запустите в Termux)"; return 0; }

    local -a pkg_yes=(-y) pkg_opts=()
    case "${TERMUX_APP_PACKAGE_MANAGER:-${TERMUX_MAIN_PACKAGE_FORMAT:-}}" in
        pacman) pkg_yes=(--noconfirm) ;;
        *)
            pkg_yes=(-y)
            pkg_opts=(-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
            ;;
    esac
    # apt/dpkg не считает -y ответом на conffile-приглашения (например bash.bashrc):
    # без этих опций upgrade падает на EOF или ждёт ввода.
    local -x DEBIAN_FRONTEND=noninteractive

    if ! run_quiet "Обновление списков пакетов" pkg update "${pkg_yes[@]}" "${pkg_opts[@]}"; then
        step_fail "pkg update завершился с ошибкой"
        return 0
    fi
    if ! run_quiet "Обновление установленных пакетов" pkg upgrade "${pkg_yes[@]}" "${pkg_opts[@]}"; then
        step_fail "pkg upgrade завершился с ошибкой"
        return 0
    fi
    UI_STREAM_TOTAL_HINT="${#missing[@]}"
    if ! run_quiet "Установка пакетов Termux (${#missing[@]})" pkg install "${pkg_yes[@]}" "${pkg_opts[@]}" "${missing[@]}"; then
        unset UI_STREAM_TOTAL_HINT || true
        step_fail "не удалось установить часть пакетов"
        return 0
    fi
    unset UI_STREAM_TOTAL_HINT || true
    step_done "установлено пакетов: ${#missing[@]}"
}

ensure_omz() {
    step "oh-my-zsh и плагины"
    local base="$HOME/.oh-my-zsh"

    if (( DRY_RUN )); then
        [[ -d "$base" ]] || info "клон oh-my-zsh -> $base"
        local plugin
        for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
            [[ -d "$base/custom/plugins/$plugin" ]] || info "клон плагина $plugin"
        done
        step_done "установка запланирована"
        return 0
    fi

    if [[ ! -d "$base" ]]; then
        if ! run_quiet "Установка oh-my-zsh" git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$base"; then
            warn "не удалось установить oh-my-zsh"
            step_fail "oh-my-zsh"
            return 0
        fi
    fi

    local plugin
    for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
        [[ -d "$base/custom/plugins/$plugin" ]] && continue
        run_quiet "Установка плагина $plugin" git clone --depth=1 "https://github.com/zsh-users/$plugin.git" \
            "$base/custom/plugins/$plugin" || warn "не удалось установить плагин $plugin"
    done
    # oh-my-zsh (compaudit) отказывается грузить completions из директорий,
    # доступных на запись group/other. Убираем такие права на случай
    # нестандартного umask или старой установки.
    chmod -R go-w "$base" 2>/dev/null || warn "не удалось исправить права $base"
    step_done "oh-my-zsh и плагины готовы"
}

stow_backup_conflict() {
    local source="$1" rel="$2" target="$3" bk="$4"
    local dst="$target/$rel"
    [[ -e "$dst" || -L "$dst" ]] || return 0

    if [[ -L "$dst" ]]; then
        local dest_real source_real
        dest_real="$(readlink -f "$dst" 2>/dev/null || true)"
        source_real="$(readlink -f "$source" 2>/dev/null || true)"
        [[ -n "$dest_real" && "$dest_real" == "$source_real" ]] && return 0
    fi

    if (( DRY_RUN )); then
        log "  ${C_YELLOW}${UI_DRY}${C_RESET} резервная копия $dst -> $bk/$rel"
        return 0
    fi

    mkdir -p "$bk/$(dirname "$rel")"
    mv "$dst" "$bk/$rel"
    STOW_BACKED_UP=1
}

stow_deploy() {
    local mode="$1" dir="$2" target="$3" backup_root="$4"; shift 4
    local -a pkgs=("$@")
    [[ -d "$dir" ]] || die "каталог не найден: $dir"
    [[ -d "$target" ]] || die "целевой каталог не найден: $target"

    local bk="$backup_root/stow-$(date +%F_%H%M%S)"
    local -a stow_args=(--no-folding -d "$dir" -t "$target")
    local p rel dirpath f
    STOW_BACKED_UP=0

    for p in "${pkgs[@]}"; do
        [[ -d "$dir/$p" ]] || { warn "пакет не найден: $p"; continue; }

        if [[ "$mode" == "unstow" ]]; then
            if (( DRY_RUN )); then
                if (( UI_LIVE_TTY )); then
                    stow -n -v "${stow_args[@]}" -D "$p" >/dev/null 2>&1 || true
                else
                    stow -n -v "${stow_args[@]}" -D "$p" || warn "dry-run: stow сообщил о нюансах для $p"
                fi
            else
                run_quiet "Снятие ссылок: $p" stow "${stow_args[@]}" -D "$p" || warn "не удалось снять ссылки пакета $p"
            fi
            continue
        fi

        while IFS= read -r -d '' dirpath; do
            rel="${dirpath#"$dir/$p"/}"
            [[ "$rel" == "$dirpath" || -z "$rel" ]] && continue
            if [[ -L "$target/$rel" ]]; then
                stow_backup_conflict "$dirpath" "$rel" "$target" "$bk"
            fi
        done < <(find "$dir/$p" -mindepth 1 -type d -print0)

        while IFS= read -r -d '' f; do
            rel="${f#"$dir/$p"/}"
            stow_backup_conflict "$f" "$rel" "$target" "$bk"
        done < <(find "$dir/$p" -type f -print0)

        if (( DRY_RUN )); then
            if (( UI_LIVE_TTY )); then
                stow -n -v "${stow_args[@]}" -R "$p" >/dev/null 2>&1 || true
            else
                stow -n -v "${stow_args[@]}" -R "$p" \
                    || warn "dry-run: stow сообщил о конфликтах (в реальном запуске уйдут в бэкап)"
            fi
        else
            run_quiet "Stow: $p" stow "${stow_args[@]}" -R "$p" || {
                (( STOW_BACKED_UP )) && err "конфликты сохранены в $bk"
                die "Stow не смог развернуть пакет $p"
            }
        fi
    done

    if (( STOW_BACKED_UP )); then
        info "резервные копии конфликтов: $bk"
    fi
}

deploy_configs() {
    step "Конфиги (GNU Stow)"
    if ! command -v stow >/dev/null 2>&1; then
        if (( DRY_RUN )); then
            info "GNU Stow не установлен — шаг был бы пропущен"
            step_done "развёртывание запланировано"
            return 0
        fi
        step_fail "GNU Stow не установлен (пакет stow)"
        return 0
    fi

    local -a pkgs
    read -r -a pkgs <<< "$STOW_PACKAGES"
    stow_deploy deploy "$REPO_DIR" "$HOME" "$BACKUP_ROOT" "${pkgs[@]}"
    step_done "пакеты: ${STOW_PACKAGES// /, }"
}

unstow_configs() {
    step "Снятие ссылок (GNU Stow)"
    if ! command -v stow >/dev/null 2>&1; then
        step_fail "GNU Stow не установлен"
        return 0
    fi
    local -a pkgs
    read -r -a pkgs <<< "$STOW_PACKAGES"
    stow_deploy unstow "$REPO_DIR" "$HOME" "$BACKUP_ROOT" "${pkgs[@]}"
    step_done "ссылки сняты"
}

ensure_hushlogin() {
    step "Тихий вход (hushlogin)"
    local file="$HOME/.hushlogin"
    if [[ -f "$file" && ! -s "$file" ]]; then
        step_skip "$file уже создан"
        return 0
    fi
    if [[ -e "$file" && ! -f "$file" ]]; then
        step_fail "$file существует, но это не файл"
        return 0
    fi
    if (( DRY_RUN )); then
        info "создать пустой $file"
        step_done "создание запланировано"
        return 0
    fi
    : > "$file"
    step_done "создан пустой $file"
}

ensure_media() {
    step "Медиа-папки"
    local base="/sdcard/Download"
    if (( DRY_RUN )); then
        info "mkdir -p $base/{Anime,Audio,Video}"
        step_done "создание запланировано"
        return 0
    fi
    if [[ ! -d /sdcard ]]; then
        step_skip "нет /sdcard (выполните termux-setup-storage)"
        return 0
    fi
    mkdir -p "$base"/{Anime,Audio,Video}
    step_done "папки готовы: $base/{Anime,Audio,Video}"
}

do_chsh() {
    step "Смена shell на zsh"
    local zsh_bin zsh_real current=""
    zsh_bin="$(command -v zsh 2>/dev/null || true)"
    zsh_real="$zsh_bin"
    [[ -n "$zsh_bin" ]] && zsh_real="$(readlink -f "$zsh_bin" 2>/dev/null || printf '%s' "$zsh_bin")"
    if [[ -L "$HOME/.termux/shell" ]]; then
        current="$(readlink -f "$HOME/.termux/shell" 2>/dev/null || readlink "$HOME/.termux/shell" 2>/dev/null || true)"
    fi
    if [[ "$(basename "${SHELL:-}")" == "zsh" ]] || [[ -n "$zsh_real" && "$current" == "$zsh_real" ]]; then
        step_skip "zsh уже shell по умолчанию"
        return 0
    fi
    if (( DRY_RUN )); then
        info "chsh -s zsh"
        step_done "смена shell запланирована"
        return 0
    fi
    if [[ -z "$zsh_bin" || ! -x "$zsh_bin" ]]; then
        step_fail "zsh не установлен"
        return 0
    fi
    # Termux-версия chsh принимает имя шелла из $PREFIX/bin, а не полный путь.
    local zsh_name
    zsh_name="$(basename "$zsh_bin")"
    if run chsh -s "$zsh_name"; then
        current="$(readlink -f "$HOME/.termux/shell" 2>/dev/null || readlink "$HOME/.termux/shell" 2>/dev/null || true)"
        if [[ "$current" == "$zsh_real" ]]; then
            step_done "shell по умолчанию: zsh"
        else
            step_fail "chsh не изменил shell на zsh"
        fi
    else
        step_fail "chsh не удался"
    fi
}

print_plan() {
    _section "План установки"
    _field "Репозиторий" "$REPO_DIR"
    if (( DO_PKGS )); then
        _field "Пакеты" "${#PKGS[@]} из pkglist ($(basename "$PKGLIST"))"
    else
        _field "Пакеты" "пропуск"
    fi
    (( DO_OMZ )) && _field "oh-my-zsh" "установить/проверить" || _field "oh-my-zsh" "пропуск"
    (( DO_CONFIGS )) && _field "Stow" "$STOW_PACKAGES" || _field "Stow" "пропуск"
    _field "Hushlogin" "$HOME/.hushlogin (пустой)"
    (( DO_MEDIA )) && _field "Медиа" "/sdcard/Download/{Anime,Audio,Video}" || _field "Медиа" "пропуск"
    (( DO_CHSH )) && _field "Shell" "zsh по умолчанию" || _field "Shell" "без изменений"
    _field "Бэкап" "$BACKUP_ROOT"
    if (( DRY_RUN )); then
        _field "Лог" "не создаётся (dry-run)"
        _field "Режим" "dry-run (изменения не вносятся)"
        return 0
    fi
    _field "Лог" "$LOG_FILE"
    if (( ! ASSUME_YES )); then
        log ""
        if ! _confirm "Выполнить установку?" y; then
            info "отменено"
            exit 0
        fi
    fi
}

print_summary() {
    if (( DRY_RUN )); then
        _section "DRY RUN завершён"
    elif (( FAILED > 0 )); then
        _section "Завершено с ошибками"
    else
        _section "${C_GREEN}Готово${C_RESET}"
    fi
    if ((${#STEP_RESULTS[@]})); then
        local entry status name sec icon color
        for entry in "${STEP_RESULTS[@]}"; do
            IFS='|' read -r status name sec <<< "$entry"
            case "$status" in
                ok)   icon="$UI_OK";   color="$C_GREEN" ;;
                skip) icon="$UI_SKIP"; color="$C_YELLOW" ;;
                *)    icon="$UI_FAIL"; color="$C_RED" ;;
            esac
            log "  ${color}${icon}${C_RESET} ${name} ${C_DIM}${UI_SEP} ${sec}${C_RESET}"
        done
        _rule
    fi
    if (( DRY_RUN )); then _field "Режим" "изменения не вносились"; fi
    local done_label="Выполнено"
    (( DRY_RUN )) && done_label="Запланировано"
    _field "Время" "$(_elapsed_since "$TOTAL_START")"
    _field "$done_label" "${C_GREEN}${DONE}${C_RESET} ${UI_SEP} Пропущено: ${C_YELLOW}${SKIPPED}${C_RESET} ${UI_SEP} Ошибки: ${C_RED}${FAILED}${C_RESET}"
    if (( ! DRY_RUN )); then _field "Лог" "$LOG_FILE"; fi
    _rule
}

main() {
    umask 022
    parse_args "$@"
    TOTAL_START=$(_now)
    init_logging
    _banner
    preflight
    load_pkglist

    if (( UNSTOW )); then
        TOTAL_STEPS=1
        unstow_configs
        print_summary
        return 0
    fi

    TOTAL_STEPS=0
    (( DO_PKGS )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
    (( DO_OMZ )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
    (( DO_CONFIGS )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
    TOTAL_STEPS=$((TOTAL_STEPS + 1))
    (( DO_MEDIA )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
    (( DO_CHSH )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
    (( TOTAL_STEPS > 0 )) || TOTAL_STEPS=1

    print_plan

    if (( DO_PKGS )); then install_packages; fi
    if (( DO_OMZ )); then ensure_omz; fi
    if (( DO_CONFIGS )); then deploy_configs; fi
    ensure_hushlogin
    if (( DO_MEDIA )); then ensure_media; fi
    if (( DO_CHSH )); then do_chsh; fi

    print_summary
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
