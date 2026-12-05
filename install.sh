#!/usr/bin/env bash
# Полная установка Termux-дотфайлов: пакеты, oh-my-zsh, конфиги (GNU Stow), медиа-папки.
#
#   ./install.sh [--dry-run] [--dir DIR] [--target DIR] [--backup-root DIR] [пакеты...]
#   ./install.sh --unstow [--dir DIR] [--target DIR] [пакеты...]
#
# По умолчанию пакеты конфигов берутся из каталогов верхнего уровня этого репозитория.
# Конфликтующие файлы не удаляются: они переносятся в backup-root.
set -euo pipefail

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
  --skip-media           не создавать медиа-папки в /sdcard/Download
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
    DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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
    local c_reset='' c_bold='' c_dim='' c_green='' c_cyan=''
    local arrow='>' ok='x' off='.'
    if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
        c_reset=$'\033[0m'; c_bold=$'\033[1m'; c_dim=$'\033[2m'
        c_green=$'\033[32m'; c_cyan=$'\033[36m'
        if [[ "${TERM:-}" == *256color* || "${COLORTERM:-}" == truecolor ]]; then
            c_green=$'\033[38;5;84m'; c_cyan=$'\033[38;5;45m'
        fi
    fi
    case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
        *UTF-8*|*utf8*|*UTF8*) arrow='›'; ok='✓'; off='·' ;;
    esac
    for i in "${!raw[@]}"; do
        item="${raw[i]}"
        if [[ "$item" == '!'* ]]; then item="${item#!}"; on[i]=0; else on[i]=1; fi
        names[i]="$item"
        (( ${#item} > width )) && width=${#item}
    done
    while true; do
        printf '  %s%s%s %s%s%s\n' "$c_cyan" "$arrow" "$c_reset" "$c_bold" "$title" "$c_reset" >&2
        for i in "${!names[@]}"; do
            if [[ ${on[i]} == 1 ]]; then mark=$ok; mark_color=$c_green; else mark=$off; mark_color=$c_dim; fi
            printf '    %s%2d)%s %-*s  %s%s%s\n' \
                "$c_cyan" "$((i + 1))" "$c_reset" "$width" "${names[i]}" \
                "$mark_color" "$mark" "$c_reset" >&2
        done
        printf '  %s%s%s %sНомера через пробел переключают; a — все, n — ничего, Enter — применить:%s ' \
            "$c_cyan" "$arrow" "$c_reset" "$c_dim" "$c_reset" >&2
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
                        printf '    %sПропускаю: %s%s\n' "$c_dim" "$tok" "$c_reset" >&2
                    fi
                done
                ;;
        esac
    done
    for i in "${!names[@]}"; do [[ ${on[i]} == 1 ]] && selected+=("${names[i]}"); done
    if ((${#selected[@]})); then
        printf '  %s%s%s %sВыбрано:%s %s\n' "$c_cyan" "$arrow" "$c_reset" "$c_dim" "$c_reset" "${selected[*]}" >&2
        printf '%s\n' "${selected[@]}"
    else
        printf '  %s%s%s %sНичего не выбрано%s\n' "$c_cyan" "$arrow" "$c_reset" "$c_dim" "$c_reset" >&2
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

PKGLIST="$DOTFILES_DIR/pkglists/.config/pkglist_termux.txt"
if (( DO_PKGS && ! UNSTOW )) && [[ -f "$PKGLIST" ]]; then
    if command -v pkg >/dev/null 2>&1; then
        TERMUX_PKGS=()
        while IFS= read -r line; do
            line="${line%%#*}"
            for w in $line; do TERMUX_PKGS+=("$w"); done
        done < "$PKGLIST"
        if ((${#TERMUX_PKGS[@]})); then
            if (( DRY_RUN )); then
                printf 'dry-run: pkg update -y && pkg install -y %s\n' "${TERMUX_PKGS[*]}"
            else
                pkg update -y || { echo "install.sh: pkg update не удался" >&2; exit 1; }
                pkg install -y "${TERMUX_PKGS[@]}" || { echo "install.sh: pkg install не удался" >&2; exit 1; }
            fi
        fi
    else
        echo "install.sh: pkg не найден, пропускаю установку пакетов Termux" >&2
    fi
fi

if (( DO_OMZ && ! UNSTOW )); then
    OMZ_DIR="$HOME/.oh-my-zsh"
    PLUGINS_DIR="${ZSH_CUSTOM:-$OMZ_DIR/custom}/plugins"
    if [[ ! -d "$OMZ_DIR" ]]; then
        if (( DRY_RUN )); then
            printf 'dry-run: установка oh-my-zsh\n'
        else
            RUNZSH=no KEEP_ZSHRC=yes CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended || {
                echo "install.sh: не удалось установить oh-my-zsh" >&2
                exit 1
            }
        fi
    fi
    for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
        [[ -d "$PLUGINS_DIR/$plugin" ]] && continue
        if (( DRY_RUN )); then
            printf 'dry-run: git clone %s\n' "$plugin"
        else
            git clone --depth=1 "https://github.com/zsh-users/$plugin.git" "$PLUGINS_DIR/$plugin" || {
                echo "install.sh: не удалось клонировать $plugin" >&2
                exit 1
            }
        fi
    done
fi

BK=""
BACKED_UP=0

if (( DO_CONFIGS )); then
    if ! command -v stow >/dev/null 2>&1; then
        echo "install.sh: GNU Stow не установлен (пакет stow)" >&2
        exit 1
    fi

    if ((${#PKGS[@]} == 0)); then
        mapfile -t PKGS < <(find "$DOTFILES_DIR" -maxdepth 1 -mindepth 1 -type d ! -name '.*' ! -name 'installer' ! -name 'dotfiles-backup' -printf '%f\n' | sort)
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
            printf 'dry-run: резервная копия %s -> %s/%s\n' "$dst" "$BK" "$rel"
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
                stow -n -v "${stow_args[@]}" -D "$p" 2>&1 | { grep -v '^WARNING: in simulation mode' || true; }
            else
                stow "${stow_args[@]}" -D "$p" || {
                    echo "install.sh: не удалось удалить ссылки пакета $p" >&2
                    exit 1
                }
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
            stow -n -v "${stow_args[@]}" -R "$p" 2>&1 | { grep -v '^WARNING: in simulation mode' || true; }
        else
            stow "${stow_args[@]}" -R "$p" || {
                echo "install.sh: Stow не смог развернуть пакет $p" >&2
                (( BACKED_UP )) && echo "install.sh: конфликты сохранены в $BK" >&2
                exit 1
            }
        fi
    done
fi

if (( DO_MEDIA && ! UNSTOW )); then
    if [[ -d /sdcard && -w /sdcard ]]; then
        if (( DRY_RUN )); then
            printf 'dry-run: mkdir -p /sdcard/Download/{Anime,Audio,Video}\n'
        else
            mkdir -p /sdcard/Download/Anime /sdcard/Download/Audio /sdcard/Download/Video || {
                echo "install.sh: не удалось создать медиа-папки, пропускаю" >&2
            }
        fi
    else
        echo "install.sh: нет доступа к /sdcard (выполни termux-setup-storage), пропускаю медиа-папки" >&2
    fi
fi

if (( DO_CHSH && ! UNSTOW )); then
    if (( DRY_RUN )); then
        printf 'dry-run: chsh -s zsh\n'
    else
        chsh -s zsh || { echo "install.sh: не удалось сменить shell на zsh" >&2; exit 1; }
    fi
fi

if (( DO_CONFIGS && BACKED_UP )); then
    echo "готово (резервные копии конфликтов: $BK)"
else
    echo "готово"
fi
