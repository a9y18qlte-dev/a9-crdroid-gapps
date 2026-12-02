#!/usr/bin/env bash
#
# Pausa el proceso del build 10 minutos cada hora (SIGSTOP / SIGCONT).
# Sirve para dar "descanso" a la CPU y evitar saturación sostenida.
#
# Uso:
#   ./rest-cycle.sh <PGID|auto> [segundos_activo] [segundos_descanso]
#
# Ejemplo (1 h activo, 10 min de descanso):
#   ./rest-cycle.sh 10364 3600 600
#
# Con "auto" busca en cada ciclo el grupo del repo sync / mka / ninja activo,
# así sobrevive a reinicios entre pasadas de sync.
#
# Se detiene solo cuando no hay build durante WAIT segundos, o al crear
# el fichero /tmp/opencode/rest-cycle.stop

set -uo pipefail

PGID="${1:?falta el PGID}"
ACTIVE="${2:-3600}"
REST="${3:-600}"
WAIT="${WAIT:-1800}"
LOG="${LOG:-/tmp/opencode/rest-cycle.log}"
STOP_FILE="/tmp/opencode/rest-cycle.stop"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

resolve_pgid() {
  if [ "$PGID" = "auto" ]; then
    ps -eo pgid,cmd | grep -E "[m]ain\.py .*-- sync|[n]inja|[m]ka" \
      | awk '{print $1}' | sort -u | head -1
  else
    echo "$PGID"
  fi
}

# 0 = hay build, 1 = pasó WAIT sin build, 2 = stop solicitado
wait_target() {
  local waited=0
  while [ "$waited" -lt "$WAIT" ]; do
    [ -e "$STOP_FILE" ] && return 2
    [ -n "$(resolve_pgid)" ] && return 0
    sleep 30
    waited=$((waited + 30))
  done
  return 1
}

log "rest-cycle iniciado: PGID=$PGID activo=${ACTIVE}s descanso=${REST}s tolerancia=${WAIT}s"

while true; do
  wait_target
  rc=$?
  if [ "$rc" -eq 2 ]; then log "stop solicitado; salgo sin tocar el build"; rm -f "$STOP_FILE"; exit 0; fi
  if [ "$rc" -eq 1 ]; then log "sin build durante ${WAIT}s; salgo"; exit 0; fi

  # tramo activo
  slept=0
  while [ "$slept" -lt "$ACTIVE" ]; do
    [ -e "$STOP_FILE" ] && { log "stop solicitado; salgo sin tocar el build"; rm -f "$STOP_FILE"; exit 0; }
    sleep 30
    slept=$((slept + 30))
  done

  PG="$(resolve_pgid)"
  [ -z "$PG" ] && { log "sin build al llegar el descanso; sigo esperando"; continue; }

  log "DESCANSO: pausando PGID $PG durante ${REST}s"
  kill -STOP -- "-$PG" 2>/dev/null || { log "no pude pausar PGID $PG; sigo"; continue; }
  sleep "$REST"
  kill -CONT -- "-$PG" 2>/dev/null
  log "reanudado PGID $PG"
done
