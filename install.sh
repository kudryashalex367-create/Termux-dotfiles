#!/usr/bin/env bash
# Полная установка Termux-дотфайлов: пакеты, oh-my-zsh, конфиги (GNU Stow), медиа-папки.
#
#   ./install.sh [--dry-run] [--dir DIR] [--target DIR] [--backup-root DIR] [пакеты...]
#   ./install.sh --unstow [--dir DIR] [--target DIR] [пакеты...]
#
# По умолчанию пакеты конфигов берутся из каталогов верхнего уровня этого репозитория.
# Конфликтующие файлы не удаляются: они переносятся в backup-root.
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

log() {
    local line="$*"
    if [[ "$line" == *$'\033'* && ! -t 1 ]]; then
        line="$(printf '%s' "$line" | sed $'s/\033\\[[0-9;]*[mK]//g')"
    fi
    printf '%s\n' "$line"
}

# Общий визуальный слой (палитра, баннер, шаги, сводка) из installer/lib/ui.sh
# shellcheck source=installer/lib/ui.sh
source "$REPO_DIR/installer/lib/ui.sh"
UI_TITLE="zev1ce / termux"
UI_SUBTITLE="Android ${UI_SEP} Termux"

warn() { log "  ${C_YELLOW}${UI_WARN} $*${C_RESET}"; }
die()  { log "  ${C_RED}${UI_FAIL} $*${C_RESET}" >&2; exit 1; }

DRY_RUN=0
[[ "${DOTFILES_DRY_RUN:-0}" == "1" ]] && DRY_RUN=1
UNSTOW=0
DO_PKGS=1
DO_OMZ=1
DO_CONFIGS=1
DO_MEDIA=1
DO_CHSH=0
FORCE_YES=0
DOTFILES_DIR=""
TARGET="$HOME"
BACKUP_ROOT="${DOTFILES_BACKUP_ROOT:-}"
PKGS=()

usage() {
    cat <<'EOF'
Использование: ./install.sh [опции] [пакеты...]

Опции:
  --dry-run              показать действия, ничего не менять
  --unstow               удалить ссылки выбранных пакетов
  --yes, -y              без вопросов, значения по умолчанию
  --skip-packages        не устанавливать пакеты Termux из pkglist
  --skip-omz             не ставить oh-my-zsh и плагины
  --skip-configs         не разворачивать конфиги через Stow
  --skip-media           не создавать медиа-папки в хранилище
  --chsh                 сменить shell на zsh
  --dir DIR              каталог с пакетами (по умолчанию — каталог install.sh)
  --target DIR           куда разворачивать (по умолчанию $HOME)
  --backup-root DIR      каталог резервных копий (по умолчанию dotfiles-backup в репозитории)
  -h, --help             эта справка

Без аргументов в терминале: интерактивный выбор компонентов и пакетов конфигов.
EOF
}

while (($#)); do
    case "$1" in
        --dry-run) DRY_RUN=1; shift ;;
        --unstow) UNSTOW=1; shift ;;
        --yes|-y) FORCE_YES=1; shift ;;
        --skip-packages) DO_PKGS=0; shift ;;
        --skip-omz) DO_OMZ=0; shift ;;
        --skip-configs) DO_CONFIGS=0; shift ;;
        --skip-media) DO_MEDIA=0; shift ;;
        --chsh) DO_CHSH=1; shift ;;
        --dir) DOTFILES_DIR="${2:-}"; [[ -n "$DOTFILES_DIR" ]] || { echo "install.sh: для --dir нужен каталог" >&2; exit 2; }; shift 2 ;;
        --target) TARGET="${2:-}"; [[ -n "$TARGET" ]] || { echo "install.sh: для --target нужен каталог" >&2; exit 2; }; shift 2 ;;
        --backup-root) BACKUP_ROOT="${2:-}"; [[ -n "$BACKUP_ROOT" ]] || { echo "install.sh: для --backup-root нужен каталог" >&2; exit 2; }; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        --) shift; PKGS+=("$@"); break ;;
        -*) echo "install.sh: неизвестная опция: $1" >&2; usage >&2; exit 2 ;;
        *) PKGS+=("$1"); shift ;;
    esac
done

if [[ -z "$DOTFILES_DIR" ]]; then
    DOTFILES_DIR="$REPO_DIR"
fi
[[ -n "$BACKUP_ROOT" ]] || BACKUP_ROOT="$DOTFILES_DIR/dotfiles-backup"
if [[ ! -d "$DOTFILES_DIR" ]]; then
    echo "install.sh: каталог не найден: $DOTFILES_DIR" >&2
    exit 1
