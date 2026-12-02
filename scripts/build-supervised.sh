#!/usr/bin/env bash
#
# build-supervised.sh — compila LineageOS 24.0 con descansos y estado en vivo.
#
# Hace tres cosas que `run-build.sh` por sí solo no hace:
#   1. Descanso: pausa la compilación 10 minutos cada hora de trabajo real
#      (SIGSTOP/SIGCONT al grupo de procesos), para que la CPU baje de
#      temperatura y no entre en throttling sostenido.
#   2. Anti-suspensión: mantiene un inhibidor de sleep/idle mientras compila.
#   3. Estado: escribe /tmp/opencode/build-status para que
#      `build-status.sh` y los informes automáticos sepan qué pasa.
#
# Uso:
#   bash build-supervised.sh                 # 60 min activo / 10 min descanso
#   ACTIVE=3600 REST=600 bash build-supervised.sh
#   REST=0 bash build-supervised.sh          # sin descansos
#
# Log del supervisor: /tmp/opencode/build-supervisor.log
# Log del build:      <árbol>/build.log

set -uo pipefail

WORKDIR="${1:-$HOME/android/lineage-24.0}"
JOBS="${JOBS:-4}"
ACTIVE="${ACTIVE:-3600}"   # segundos de trabajo entre descansos
REST="${REST:-600}"        # segundos de descanso
STATUS="${STATUS_FILE:-/tmp/opencode/build-status}"
SLOG="${SUP_LOG:-/tmp/opencode/build-supervisor.log}"
SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "$(dirname "$STATUS")"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$SLOG"; }

# --- no permitir dos builds a la vez ---------------------------------------
if [ -f "$STATUS" ]; then
  # shellcheck disable=SC1090
  if ( . "$STATUS" 2>/dev/null; [ -n "${pgid:-}" ] && kill -0 -- "-$pgid" 2>/dev/null ); then
    log "Ya hay un build en marcha (ver $STATUS). Saliendo."
    exit 1
  fi
fi

STATE="building"
START=$(date +%s)
ACTIVE_SECS=0
TOTAL_ACTIVE=0
RESTED_SECS=0
BPID=""

write_status() {
  {
    echo "state=$STATE"
    echo "started=$START"
    echo "active=$ACTIVE_SECS"
    echo "rested=$RESTED_SECS"
    echo "pgid=${PGID:-$BPID}"
    echo "REST_EVERY=$ACTIVE"
    echo "REST_LEN=$REST"
    echo "jobs=$JOBS"
  } > "$STATUS.tmp" && mv -f "$STATUS.tmp" "$STATUS"
}

write_status

log "== build supervisado: $JOBS jobs, ${ACTIVE}s activo / ${REST}s descanso =="
log "swap: $(awk '/^SwapTotal:/{printf "%.0f GB", $2/1048576}' /proc/meminfo) | RAM: $(awk '/^MemTotal:/{printf "%.0f GB", $2/1048576}' /proc/meminfo)"

# --- lanzar el build en su propio grupo de procesos -----------------------
# systemd-inhibit impide que el portátil se suspenda mientras dure el build.
setsid systemd-inhibit \
  --what=sleep:idle \
  --who="lineage-build" \
  --why="Compilando LineageOS 24.0 para a9y18qlte" \
  bash "$SCRIPTS/run-build.sh" "$WORKDIR" "$JOBS" &
BPID=$!

sleep 3
PGID=$(ps -o pgid= -p "$BPID" 2>/dev/null | tr -d ' ')
PGID="${PGID:-$BPID}"
write_status
log "build lanzado: pid=$BPID pgid=$PGID"

# --- bucle de supervisión --------------------------------------------------
# `kill -0` da éxito también con procesos zombis, así que se mira el estado
# real en /proc (campo 3: R/S/D/Z).
alive() {
  [ -r "/proc/$BPID/stat" ] || return 1
  st=$(sed 's/.*) //' "/proc/$BPID/stat" 2>/dev/null | awk '{print $1}')
  [ "$st" != "Z" ]
}

while alive; do
  sleep 30
  alive || break

  [ "$STATE" = "resting" ] && continue

  ACTIVE_SECS=$((ACTIVE_SECS + 30))
  TOTAL_ACTIVE=$((TOTAL_ACTIVE + 30))
  write_status

  if [ "$ACTIVE" -gt 0 ] && [ "$ACTIVE_SECS" -ge "$ACTIVE" ]; then
    STATE="resting"; write_status
    log "DESCANSO: pausando pgid $PGID durante ${REST}s (temp: $(sensors 2>/dev/null | awk '/Tctl/{print $2; exit}'))"
    kill -STOP -- "-$PGID" 2>/dev/null || log "aviso: no pude pausar el grupo $PGID"
    sleep "$REST"
    RESTED_SECS=$((RESTED_SECS + REST))
    kill -CONT -- "-$PGID" 2>/dev/null
    log "reanudado (temp: $(sensors 2>/dev/null | awk '/Tctl/{print $2; exit}'))"
    STATE="building"; ACTIVE_SECS=0; write_status
  fi
done

wait "$BPID" 2>/dev/null
rc=$?

ZIP=$(ls "$WORKDIR"/out/target/product/a9y18qlte/lineage-24.0-*-UNOFFICIAL-a9y18qlte.zip 2>/dev/null | tail -1)
if [ "$rc" -eq 0 ] && [ -n "$ZIP" ]; then
  STATE="done"
  log "== BUILD OK: $ZIP =="
else
  STATE="failed"
  log "== BUILD FALLÓ (rc=$rc); últimas líneas: =="
  grep -E "^(FAILED|error:|\*\*\*)" "$WORKDIR/build.log" 2>/dev/null | tail -5 | tee -a "$SLOG"
fi
write_status
ACTIVE_SECS=$TOTAL_ACTIVE
write_status
log "== fin: activo $((TOTAL_ACTIVE/60)) min, descanso $((RESTED_SECS/60)) min =="
exit "$rc"
