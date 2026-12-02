#!/usr/bin/env bash
#
# Modo autónomo ("modo bat"): la PC se encarga sola del sync, la compilación,
# las pausas y los informes, incluso si se corta la sesión, se agota el límite
# de mensajes o cierras el chat.
#
# Uso:
#   ./auto-build.sh start            # arranca el modo autónomo
#   ./auto-build.sh start --adopt    # espera al sync que ya esté corriendo y sigue
#   ./auto-build.sh status           # informe compacto (no gasta tokens)
#   ./auto-build.sh logs [n]         # últimas n líneas del log (por defecto 40)
#   ./auto-build.sh stop             # detiene todo con orden
#   ./auto-build.sh install-service  # arranca solo tras reiniciar el PC
#   ./auto-build.sh uninstall-service
#
# Qué hace, en orden:
#   1. bloquea suspensión y apagado de pantalla (keep-awake.sh)
#   2. repo sync con reintentos automáticos
#   3. 10 minutos de pausa por cada hora de trabajo (SIGSTOP/SIGCONT)
#   4. WITH_GAPPS=true + lunch lineage_a9y18qlte-user + mka bacon
#   5. deja el zip, el estado y el log en la carpeta .autobuild
#
# Todo el estado vive en $WORKDIR/.autobuild/, así que sobrevive a cierres.

set -uo pipefail

WORKDIR="${WORKDIR:-$HOME/android/lineage-24.0}"
DEVICE="a9y18qlte"
LUNCH="lineage_${DEVICE}-user"
JOBS="${JOBS:-2}"
ACTIVE="${ACTIVE:-3600}"      # segundos trabajando entre pausas
REST="${REST:-600}"           # segundos de pausa
SELF="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPTS="$(dirname "$SELF")"
KEEP_AWAKE="$SCRIPTS/keep-awake.sh"

STATE="$WORKDIR/.autobuild"
LOG="$STATE/auto-build.log"
REPORT="$STATE/ESTADO.txt"
STOPFILE="$STATE/stop"
DONE_LOCK="$STATE/supervisor.pid"
ADOPT_PIDFILE="$STATE/adopt.pid"

mkdir -p "$STATE"

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG"
}

notify() {
  command -v notify-send >/dev/null && notify-send -a "LineageOS 24.0" "a9y18qlte" "$*" 2>/dev/null
  log "AVISO: $*"
}

supervisor_alive() {
  [ -f "$DONE_LOCK" ] && kill -0 "$(cat "$DONE_LOCK")" 2>/dev/null
}

# ---------------------------------------------------------------- fases

# Lanza un cuerpo de shell en su propia sesión/grupo de procesos.
# Deja el pid en $STATE/active.pid (== PGID) y el código de salida en $STATE/rc.
run_phase() {
  local label="$1" body="$2"
  rm -f "$STATE/rc" "$STATE/active.pid"
  log "== FASE: $label =="
  setsid bash -c "cd '$WORKDIR' || exit 99
echo \$\$ > '$STATE/active.pid'
$body
echo \$? > '$STATE/rc'" >>"$LOG" 2>&1 &

  local i=0
  while [ ! -s "$STATE/active.pid" ] && [ "$i" -lt 30 ]; do sleep 1; i=$((i+1)); done
  local pid; pid="$(cat "$STATE/active.pid" 2>/dev/null || echo "")"
  if [ -z "$pid" ]; then
    log "ERROR: no arrancó la fase $label"
    echo 1 >"$STATE/rc"
    return 1
  fi
  echo "$pid" >"$STATE/pgid"

  while kill -0 "$pid" 2>/dev/null; do
    sleep 20
    if [ -f "$STOPFILE" ]; then
      log "stop solicitado: terminando $label (PGID $pid)"
      kill -TERM -- "-$pid" 2>/dev/null
      sleep 10
      kill -KILL -- "-$pid" 2>/dev/null
      return 130
    fi
  done
  sleep 1
  local rc; rc="$(cat "$STATE/rc" 2>/dev/null || echo 1)"
  rm -f "$STATE/pgid"
  log "== FIN $label (código $rc) =="
  return "$rc"
}

phase_sync() {
  run_phase "repo sync" \
    "export PATH=\"\$HOME/bin:\$PATH\"; repo sync -c -j$JOBS --force-sync --no-clone-bundle --no-tags"
}

phase_adopt() {
  local pidfile="${1:-$ADOPT_PIDFILE}"
  local pid; pid="$(cat "$pidfile" 2>/dev/null || echo "")"
  [ -z "$pid" ] && return 0
  kill -0 "$pid" 2>/dev/null || return 0
  echo "$pid" >"$STATE/pgid"
  log "adoptando el sync en curso (pid $pid)"
  while kill -0 "$pid" 2>/dev/null; do
    sleep 30
    [ -f "$STOPFILE" ] && return 130
  done
  rm -f "$STATE/pgid"
  log "el sync adoptado terminó"
  return 0
}

