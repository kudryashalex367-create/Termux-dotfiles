# ʕ•ᴥ•ʔ Termux Dotfiles

> *"UNIX in your pocket."* — минималистичная CLI и медиа-среда для Android (Termux) в стиле десктопного репозитория `dotfiles`.

## (•̀ᴗ•́)و Что внутри

- **Zsh** + Oh My Zsh (`zsh-autosuggestions`, `zsh-syntax-highlighting`)
- **Starship** — промпт в палитре Obsidian Violet
- **Fastfetch** — компактный баннер для Android
- **yt-dlp** — 8-поточный `aria2c` + медиа-алиасы с автосканом в Галерею
- **GNU Stow** — конфиги как независимые пакеты
- **`setup.sh`** — идемпотентный установщик с `--dry-run`, бэкапом конфликтов и сводкой

## (⌐■_■) Структура

```
Termux-dotfiles/
├── setup.sh                     # Установщик (пакеты, omz, Stow, медиа)
├── installer/lib/ui.sh          # Общий визуальный слой (из десктопного репо)
├── zsh/.zshrc                   # Shell, плагины, медиа-алиасы, dotfiles-команды
├── starship/.config/starship.toml
├── fastfetch/.config/fastfetch/config.jsonc
├── yt-dlp/.config/yt-dlp/config
├── pkglists/.config/pkglist_termux.txt  # Единственный источник списка пакетов
└── LICENSE
```

## (ง •̀_•́)ง Установка

```bash
termux-setup-storage
pkg update -y && pkg install -y git
git clone https://github.com/kudryashalex367-create/Termux-dotfiles.git ~/Termux-dotfiles
cd ~/Termux-dotfiles
chmod +x setup.sh
./setup.sh
```

Без флагов `setup.sh` покажет план и спросит подтверждение. Для неинтерактивной установки — `./setup.sh --yes`.

| Флаг | Действие |
| :-- | :-- |
| `--dry-run` | показать действия, ничего не менять |
| `--yes` / `-y` | без вопросов |
| `--skip-packages` | не ставить пакеты Termux |
| `--skip-omz` | не ставить oh-my-zsh и плагины |
| `--skip-configs` | не разворачивать Stow |
| `--skip-media` | не создавать медиа-папки |
| `--chsh` | сменить shell на zsh |
| `--unstow` | снять ссылки Stow |

Примеры:

```bash
./setup.sh --dry-run
./setup.sh --skip-packages --skip-omz --skip-media
./setup.sh --unstow
```

Конфликтующие файлы не удаляются: они переносятся в `~/dotfiles-backup/stow-<дата>/` (или `$DOTFILES_BACKUP_ROOT`).

После установки: `exec zsh`.

## (☞ﾟヮﾟ)☞ Медиа-команды

| Команда | Формат | Куда сохраняет |
| :-- | :-- | :-- |
| `y <url>` | MP4 + метаданные | `/sdcard/Download/Video/` |
| `ya <url>` | M4A/Opus + обложка, SponsorBlock | `/sdcard/Download/Audio/` |
| `nya [N] <url...>` | MKV (серии с N), возобновление | `/sdcard/Download/Anime/` |
| `scan` | ручной `termux-media-scan` | `/sdcard/Download/` |
| `update` | `pkg update && pkg upgrade` | — |

Все три медиа-команды после скачивания регистрируют файл через `termux-media-scan`, прерванная закачка продолжается (`--continue`), уже скачанное не перезаписывается.

## (≧▽≦) Управление дотфайлами

```bash
config status                 # git -C ~/Termux-dotfiles status
config diff                   # git -C ~/Termux-dotfiles diff
config add -- <file>          # взять новый файл под контроль

cpush "сообщение"             # add -u + commit + push origin main (алиас dpush)
cpull                         # pull --no-rebase + setup.sh --yes + exec zsh
```

## (︶︹︶) Лицензия

[GNU GPL v3.0](./LICENSE)
