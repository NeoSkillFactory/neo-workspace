![ClawHub](https://img.shields.io/badge/ClawHub-Published-green)

# tmux Skill

Remote-control tmux sessions for interactive CLIs by sending keystrokes and scraping pane output. Designed for macOS and Linux systems with tmux installed.

## Overview

This skill provides two utilities for managing tmux sessions programmatically:

- **find-sessions.sh** -- Discover and list tmux sessions across one or more sockets.
- **wait-for-text.sh** -- Poll a tmux pane until a regex or fixed-string pattern appears, with configurable timeout.

Sessions use an isolated socket convention under `CLAWDBOT_TMUX_SOCKET_DIR` (defaults to `${TMPDIR:-/tmp}/clawdbot-tmux-sockets`) to avoid interfering with the user's normal tmux server.

## Requirements

- `tmux` on PATH
- macOS or Linux (WSL supported on Windows)

## Usage

### Start a session and run a command

```bash
SOCKET_DIR="${CLAWDBOT_TMUX_SOCKET_DIR:-${TMPDIR:-/tmp}/clawdbot-tmux-sockets}"
mkdir -p "$SOCKET_DIR"
SOCKET="$SOCKET_DIR/clawdbot.sock"
SESSION=my-session

tmux -S "$SOCKET" new -d -s "$SESSION" -n shell
tmux -S "$SOCKET" send-keys -t "$SESSION":0.0 -- 'echo hello' Enter
tmux -S "$SOCKET" capture-pane -p -J -t "$SESSION":0.0 -S -200
```

### Find sessions

List sessions on a specific socket:

```bash
./scripts/find-sessions.sh -S "$SOCKET"
```

Scan all sockets in the socket directory:

```bash
./scripts/find-sessions.sh --all
```

Filter sessions by name:

```bash
./scripts/find-sessions.sh -S "$SOCKET" -q "agent"
```

### Wait for text in a pane

Wait for a Python prompt to appear (regex match):

```bash
./scripts/wait-for-text.sh -t my-session:0.0 -p '>>>'
```

Wait for a fixed string with a 30-second timeout:

```bash
./scripts/wait-for-text.sh -t my-session:0.0 -p 'Build complete' -F -T 30
```

### Clean up

```bash
tmux -S "$SOCKET" kill-session -t "$SESSION"
tmux -S "$SOCKET" kill-server
```

## Scripts Reference

### find-sessions.sh

```
Usage: find-sessions.sh [-L socket-name|-S socket-path|-A] [-q pattern]

  -L, --socket       tmux socket name (passed to tmux -L)
  -S, --socket-path  tmux socket path (passed to tmux -S)
  -A, --all          scan all sockets under CLAWDBOT_TMUX_SOCKET_DIR
  -q, --query        case-insensitive substring to filter session names
```

### wait-for-text.sh

```
Usage: wait-for-text.sh -t target -p pattern [options]

  -t, --target    tmux target (session:window.pane), required
  -p, --pattern   regex pattern to look for, required
  -F, --fixed     treat pattern as a fixed string
  -T, --timeout   seconds to wait (integer, default: 15)
  -i, --interval  poll interval in seconds (default: 0.5)
  -l, --lines     number of history lines to inspect (integer, default: 1000)
```

## License

MIT -- see [LICENSE](LICENSE).
