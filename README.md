# ʕ•ᴥ•ʔ Termux Dotfiles

> *"UNIX in your pocket."* — минималистичная CLI и медиа-среда для Android (Termux) в стиле десктопного репозитория `dotfiles`.

<p align="center">
  <img src="./screenshots/fastfetch.jpg" width="360" alt="Fastfetch в Termux">
</p>

## (•̀ᴗ•́)و Что внутри

- **Zsh** + Oh My Zsh (`zsh-autosuggestions`, `zsh-syntax-highlighting`)
- **Starship** — промпт в палитре Obsidian Violet
- **Fastfetch** — компактный баннер для Android
- **yt-dlp** — 8 параллельных фрагментов + медиа-алиасы с автосканом в Галерею
- **GNU Stow** — конфиги как независимые пакеты
- **`setup.sh`** — идемпотентный установщик с `--dry-run`, живым прогрессом, логом, бэкапом конфликтов, сводкой и пустым `~/.hushlogin`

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
├── screenshots/fastfetch.jpg            # Скриншот Fastfetch в Termux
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
| `--skip-chsh` | не менять shell (по умолчанию ставится zsh) |
| `--unstow` | снять ссылки Stow |

Примеры:

```bash
./setup.sh --dry-run
./setup.sh --skip-packages --skip-omz --skip-media
./setup.sh --unstow
```

Конфликтующие файлы не удаляются: они переносятся в `~/dotfiles-backup/stow-<дата>/` (или `$DOTFILES_BACKUP_ROOT`).

В TTY установщик держит внизу 1–2 обновляемые строки прогресса, как в медиа-командах: верхняя — операция/этап и фаза со счётчиком, нижняя обычным серым — активные пакеты с процентом, скорость, оставшееся время и суммарный размер загрузки; строки перезаписывают друг друга на месте без прокрутки и накопления вывода, выполненные этапы перечислены в итоговой сводке. В non-TTY пишет короткие строки этапов. Полный вывод команд сохраняется в `$PREFIX/tmp/termux-dotfiles-setup.log` (если `PREFIX` не задан — `~/.cache/termux-dotfiles-setup.log`); лог перезаписывается при каждом запуске и не создаётся в `--dry-run`. При ошибке показываются последние строки вывода и путь к логу.

После установки: `exec zsh`.

Проверки без установки:

```bash
./installer/tests/test-setup-ui.sh
./installer/tests/test-media-progress.sh
```

## (☞ﾟヮﾟ)☞ Медиа-команды

| Команда | Формат | Куда сохраняет |
| :-- | :-- | :-- |
| `y <url>` | MP4 + метаданные | `/sdcard/Download/Video/` |
| `ya <url>` | M4A/Opus + обложка, SponsorBlock | `/sdcard/Download/Audio/` |
| `nya [N] <url...>` | MKV (серии с N), возобновление | `/sdcard/Download/Anime/` |
| `scan` | ручной `termux-media-scan` | `/sdcard/Download/` |
| `update` | `pkg update && pkg upgrade` | — |

Все три медиа-команды после скачивания регистрируют файл через `termux-media-scan`, прерванная закачка продолжается (`--continue`), уже скачанное не перезаписывается.

Во время скачивания показываются 1–2 обновляемые строки: этап, текущий ролик/трек/серия (`Серия N` с учётом стартового номера и счётом по переданным URL), процент, скачано/всего, сколько осталось, скорость и ETA, когда доступны. Постобработка (слияние, метаданные, обложки, SponsorBlock) выводится коротким статусом без сетевых метрик. Ошибка одной серии или ссылки не останавливает очередь, а в конце выводится сводка ошибок.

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
