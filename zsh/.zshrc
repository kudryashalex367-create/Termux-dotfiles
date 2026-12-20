# Баннер только в интерактивном терминале
if [[ $- == *i* ]]; then
    fastfetch -l android_small
fi

export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME=""

plugins=(git zsh-autosuggestions zsh-syntax-highlighting)

source "$ZSH/oh-my-zsh.sh"

# Путь для пользовательских бинарников
export PATH="$PATH:$HOME/.local/bin"

# ── Медиа (yt-dlp -> /sdcard/Download, автоскан в Галерею) ───────
_media_scan() {
    command -v termux-media-scan >/dev/null 2>&1 && termux-media-scan "$@"
}

# y <url...> — видео в MP4
y() {
    if (($# == 0)); then
        echo "использование: y <url...>" >&2
        return 1
    fi

    yt-dlp \
        -f 'bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/best' \
        --merge-output-format mp4 \
        --embed-metadata \
        --continue \
        --no-overwrites \
        --ignore-errors \
        -P "/sdcard/Download/Video" \
        -o "%(title)s.%(ext)s" \
        --exec "termux-media-scan {} || true" \
        "$@"
}

# ya <url...> — аудио в M4A/Opus с обложкой; SponsorBlock режет рекламу/интро
ya() {
    if (($# == 0)); then
        echo "использование: ya <url...>" >&2
        return 1
    fi

    yt-dlp \
        -f 'ba[ext=opus]/ba[ext=m4a]/ba' \
        --embed-thumbnail \
        --convert-thumbnails jpg \
        --embed-metadata \
        --sponsorblock-remove sponsor,selfpromo,interaction,intro,outro,music_offtopic \
        --continue \
        --no-overwrites \
        --ignore-errors \
        -P "/sdcard/Download/Audio" \
        -o "%(title)s.%(ext)s" \
        --exec "termux-media-scan {} || true" \
        "$@"
}

# nya [номер_первой_серии] <url...> — аниме по сериям в MKV
nya() {
    local current_ep=1
    if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
        current_ep="$1"
        shift
    fi
    if (($# == 0)); then
        echo "использование: nya [номер_серии] <url...>" >&2
        return 1
    fi

    local url
    for url in "$@"; do
        echo -e "\n==> Скачивание серии $current_ep..."

        yt-dlp -f 'bv*+ba/best' \
          --merge-output-format mkv \
          --embed-subs --embed-thumbnail --embed-chapters --embed-metadata \
          --sub-langs 'ru.*,en.*,all' \
          --sponsorblock-remove sponsor,selfpromo,interaction,intro,outro,music_offtopic \
          --fragment-retries infinite --concurrent-fragments 5 --legacy-server-connect \
          --continue --no-overwrites --ignore-errors \
          --downloader aria2c \
          --downloader-args 'aria2c:--console-log-level=warn --summary-interval=0' \
          -P "/sdcard/Download/Anime" \
          -o "Серия_${current_ep}.%(ext)s" \
          --exec "termux-media-scan {} || true" \
          "$url"

        current_ep=$((current_ep + 1))
    done

    echo -e "\n==> Сканирование папки Anime..."
    _media_scan -r "/sdcard/Download/Anime"
}

# Ручной скан глобальной папки Download
alias scan='termux-media-scan -r /sdcard/Download'

alias update='pkg update && pkg upgrade -y && apt autoremove -y && apt clean'

# ── Dotfiles (GNU Stow) ──────────────────────────────────────────
export DOTFILES="$HOME/Termux-dotfiles"
alias dots='cd "$DOTFILES"'
alias config='git -C "$DOTFILES"'

dpush() {
  git -C "$DOTFILES" add -u || return
  local new
  new=$(git -C "$DOTFILES" ls-files --others --exclude-standard)
  if [[ -n $new ]]; then
    echo "⚠ не добавлены новые файлы (config add -- <файл>):"
    echo "$new"
  fi
  git -C "$DOTFILES" commit -m "${1:-Update Termux dotfiles $(date +'%F %H:%M')}" \
    && git -C "$DOTFILES" push -u origin main
}
alias cpush=dpush

cpull() {
  git -C "$DOTFILES" pull --no-rebase origin main \
    && "$DOTFILES/setup.sh" --yes \
    && exec zsh
}

# Промпт Starship (конфиг — ~/.config/starship.toml)
eval "$(starship init zsh)"
