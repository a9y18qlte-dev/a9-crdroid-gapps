#!/usr/bin/env bash
#
# Mantiene el equipo despierto mientras dura el build:
#   - bloquea idle y suspensión (systemd-inhibit)
#   - desactiva apagado/atenuado de pantalla y bloqueo en KDE (PowerDevil)
#
# Uso:
#   ./keep-awake.sh start     # activa todo
#   ./keep-awake.sh stop      # desactiva el inhibidor de suspensión
#   ./keep-awake.sh screen-off-on / screen-off-off   # apagado de pantalla KDE
#   ./keep-awake.sh status    # estado
#
# Nota: los ajustes de KDE se guardan en ~/.config/powerdevilrc y
# ~/.config/kscreenlockerrc, así que siguen activos tras reiniciar hasta que
# los vuelvas a poner (o los cambies en Preferencias del Sistema).

set -uo pipefail

PIDFILE="/tmp/opencode/keep-awake.pid"
LOG="/tmp/opencode/keep-awake.log"
KWRITE="$(command -v kwriteconfig6 || command -v kwriteconfig5 || true)"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >>"$LOG"; }

start_inhibit() {
  if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "inhibidor ya activo (pid $(cat "$PIDFILE"))"
    return 0
  fi
  setsid systemd-inhibit \
    --what=idle:sleep:handle-lid-switch \
    --who="LineageOS 24.0 build" \
    --why="Compilando LineageOS 24.0 para a9y18qlte: no suspender" \
    --mode=block \
    sleep infinity >>"$LOG" 2>&1 &
  echo $! >"$PIDFILE"
  sleep 1
  if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
    echo "inhibidor activo (pid $(cat "$PIDFILE"))"
  else
    echo "ERROR: no arrancó; revisa $LOG"
    return 1
  fi
}

screen_off() { # $1 = true|false  (true = permitir que la pantalla se apague)
  local val="$1"
  if [ -z "$KWRITE" ]; then
    echo "aviso: KDE config tool no disponible; salto ajustes de pantalla"
    return 0
  fi
  for profile in AC Battery LowBattery; do
    "$KWRITE" --file powerdevilrc --group "$profile" --group Display --key TurnOffDisplayWhenIdle "$val"
    "$KWRITE" --file powerdevilrc --group "$profile" --group Display --key DimDisplayWhenIdle "$val"
    "$KWRITE" --file powerdevilrc --group "$profile" --group SuspendAndShutdown --key AutoSuspendAction 0
  done
  # Bloqueo de pantalla (KScreenLocker)
  "$KWRITE" --file kscreenlockerrc --group Daemon --key Autolock false
  "$KWRITE" --file kscreenlockerrc --group Daemon --key LockOnResume false
  "$KWRITE" --file kscreenlockerrc --group Daemon --key Timeout 0

  # PowerDevil relee su configuración al reiniciarse
  systemctl --user restart plasma-powerdevil.service 2>/dev/null \
    || { kquitapp6 powerdevil 2>/dev/null; (setsid powerdevil >/dev/null 2>&1 &); }

  # Inhibición de salvapantallas por si PowerDevil la consulta
  if [ "$val" = "false" ] && command -v qdbus6 >/dev/null; then
    qdbus6 org.kde.screensaver /ScreenSaver org.freedesktop.ScreenSaver.Inhibit \
      "LineageOS build" "compilando" >/tmp/opencode/screensaver-inhibit.id 2>/dev/null || true
  fi

  if [ "$val" = "false" ]; then
    echo "pantalla: NO se apaga, NO se atenúa, NO se bloquea"
  else
    echo "pantalla: valores de KDE restaurados (se apaga por inactividad)"
  fi
}

case "${1:-status}" in
  start)
    start_inhibit
    screen_off false
    ;;
  stop)
    if [ -f "$PIDFILE" ]; then
      kill "$(cat "$PIDFILE")" 2>/dev/null
      rm -f "$PIDFILE"
      echo "inhibidor detenido"
    else
      echo "no había inhibidor activo"
    fi
    ;;
  screen-off-on)  screen_off true ;;
  screen-off-off) screen_off false ;;
  status)
    if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
      echo "suspensión: bloqueada (pid $(cat "$PIDFILE"))"
    else
      echo "suspensión: NO bloqueada"
    fi
    if [ -n "$KWRITE" ]; then
      echo "pantalla KDE: TurnOffDisplayWhenIdle=$(kreadconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle --default 'no definido')"
      echo "pantalla KDE: Autolock=$(kreadconfig6 --file kscreenlockerrc --group Daemon --key Autolock --default 'no definido')"
    fi
    ;;
  *)
    echo "uso: $0 {start|stop|screen-off-on|screen-off-off|status}"
    exit 1
    ;;
esac