phase_build() {
  run_phase "build (lunch + mka bacon)" \
    "export WITH_GAPPS=true
source build/envsetup.sh >/dev/null
lunch $LUNCH
mka bacon -j$JOBS"
}

# ---------------------------------------------------------------- pausas

start_pauser() {
  ( # subproceso: pausa 10 min cada hora lo que esté en $STATE/pgid
    local acc=0
    while supervisor_alive; do
      sleep 60
      acc=$((acc+60))
      [ -f "$STOPFILE" ] && exit 0
      if [ "$acc" -ge "$ACTIVE" ]; then
        local pg; pg="$(cat "$STATE/pgid" 2>/dev/null || echo "")"
        if [ -n "$pg" ] && kill -0 -- "-$pg" 2>/dev/null; then
          log "DESCANSO: pausando PGID $pg durante ${REST}s"
          kill -STOP -- "-$pg" 2>/dev/null
          sleep "$REST"
          kill -CONT -- "-$pg" 2>/dev/null
          log "reanudado PGID $pg"
        fi
        acc=0
      fi
    done
  ) &
  echo $! >"$STATE/pauser.pid"
}

# ---------------------------------------------------------------- informe

write_report() {
  local ph="desconocida" pid stat="" sizes mem swap disk comps last
  if supervisor_alive; then ph="activa"; else ph="parada"; fi

  pid="$(cat "$STATE/active.pid" 2>/dev/null || echo "")"
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    stat="$(ps -p "$pid" -o stat= | tr -d ' ')"
  fi

  sizes="$(cd "$WORKDIR" && du -sh .repo . 2>/dev/null | tr '\n' ' ')"
  mem="$(free -h | sed -n 2p | awk '{print $3"/"$2}')"
  swap="$(free -h | sed -n 3p | awk '{print $3"/"$2}')"
  disk="$(df -h / | tail -1 | awk '{print $4}')"

  comps=""
  for p in device/samsung/$DEVICE kernel/samsung/$DEVICE vendor/samsung/$DEVICE vendor/gapps; do
    if [ -d "$WORKDIR/$p" ]; then comps+="$(basename "$p")=ok "; else comps+="$(basename "$p")=--- "; fi
  done

  last="$(tail -n 3 "$LOG" 2>/dev/null | sed 's/^/  /')"

  {
    echo "===== LineageOS 24.0 / $DEVICE ====="
    echo "actualizado : $(date '+%Y-%m-%d %H:%M:%S')"
    echo "supervisor  : $ph $(cat "$DONE_LOCK" 2>/dev/null)"
    echo "pausa       : $([ "${stat#T}" != "$stat" ] && echo 'SÍ (detenido)' || echo 'no')  [stat=${stat:-n/a}]"
    echo "fase        : $(grep -o 'FASE: .*' "$LOG" 2>/dev/null | tail -1)"
    echo "sync ok     : $([ -f "$STATE/sync.ok" ] && echo sí || echo no)"
    echo "build ok    : $([ -f "$STATE/build.ok" ] && echo sí || echo no)"
    echo "tamaños     : $sizes"
    echo "ram/swap    : $mem | $swap"
    echo "disco libre : $disk"
    echo "componentes : $comps"
    echo "zip         : $(ls -lh "$WORKDIR"/out/target/product/$DEVICE/*.zip 2>/dev/null | tail -1 || echo 'aún no')"
    echo "--- últimas líneas ---"
    echo "$last"
  } >"$REPORT"
}

status() {
  write_report
  cat "$REPORT"
}

# ---------------------------------------------------------------- arranque

supervise() {
  echo $$ >"$DONE_LOCK"
  trap 'log "supervisor terminando"; rm -f "$DONE_LOCK"' EXIT
  log "===== modo autónomo iniciado (pid $$) ====="
  log "workdir=$WORKDIR jobs=$JOBS pausa=${ACTIVE}s/${REST}s"

  [ -x "$KEEP_AWAKE" ] && "$KEEP_AWAKE" start >>"$LOG" 2>&1
  start_pauser

  if [ -f "$STATE/adopt.pid" ] && [ -z "$(cat "$STATE/adopt.pid.done" 2>/dev/null)" ]; then
    phase_adopt || { log "stop durante adopción"; exit 0; }
    echo done >"$STATE/adopt.pid.done"
  fi

  # --- sync con reintentos
  local n=1
  while [ "$n" -le "$SYNC_RETRIES" ]; do
    if [ -f "$STATE/sync.ok" ]; then break; fi
    log "sync intento $n/$SYNC_RETRIES"
    phase_sync
    local rc=$?
    if [ "$rc" -eq 0 ]; then touch "$STATE/sync.ok"; break; fi
    [ "$rc" -eq 130 ] && exit 0
    log "sync falló (código $rc); reintento en 60 s"
    n=$((n+1)); sleep 60
  done
  if [ ! -f "$STATE/sync.ok" ]; then
    notify "El sync falló $SYNC_RETRIES veces. Revisa $LOG"
    exit 1
  fi
  log "sync completado"

  # --- build con un reintento
  n=1
  while [ "$n" -le 2 ]; do
    [ -f "$STATE/build.ok" ] && break
    log "build intento $n/2"
    phase_build
    local rc=$?
    if [ "$rc" -eq 0 ]; then touch "$STATE/build.ok"; break; fi
    [ "$rc" -eq 130 ] && exit 0
    log "build falló (código $rc)"
    n=$((n+1))
  done

  write_report
  if [ -f "$STATE/build.ok" ]; then
    notify "COMPILACIÓN TERMINADA. $(ls -lh "$WORKDIR"/out/target/product/$DEVICE/*.zip 2>/dev/null | tail -1)"
  else
    notify "La compilación falló. Revisa $LOG"
  fi
  rm -f "$STATE/stop"
  log "===== modo autónomo finalizado ====="
}

cmd_start() {
  local adopt="$1"
  if supervisor_alive; then
    echo "ya está activo (pid $(cat "$DONE_LOCK"))"
    return 0
  fi
  if [ ! -d "$WORKDIR/.repo" ]; then
    echo "ERROR: $WORKDIR no parece un árbol de repo (falta .repo)"
    return 1
  fi
  rm -f "$STOPFILE" "$STATE/adopt.pid.done"
  if [ "$adopt" = "adopt" ]; then
    local p; p="$(pgrep -f "repo sync" | head -1)"
    if [ -n "$p" ]; then echo "$p" >"$STATE/adopt.pid"; echo "adoptando pid $p"; else
      echo "no hay sync en curso; se hará uno nuevo"; rm -f "$STATE/adopt.pid"
    fi
  fi
  setsid nohup bash "$SELF" _supervise >>"$LOG" 2>&1 &
  sleep 2
  if supervisor_alive; then
    echo "modo autónomo ACTIVO (pid $(cat "$DONE_LOCK"))"
    echo "log:    $LOG"
    echo "estado: $REPORT"
  else
    echo "ERROR: no arrancó; mira $LOG"
    return 1
  fi
}

cmd_stop() {
  touch "$STOPFILE"
  local pg; pg="$(cat "$STATE/pgid" 2>/dev/null || echo "")"
  [ -n "$pg" ] && { kill -CONT -- "-$pg" 2>/dev/null; kill -TERM -- "-$pg" 2>/dev/null; }
  if supervisor_alive; then
    kill "$(cat "$DONE_LOCK")" 2>/dev/null
    sleep 2
  fi
  [ -f "$STATE/pauser.pid" ] && kill "$(cat "$STATE/pauser.pid")" 2>/dev/null
  [ -x "$KEEP_AWAKE" ] && "$KEEP_AWAKE" stop >/dev/null 2>&1
  echo "detenido"
}

cmd_service() {
  local dir="$HOME/.config/systemd/user"
  mkdir -p "$dir"
  cat >"$dir/a9-build.service" <<EOF
[Unit]
Description=LineageOS 24.0 build autónomo (a9y18qlte)
After=network-online.target

[Service]
Type=forking
ExecStart=/usr/bin/env bash $SELF start
ExecStop=/usr/bin/env bash $SELF stop
RemainAfterExit=yes
Restart=no

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable a9-build.service
  echo "servicio instalado: arrancará solo al iniciar sesión (systemctl --user start a9-build)"
}

usage() {
  sed -n '5,25p' "$SELF" | sed 's/^# \{0,1\}//'
}

case "${1:-status}" in
  start)             cmd_start "${2:-}" ;;
  _supervise)        SYNC_RETRIES=5; supervise ;;
  stop)              cmd_stop ;;
  status|report)     status ;;
  logs)              tail -n "${2:-40}" "$LOG" ;;
  install-service)   cmd_service ;;
  uninstall-service) systemctl --user disable --now a9-build.service 2>/dev/null; rm -f "$HOME/.config/systemd/user/a9-build.service"; systemctl --user daemon-reload; echo "servicio eliminado" ;;
  *) usage ;;
esac
