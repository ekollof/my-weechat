# weechat config

Weechat config with:
- Custom buflist layout (two-column: name + hotlist) based on [pascalpoitras/8406501](https://gist.github.com/pascalpoitras/8406501)
- XMPP via [xepher](https://github.com/ekollof/xepher)
- Slack via weeslack-c (`weeslack.so`; not the Python `slack.py`)
- Wallust/pywal integration — colors update automatically on wallpaper change

![WeeChat with wallust theme](weechat.png)

## Install

```sh
./install.sh
```

Then follow the post-install steps printed at the end.

Two scripts, opposite directions:

| Script | Direction | When |
|--------|-----------|------|
| `./export.sh` | live WeeChat → this repo | After changing config in WeeChat (`/set`, `/fset`, buffer layout, etc.) |
| `./install.sh` | this repo → live WeeChat | After editing files here |

**Sync live → repo** (review `git diff`, then commit):

```sh
./export.sh
```

`export.sh` copies conf files and python scripts from your live WeeChat home,
drops stale files removed from live, and scrubs secrets (Slack token, server
accounts, `irc.conf`/`xmpp.conf`/etc.) before writing into `weechat-conf/`.

**Deploy repo → live** (then reload scripts if needed, e.g. `/python reload urlgrab`):

```sh
./install.sh
```

---

## Plugins and scripts

### group_tools (required — do this first)

The buflist layout, powerline status bar, chanmon, and highmon all depend on
`group_tools`. It is not a compiled plugin — it is implemented entirely as
weechat triggers and items from pascalpoitras's config gist.

**Setup:** paste the commands from the gist into weechat. You only need the
sections relevant to this config: `utils_group_tools`, `buflist`, `Bars`
(titlesep/titlenosep/powerline), `chanmon`, and `highmon`. The full gist is at:

> https://gist.github.com/pascalpoitras/8406501

The exported `plugins.conf` and `trigger.conf` already contain the resulting
`plugins.var.group_tools.*` options and trigger definitions — so if you restore
from this export onto a fresh weechat, the options will be present. However,
weechat must have processed the trigger definitions at least once (i.e. the
triggers in `trigger.conf` must load on startup) for the `group_tools` command
and all derived bar items to be active.

**Verify it's working:**

```
/group_tools set buflist section left size 15
```

If that command exists, group_tools is active.

---

### xmpp.so

Compiled C++ plugin for XMPP/Jabber. The `weechat-plugins/xmpp.so` included
here was built for x86_64 Linux. If you are on a different architecture,
rebuild it:

```sh
git clone --depth 1 git@github.com:ekollof/xepher.git
cd xepher
sudo make install-deps   # installs system packages
make
make install             # installs to ~/.local/share/weechat/plugins/
```

**Configure** (in weechat, after plugin loads):

```
/xmpp connect -jid you@your.server -password yourpassword
```

Or use secured data:

```
/secure set xmpp_yourname yourpassword
/set xmpp.account.yourname.jid "you@your.server"
/set xmpp.account.yourname.password "${sec.data.xmpp_yourname}"
/set xmpp.account.yourname.autoconnect on
```

---

### weeslack-c

Compiled Slack plugin (`weeslack.so` in the live `plugins/` directory). It is
**not** shipped in this export — build or copy it locally. Config and token
live in `weeslack.conf`, which is never exported.

Do not also load Python `slack.py` (wee-slack): both connect to the same
workspace and every channel/DM appears twice. `install.py` removes leftover
`slack.py` / `wee_slack.py` from `python/` and `python/autoload/`.

---

### autosort

Keeps buffers sorted automatically. Included in `weechat-python/autosort.py`,
symlinked in `autoload/`.

No extra configuration needed — loads and works automatically.
Source: https://github.com/de-vri-es/weechat-autosort

---

### go.py

Quick buffer switching. Included in `weechat-python/go.py`, symlinked in
`autoload/`. Use `Alt+g` to open the prompt and fuzzy-match any buffer by name.

---

### cmd_help.py

Improved `/help` display. Included in `weechat-python/cmd_help.py`.
Not in autoload — loads manually with `/script load cmd_help.py`.

---

### urlgrab.py

Collects URLs from chat. Included in `weechat-python/urlgrab.py`,
symlinked in `autoload/`.

---

### weechat_debug_socket.py

A two-way debug interface for inspecting and controlling a running weechat
instance from the terminal. Useful for scripting and config work without
restarting weechat.

The script opens a Unix socket at `$XDG_RUNTIME_DIR/weechat/weechat_debug.sock`.
Each connection sends one request, receives one line back, then closes.

**Load it** (in autoload — loads automatically on startup):

```
/script load weechat_debug_socket.py
```

**Three request modes:**

| Prefix | Behavior |
|--------|----------|
| `${...}` | Evaluated with `weechat.string_eval_expression()`, result returned |
| `/` | Executed as a weechat command, returns `ok` |
| `!py ` | Evaluated as a Python expression inside weechat's Python interpreter, result returned |

**Use it** with the included `weechat-cmd` wrapper (installed to `~/.local/bin`):

```sh
# Inspect option values
weechat-cmd '${info:version}'
weechat-cmd '${buflist.format.name}'

# Execute commands
weechat-cmd '/save'
weechat-cmd '/python reload wallust'

# Python expressions — weechat API available as `weechat`
weechat-cmd '!py weechat.info_get("version", "")'
weechat-cmd '!py weechat.config_string(weechat.config_get("buflist.format.name"))'
```

Or directly with `socat`:

```sh
echo '${info:version}' | socat -T 3 - UNIX-CONNECT:/run/user/1000/weechat/weechat_debug.sock
```

**`!py` mode:**

- Expressions return their value: `!py 1 + 1` → `2`
- `print()` output is captured and returned over the socket
- Statements work — tries `eval()` first, falls back to `exec()` on `SyntaxError`
- Semicolons work for simple multi-statement one-liners: `!py x = 42; print(x)`
- For multi-line code, write to a temp file and exec it:

```sh
cat > /tmp/myscript.py << 'EOF'
import weechat
opt = weechat.config_get("buflist.format.name")
print(weechat.config_string(opt))
EOF
weechat-cmd '!py exec(open("/tmp/myscript.py").read())'
```

- **Never use bash `printf` with `\u` Unicode escapes** when passing to socat —
  the chars get mangled before reaching the socket. Construct Unicode strings
  inside the Python code instead.
- The `weechat` module is pre-imported and available in the namespace.

---

## Relay and headless mode

Two ways to expose this config to a client. `relay.conf` stays machine-local
(password, bind, ports) and is never exported.

Default listeners (localhost only). Names are `ipv4.weechat` / `ipv4.api`
because a plain `weechat`/`api` relay with `bind_address=127.0.0.1` and the
default `relay.network.ipv6=on` creates the port option but never binds
(WeeChat then says the relay or port already exists on the next `/relay add`):

| Protocol | Port | Clients |
|----------|------|---------|
| `ipv4.weechat` | `9000` | Glowing Bear, weechat-android, other classic relay UIs |
| `ipv4.api` | `9001` | WeeChat `/remote`, HTTP REST |

Password is stored in `/secure` as `relay_password` and referenced from
`relay.network.password`. Bind is `127.0.0.1` — do not open these ports on a
public interface without TLS + `allowed_ips`.

### Development — running TUI

The TUI WeeChat you already have open can serve the relay:

```sh
weechat-relay enable
weechat-relay status
```

`enable` generates a password on first run (printed once; also
`weechat-relay password`). Rotate with `weechat-relay enable --reset-password`.
`weechat-relay disable` drops the listeners and leaves the password in `/secure`.

Attach a second WeeChat without touching this config (temp home):

```
weechat -t
/remote add local http://127.0.0.1:9001 -password=<relay password>
/remote connect local
```

### General use — headless daemon

`weechat-headless` uses the same XDG home as the TUI. Do **not** run both at
once: they would share `irc.conf` / `xmpp.conf` and double-connect.

`sec.conf` is passphrase-protected. The user unit reads
`~/.config/weechat/headless.env` (mode 600, not in this repo):

```sh
cp systemd/headless.env.example ~/.config/weechat/headless.env
chmod 600 ~/.config/weechat/headless.env
# set WEECHAT_PASSPHRASE=...
```

Then quit the TUI (`/quit`) and start the daemon:

```sh
systemctl --user enable --now weechat-headless.service
weechat-relay status          # debug socket is still autoloaded
journalctl --user -u weechat-headless.service -f
```

SIGHUP on this config is already headless-aware
(`weechat.signal.sighup` reloads in headless, quits in the TUI), so
`systemctl --user reload weechat-headless.service` is `/reload`. That still
crashes `xmpp.so` — prefer `/set` via `weechat-cmd`, or restart the unit.

The unit refuses to start if a process named `weechat` (the TUI) is already
running. To go back to the TUI: `systemctl --user stop weechat-headless.service`
then `weechat`.

Optional: `loginctl enable-linger "$USER"` if the daemon should survive logout.

---

## Wallust integration

Colors update automatically when wallust runs (e.g. after a wallpaper change).

**Requirements:**
- `wallust` installed and configured
- `~/.cache/wal/colors.json` exists (run `wallust run <wallpaper>` at least once)

**How it works:**

`wallust.py` (in `python/autoload/`) reads `~/.cache/wal/colors.json` on load
and polls it every 3 seconds for mtime changes. When the palette changes it
applies colors to chat, bars, powerline segments, buflist hotlist, and
buflist buffer-type colors — all via the weechat config API (no `/set` noise).
It also recalculates xterm-256 indices for palette colors so buflist name colors
stay accurate across theme changes.

**Apply colors manually** (from inside weechat):

```
/wallust
```

---

## Secrets

This repo is **UI and scripts only**. Passwords, tokens, server addresses, and
account details never belong here.

| Stays local only | Shipped in export |
|------------------|-------------------|
| `sec.conf` (encrypted secrets) | `weechat.conf`, `buflist.conf`, `trigger.conf`, … |
| `irc.conf`, `xmpp.conf`, `relay.conf`, `weeslack.conf` | `plugins.conf` (Slack token placeholder only) |
| Real Slack token in `plugins.conf` | Python scripts, `xmpp.so` binary |

**How it works:**

- `export.sh` copies live config, scrubs tokens/account lines, and runs
  `install.py --audit-export` — export fails if secrets slip through.
- `install.py` merges non-secret settings into your machine. It refuses to run
  if the repo contains secrets, never overwrites a real Slack token, and does not
  ship `irc.conf` / `xmpp.conf`.

After install, configure secrets locally in WeeChat:

```
/secure set xmpp_yourname    <xmpp password>
/secure set znc_libera      <znc password>
/secure set relay_password  <relay password>   # or: weechat-relay enable
# Slack token stays in local weeslack.conf (weeslack-c)
```

---

## IRC servers

The exported `irc.conf` is not included — it contains server addresses specific
to a ZNC bouncer setup. Configure your servers manually:

```
/server add libera irc.libera.chat/6697 -tls -autoconnect
/set irc.server.libera.sasl_mechanism plain
/set irc.server.libera.sasl_username "yournick"
/set irc.server.libera.sasl_password "${sec.data.znc_libera}"
```
