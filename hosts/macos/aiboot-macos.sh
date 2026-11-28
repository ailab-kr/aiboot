#!/bin/sh
# aiboot on macOS: run llama-server (Metal) as a launchd user agent.
#
#   aiboot-macos.sh install --server <llama-server> --model <model.gguf> [--port 8080] [--ctx 8192]
#   aiboot-macos.sh status
#   aiboot-macos.sh uninstall
#
# install writes ~/Library/LaunchAgents/kr.ailab.aiboot.llama-server.plist and
# starts the agent; it starts again at every login until uninstall. The
# server listens on 127.0.0.1 only. Logs go to ~/Library/Logs/aiboot.
# Nothing here needs administrator rights.
set -eu
LABEL=kr.ailab.aiboot.llama-server
HERE=$(cd "$(dirname "$0")" && pwd)
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOGDIR="$HOME/Library/Logs/aiboot"
DOMAIN="gui/$(id -u)"

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
abspath() { (cd "$(dirname "$1")" && printf '%s/%s\n' "$(pwd)" "$(basename "$1")"); }
loaded() { launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; }
# bootout returns before the agent is gone: wait (up to 10 s) until it is
unload() {
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
  i=0; while loaded && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
  if loaded; then echo "aiboot: the agent is still registered after 10 s" >&2; return 1; fi
}

cmd=${1:-}; [ -n "$cmd" ] || usage; shift
case "$cmd" in
install)
  SERVER=""; MODEL=""; PORT=8080; CTX=8192
  while [ $# -gt 0 ]; do
    case "$1" in
      --server) SERVER=$2; shift 2 ;;
      --model) MODEL=$2; shift 2 ;;
      --port) PORT=$2; shift 2 ;;
      --ctx) CTX=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  [ -x "$SERVER" ] || { echo "aiboot: --server must be an executable llama-server" >&2; exit 1; }
  [ -f "$MODEL" ] || { echo "aiboot: --model not found: $MODEL" >&2; exit 1; }
  case "$PORT$CTX" in *[!0-9]*) echo "aiboot: --port and --ctx must be numbers" >&2; exit 1 ;; esac
  if loaded; then unload; fi
  mkdir -p "$LOGDIR" "$(dirname "$PLIST")"
  # paths may contain any character but a newline; "|" and "&" are escaped for sed
  esc() { printf '%s' "$1" | sed -e 's/[|&\\]/\\&/g'; }
  sed -e "s|@SERVER@|$(esc "$(abspath "$SERVER")")|" -e "s|@MODEL@|$(esc "$(abspath "$MODEL")")|" \
      -e "s|@LOGDIR@|$(esc "$LOGDIR")|" -e "s|@PORT@|$PORT|" -e "s|@CTX@|$CTX|" \
      -e "s|@ALIAS@|$(esc "$(basename "$MODEL" .gguf)")|" \
      "$HERE/aiboot.llama-server.plist.template" > "$PLIST"
  plutil -lint "$PLIST" >/dev/null
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "aiboot: installed, http://127.0.0.1:$PORT (logs: $LOGDIR)"
  ;;
status)
  if loaded; then
    pid=$(launchctl print "$DOMAIN/$LABEL" | sed -n 's/^[[:space:]]*pid = //p' | head -1)
    port=$(sed -n 's/.*<string>--port<\/string><string>\([0-9]*\)<\/string>.*/\1/p' "$PLIST" 2>/dev/null | head -1)
    echo "aiboot: registered${pid:+, running as pid $pid}${port:+, port $port}"
  else
    echo "aiboot: not registered"
  fi
  ;;
uninstall)
  if loaded; then unload; fi
  rm -f "$PLIST"
  echo "aiboot: uninstalled (logs kept in $LOGDIR)"
  ;;
*) usage ;;
esac