fi
if [[ ! -d "$TARGET" ]]; then
    echo "install.sh: целевой каталог не найден: $TARGET" >&2
    exit 1
fi

INTERACTIVE=0
if [[ -t 0 ]] && (( ! FORCE_YES )); then INTERACTIVE=1; fi

has_item() {
    local needle="$1" x
    shift
    for x in "$@"; do [[ "$x" == "$needle" ]] && return 0; done
    return 1
}

choose_items() {
    local title="$1"; shift
    local -a raw=("$@") names=() on=() selected=()
    local i tok answer mark mark_color width=0 item
    local arrow="$UI_ARROW" ok="$UI_OK" off="·"
    (( UI_UTF8 )) || { arrow='>'; ok='x'; off='.'; }
    for i in "${!raw[@]}"; do
        item="${raw[i]}"
        if [[ "$item" == '!'* ]]; then item="${item#!}"; on[i]=0; else on[i]=1; fi
        names[i]="$item"
        (( ${#item} > width )) && width=${#item}
    done
    while true; do
        printf '  %s%s%s %s%s%s\n' "$C_VIOLET" "$arrow" "$C_RESET" "$C_BOLD" "$title" "$C_RESET" >&2
        for i in "${!names[@]}"; do
            if [[ ${on[i]} == 1 ]]; then mark=$ok; mark_color=$C_GREEN; else mark=$off; mark_color=$C_DIM; fi
            printf '    %s%2d)%s %-*s  %s%s%s\n' \
                "$C_VIOLET" "$((i + 1))" "$C_RESET" "$width" "${names[i]}" \
                "$mark_color" "$mark" "$C_RESET" >&2
        done
        printf '  %s%s%s %sНомера через пробел переключают; a — все, n — ничего, Enter — применить:%s ' \
            "$C_VIOLET" "$arrow" "$C_RESET" "$C_DIM" "$C_RESET" >&2
        IFS= read -r answer || { printf '\n' >&2; exit 1; }
        case "$answer" in
            '') break ;;
            a|A|all|все) for i in "${!names[@]}"; do on[i]=1; done ;;
            n|N|none|ничего) for i in "${!names[@]}"; do on[i]=0; done ;;
            *)
                for tok in $answer; do
                    if [[ "$tok" =~ ^[0-9]+$ ]] && ((tok >= 1 && tok <= ${#names[@]})); then
                        i=$((tok - 1)); on[i]=$((1 - on[i]))
                    else
                        printf '    %sПропускаю: %s%s\n' "$C_DIM" "$tok" "$C_RESET" >&2
                    fi
                done
                ;;
        esac
    done
    for i in "${!names[@]}"; do [[ ${on[i]} == 1 ]] && selected+=("${names[i]}"); done
    if ((${#selected[@]})); then
        printf '  %s%s%s %sВыбрано:%s %s\n' "$C_VIOLET" "$arrow" "$C_RESET" "$C_DIM" "$C_RESET" "${selected[*]}" >&2
        printf '%s\n' "${selected[@]}"
    else
        printf '  %s%s%s %sНичего не выбрано%s\n' "$C_VIOLET" "$arrow" "$C_RESET" "$C_DIM" "$C_RESET" >&2
    fi
}

if (( INTERACTIVE )); then
    COMPONENTS=()
    (( DO_PKGS )) && COMPONENTS+=("пакеты Termux") || COMPONENTS+=("!пакеты Termux")
    (( DO_OMZ )) && COMPONENTS+=("oh-my-zsh и плагины") || COMPONENTS+=("!oh-my-zsh и плагины")
    (( DO_CONFIGS )) && COMPONENTS+=("конфиги (stow)") || COMPONENTS+=("!конфиги (stow)")
    (( DO_MEDIA )) && COMPONENTS+=("медиа-папки") || COMPONENTS+=("!медиа-папки")
    (( DO_CHSH )) && COMPONENTS+=("сменить shell на zsh") || COMPONENTS+=("!сменить shell на zsh")
    mapfile -t CHOSEN < <(choose_items "Что установить" "${COMPONENTS[@]}")
    ((${#CHOSEN[@]})) || exit 1
    has_item "пакеты Termux" "${CHOSEN[@]}" && DO_PKGS=1 || DO_PKGS=0
    has_item "oh-my-zsh и плагины" "${CHOSEN[@]}" && DO_OMZ=1 || DO_OMZ=0
    has_item "конфиги (stow)" "${CHOSEN[@]}" && DO_CONFIGS=1 || DO_CONFIGS=0
    has_item "медиа-папки" "${CHOSEN[@]}" && DO_MEDIA=1 || DO_MEDIA=0
    has_item "сменить shell на zsh" "${CHOSEN[@]}" && DO_CHSH=1 || DO_CHSH=0
fi

# Сколько шагов реально выполнится (для прогресса)
TOTAL_STEPS=0
(( DO_PKGS && ! UNSTOW )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
(( DO_OMZ && ! UNSTOW )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
(( DO_CONFIGS )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
(( DO_MEDIA && ! UNSTOW )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
(( DO_CHSH && ! UNSTOW )) && TOTAL_STEPS=$((TOTAL_STEPS + 1))
(( TOTAL_STEPS )) || TOTAL_STEPS=1

TOTAL_START=$(_now)
_banner

PKGLIST="$DOTFILES_DIR/pkglists/.config/pkglist_termux.txt"
if (( DO_PKGS && ! UNSTOW )); then
    step "Пакеты Termux"
    if ! command -v pkg >/dev/null 2>&1; then
        step_skip "pkg не найден"
    elif [[ ! -f "$PKGLIST" ]]; then
        step_skip "нет $PKGLIST"
    else
        TERMUX_PKGS=()
        while IFS= read -r line; do
            line="${line%%#*}"
            for w in $line; do TERMUX_PKGS+=("$w"); done
        done < "$PKGLIST"
        if ((${#TERMUX_PKGS[@]})); then
            if (( DRY_RUN )); then
                step_done "dry-run: pkg install ${#TERMUX_PKGS[@]} пакетов"
                log "  ${C_DIM}${UI_DRY} pkg update -y && pkg install -y ${TERMUX_PKGS[*]}${C_RESET}"
            else
                pkg update -y || die "pkg update не удался"
                pkg install -y "${TERMUX_PKGS[@]}" || die "pkg install не удался"
                step_done "установлено ${#TERMUX_PKGS[@]} пакетов"
            fi
        else
            step_skip "список пакетов пуст"
        fi
    fi
fi

if (( DO_OMZ && ! UNSTOW )); then
    step "oh-my-zsh и плагины"
    OMZ_DIR="$HOME/.oh-my-zsh"
    PLUGINS_DIR="${ZSH_CUSTOM:-$OMZ_DIR/custom}/plugins"
    if [[ ! -d "$OMZ_DIR" ]]; then
        if (( DRY_RUN )); then
            log "  ${C_DIM}${UI_DRY} установка oh-my-zsh${C_RESET}"
        else
            RUNZSH=no KEEP_ZSHRC=yes CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended || die "не удалось установить oh-my-zsh"
        fi
    fi
    for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
        [[ -d "$PLUGINS_DIR/$plugin" ]] && continue
        if (( DRY_RUN )); then
            log "  ${C_DIM}${UI_DRY} git clone $plugin${C_RESET}"
        else
            git clone --depth=1 "https://github.com/zsh-users/$plugin.git" "$PLUGINS_DIR/$plugin" || die "не удалось клонировать $plugin"
        fi
    done
    step_done "oh-my-zsh готов"
fi

BK=""
BACKED_UP=0

if (( DO_CONFIGS )); then
    if (( UNSTOW )); then step "Удаление ссылок (stow -D)"; else step "Развёртывание конфигов (stow)"; fi
    if ! command -v stow >/dev/null 2>&1; then
        step_fail "GNU Stow не установлен (пакет stow)"
        exit 1
    fi

    if ((${#PKGS[@]} == 0)); then
        for d in "$DOTFILES_DIR"/*/; do
            [[ -d "$d" ]] || continue
            d="${d%/}"; d="${d##*/}"
            case "$d" in .*|installer|dotfiles-backup) continue ;; esac
            PKGS+=("$d")
        done
        if ((${#PKGS[@]})); then
            mapfile -t PKGS < <(printf '%s\n' "${PKGS[@]}" | sort)
        fi
        if (( INTERACTIVE )); then
            mapfile -t PKGS < <(choose_items "Пакеты конфигов" "${PKGS[@]}")
        fi
    fi

    BK="$BACKUP_ROOT/stow-$(date +%F_%H%M%S)"

    backup_conflict() {
        local source="$1" rel="$2" dst="$TARGET/$rel"
        [[ -e "$dst" || -L "$dst" ]] || return 0

        if [[ -L "$dst" ]]; then
            local dest_real source_real
            dest_real="$(readlink -f "$dst" 2>/dev/null || true)"
            source_real="$(readlink -f "$source" 2>/dev/null || true)"
            [[ -n "$dest_real" && "$dest_real" == "$source_real" ]] && return 0
        fi

        if (( DRY_RUN )); then
            log "  ${C_DIM}${UI_DRY} резервная копия $dst -> $BK/$rel${C_RESET}"
            return 0
        fi

        mkdir -p "$BK/$(dirname "$rel")"
        mv "$dst" "$BK/$rel"
        BACKED_UP=1
    }

    stow_args=(--no-folding -d "$DOTFILES_DIR" -t "$TARGET")

    for p in "${PKGS[@]}"; do
        [[ -d "$DOTFILES_DIR/$p" ]] || continue

        if (( UNSTOW )); then
            if (( DRY_RUN )); then
                stow -n -v "${stow_args[@]}" -D "$p" 2>&1 | { grep -v '^WARNING: in simulation mode' || true; } || true
            else
                stow "${stow_args[@]}" -D "$p" || die "не удалось удалить ссылки пакета $p"
            fi
            continue
        fi

        # Сначала убираем конфликты на уровне файлов, затем каталоги-симлинки.
        while IFS= read -r -d '' dir; do
            rel="${dir#"$DOTFILES_DIR/$p"/}"
            [[ "$rel" == "$dir" || -z "$rel" ]] && continue
            if [[ -L "$TARGET/$rel" ]]; then
                backup_conflict "$dir" "$rel"
            fi
        done < <(find "$DOTFILES_DIR/$p" -mindepth 1 -type d -print0)

        while IFS= read -r -d '' f; do
            rel="${f#"$DOTFILES_DIR/$p"/}"
            backup_conflict "$f" "$rel"
        done < <(find "$DOTFILES_DIR/$p" -type f -print0)

        if (( DRY_RUN )); then
            stow -n -v "${stow_args[@]}" -R "$p" 2>&1 | { grep -v '^WARNING: in simulation mode' || true; } || true
        else
            stow "${stow_args[@]}" -R "$p" || die "Stow не смог развернуть пакет $p"
        fi
    done
    step_done "конфиги обработаны"
fi

if (( DO_MEDIA && ! UNSTOW )); then
    step "Медиа-папки"
    MEDIA_DIR=""
    if [[ -d "$HOME/storage/downloads" ]]; then
        MEDIA_DIR="$HOME/storage/downloads"
    elif [[ -d /sdcard && -w /sdcard ]]; then
        MEDIA_DIR="/sdcard/Download"
    fi
    if [[ -n "$MEDIA_DIR" ]]; then
        if (( DRY_RUN )); then
            log "  ${C_DIM}${UI_DRY} mkdir -p $MEDIA_DIR/{Anime,Audio,Video}${C_RESET}"
        else
            mkdir -p "$MEDIA_DIR/Anime" "$MEDIA_DIR/Audio" "$MEDIA_DIR/Video" || warn "не удалось создать медиа-папки"
        fi
        step_done "медиа: $MEDIA_DIR"
    else
        step_skip "нет доступа к хранилищу (termux-setup-storage)"
    fi
fi

if (( DO_CHSH && ! UNSTOW )); then
    step "Смена shell на zsh"
    if (( DRY_RUN )); then
        log "  ${C_DIM}${UI_DRY} chsh -s zsh${C_RESET}"
        step_done "запланировано"
    elif ! command -v zsh >/dev/null 2>&1; then
        step_skip "zsh не установлен"
    elif chsh -s zsh 2>/dev/null; then
        step_done "shell: zsh"
    else
        step_skip "chsh не сработал; укажи zsh в ~/.termux/shell"
    fi
fi

_section "Итог"
if ((${#STEP_RESULTS[@]})); then
    for entry in "${STEP_RESULTS[@]}"; do
        IFS='|' read -r status name sec <<<"$entry"
        case "$status" in
            ok)   icon="$UI_OK";   color="$C_GREEN" ;;
            skip) icon="$UI_SKIP"; color="$C_YELLOW" ;;
            *)    icon="$UI_FAIL"; color="$C_RED" ;;
        esac
        log "  ${color}${icon}${C_RESET} ${name} ${C_DIM}${UI_SEP} ${sec}${C_RESET}"
    done
    _rule
fi
_field "Время" "$(_elapsed_since "$TOTAL_START")"
_field "Выполнено" "$DONE"
_field "Пропущено" "$SKIPPED"
_field "Ошибки" "$FAILED"
if (( DO_CONFIGS && BACKED_UP )); then _field "Бэкапы" "$BK"; fi
_rule
