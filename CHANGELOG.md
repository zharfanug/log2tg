# Changelog

## v1.0.1 - 2026-12-24

### Changed
- Help and README examples pass the bot token with `-k -` (read from stdin), so it doesn't show up in `ps` or your shell history. `-k TOKEN` still works.
- Logging to a file (`LOG_TO_FILE=true`) now needs `LOG_FILE` too; there's no default file in `/tmp` any more.

## v1.0.0 - 2026-12-05

Rewrite. Services from earlier versions are not migrated: remove them with
`systemctl [--user] disable --now log2tg@NAME`, delete `~/.log2tg`, and add
them again with `log2tg add`.

### Added
- Install with one command: system-wide to `/opt/log2tg` (linked as `/usr/local/bin/log2tg`) or per user to `~/.local/log2tg`.
- Bash and POSIX `sh` builds; the installer picks one and verifies its SHA-256 checksum.
- `-U` to update; running log2tg services are restarted on the new version.
- Lines wait on disk until Telegram accepts them: nothing is lost when Telegram or the network is down, or when the service restarts.
- Log rotation is followed, both rename and `copytruncate`.
- After a restart, lines written while stopped are sent, also from a file rotated in the meantime.
- Files matching a glob pattern that appear later are read from their first line.
- Telegram rate limits (429) are respected; a group upgraded to a supergroup is followed to its new chat id.
- `-k -` reads the bot token from stdin.
- `-x NAME` runs a configured service in the foreground.
- `ls` shows each service's file, chat, batch interval and state.

### Changed
- Commands are now `add NAME`, `ls` and `rm NAME` (were `-a`, `-l` and `-rm`).
- Options are single letters: `-t` for the time format, `-e` for the exclude pattern, `-p` for the prefix (were `-ts`, `-ge` and `-pre`).
- Needs only `python3` 3.7+ with its standard library: no virtualenv, no pip, no `requests`.
- Settings are stored in `/opt/log2tg/conf` (root) or `~/.local/log2tg/conf`, readable only by their owner (was `~/.log2tg`).
- Messages are split at Telegram's limit without breaking characters, and on line boundaries.
- `rm` no longer asks for confirmation. `add` asks before replacing an existing service, and refuses without `-y` when it can't ask.
- Running `log2tg` without arguments shows help.
