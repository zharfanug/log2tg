# log2tg

Send every new line written to a log file to a Telegram chat, as a systemd service per file (or glob pattern).

```
$ log2tg add app -f /var/log/app.log -k 123456:ABC-your-token -c -1001234567890 -e DEBUG
... INFO : Started log2tg@app: /var/log/app.log -> -1001234567890

$ log2tg ls
NAME  FILE                        CHAT            BATCH  STATE
app   /var/log/app.log            -1001234567890  -      active
web   /var/log/nginx/*error.log   @mychannel      1m     active
```

Lines are not lost: they wait on disk until Telegram accepts them, and log2tg follows log rotation and catches up after a restart. See [Reliability](#reliability).

## Install

System-wide (installs to `/opt/log2tg`, available to all users as `log2tg`):

```sh
curl -fsSL https://github.com/zharfanug/log2tg/releases/latest/download/install.sh | sudo sh
```

Current user only (installs to `~/.local/log2tg`):

```sh
curl -fsSL https://github.com/zharfanug/log2tg/releases/latest/download/install.sh | sh
```

No curl? Use `wget -qO- <url> | sh` instead.

The installer uses the bash build when bash is available and the POSIX `sh` build otherwise, and verifies the download against its published SHA-256 checksum.

Requirements:
- `python3`, version 3.7 or newer. Only the standard library is used: no pip and no virtualenv.
- systemd for services. `-x` works anywhere.

## Usage

```
log2tg add NAME -f FILE -k TOKEN -c CHAT [settings] [-y]
log2tg ls
log2tg rm NAME
log2tg -x NAME
log2tg -x -f FILE -k TOKEN -c CHAT [settings]
```

| Command | Description |
|---|---|
| `add NAME` | Create (or replace) and start service `log2tg@NAME` |
| `ls` | List services and their state |
| `rm NAME` | Stop and remove service `log2tg@NAME`, its settings and saved state |
| `-x NAME` | Run service `NAME` in the foreground, for debugging (stop the service first) |
| `-x` | Run with the settings given, in the foreground (Ctrl-C to stop). Nothing is saved, so a restart starts from new lines |

| Setting | Description |
|---|---|
| `-f FILE` | Log file, or a glob pattern in quotes, e.g. `'/var/log/app/*.log'` |
| `-k TOKEN` | Bot token from [@BotFather](https://t.me/BotFather). `-k -` reads it from stdin, which keeps it out of `ps` and your shell history |
| `-c CHAT` | Chat id (e.g. `-1001234567890`) or `@channelname` |
| `-b INTERVAL` | Collect lines and send them together, every `INTERVAL`: a number with an optional `s`, `m`, `h` or `d`. Default: send at once |
| `-t FORMAT` | Start each line with the time, in this `strftime` format, e.g. `'%Y-%m-%d %H:%M:%S'` |
| `-e PATTERN` | Skip lines matching this regular expression ([Python `re`](https://docs.python.org/3/library/re.html)) |
| `-p PREFIX` | Start each line with this text |
| `-y` | `add`: replace an existing `NAME` without asking |

| Option | Description |
|---|---|
| `-U` | Update to the latest release, and restart running log2tg services on the new version |
| `-v`, `--version` | Show version |
| `-h`, `--help` | Show help |

`NAME` may contain letters, digits, `_` and `-`.

A forwarded line looks like `PREFIXTIME: line`. The `: ` is only added when `-p` or `-t` is set; with neither, the line is sent as it is. With `-b`, the lines collected in the interval go out in one message.

### System and user services

- **As root:** `add` creates a system service. Its settings are in `/opt/log2tg/conf`, readable by root only, since they hold the bot token. Logs: `journalctl -u log2tg@NAME`.
- **As any other user:** `add` creates a user service (`systemctl --user`). Its settings are in `~/.local/log2tg/conf`. Logs: `journalctl --user -u log2tg@NAME`.

User services stop when you log out, and don't start at boot, unless lingering is enabled for your user:

```sh
sudo loginctl enable-linger $USER
```

### Examples

```sh
# try it in the foreground first
log2tg -x -f /var/log/app.log -k - -c -1001234567890 < token.txt

# a service; the token comes from a file instead of the command line
sudo log2tg add app -f /var/log/app.log -k - -c -1001234567890 < token.txt

# all nginx error logs, collected for a minute, without "client closed" noise
sudo log2tg add web -f '/var/log/nginx/*error.log' -k - -c @mychannel -b 1m -e 'client closed' < token.txt

# timestamp and a label on every line
sudo log2tg add db -f /var/log/postgresql/postgresql-16-main.log -k - -c -1001234567890 \
  -t '%H:%M:%S' -p '[db] ' < token.txt

log2tg ls
journalctl -u log2tg@app -f     # follow its log
sudo log2tg rm app
```

To change a service's settings, run `add` with the same `NAME` again.

## Reliability

- **Nothing read is lost.** Lines are kept on disk until Telegram accepts them, through network outages, Telegram errors and restarts. If Telegram is unreachable for a long time, log2tg keeps up to 20 000 waiting lines; beyond that it drops the oldest and says in the chat how many it dropped.
- **Log rotation.**
  - Rename (logrotate's default): the rest of the old file is read to the end, then the new file is read from its start.
  - `copytruncate`: noticed, and the file is read again from its start.
- **Restarts.** A service continues where it stopped, including lines written while it was stopped. That holds even when the file was rotated in the meantime, as long as the old file is still in the same folder and not compressed yet.
- **Glob patterns.** Files that appear later are picked up and read from their first line.
- **First start.** A new service sends only lines written after it starts, not what was already in the file.
- **Telegram limits.** Long messages are split at Telegram's 4096-character limit. Rate limits (`429`) are respected. If a group is upgraded to a supergroup, log2tg follows its new chat id; update it with `add`.
- **Hard crash.** After a hard crash (power loss, `kill -9`), lines from the last couple of seconds may be sent twice, never lost.

Link previews are turned off, so a URL in a log line doesn't produce a preview card.

## Getting a bot token and chat id

1. Create a bot with [@BotFather](https://t.me/BotFather). It gives you a token like `123456789:AAExample-Token`.
2. Add the bot to the group or channel you want to post to. For a channel, make it an admin.
3. Post any message in that chat.
4. Get the chat id:
   ```sh
   curl -s "https://api.telegram.org/bot<TOKEN>/getUpdates"
   ```
   Look for `"chat":{"id": ...}` in the response. Groups and channels have negative ids, e.g. `-1001234567890`. A public channel can also be given as `@channelname`.

## Update

```sh
sudo log2tg -U   # system-wide install
log2tg -U        # current-user install
```

Running services of the user who updates are restarted on the new version automatically.

## Uninstall

```sh
sudo log2tg rm NAME                                 # for each service, see: log2tg ls
sudo rm -rf /opt/log2tg /usr/local/bin/log2tg       # system-wide
rm -rf ~/.local/log2tg                              # current user
```

## License

[GPL-3.0-or-later](LICENSE)
