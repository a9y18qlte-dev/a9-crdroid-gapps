#!/usr/bin/env bash
#
# Pausa el proceso del build 10 minutos cada hora (SIGSTOP / SIGCONT).
# Sirve para dar "descanso" a la CPU y evitar saturación sostenida.
#
# Uso:
#   ./rest-cycle.sh <PGID> [segundos_activo] [segundos_descanso]
#
# Ejemplo (1 h activo, 10 min de descanso):
#   ./rest-cycle.sh 10364 3600 600
#
# Se detiene solo cuando el grupo de procesos ya no existe, o al crear
# el fichero /tmp/opencode/rest-cycle.stop

set -uo pipefail

PGID="${1:?falta el PGID}"
ACTIVE="${2:-3600}"
REST="${3:-600}"
LOG="${LOG:-/tmp/opencode/rest-cycle.log}"
STOP_FILE="/tmp/opencode/rest-cycle.stop"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

alive() { kill -0 -- "-$PGID" 2>/dev/null; }

log "rest-cycle iniciado: PGID=$PGID activo=${ACTIVE}s descanso=${REST}s"

while alive; do
  # esperar el tramo activo, comprobando cada 30 s que el build siga vivo
  slept=0
  while [ "$slept" -lt "$ACTIVE" ]; do
    alive || { log "el build (PGID $PGID) ya no existe; salgo"; exit 0; }
    [ -e "$STOP_FILE" ] && { log "stop solicitado; salgo sin tocar el build"; rm -f "$STOP_FILE"; exit 0; }
    sleep 30
    slept=$((slept + 30))
  done

  alive || { log "el build terminó durante el tramo activo; salgo"; exit 0; }

  log "DESCANSO: pausando PGID $PGID durante ${REST}s"
  kill -STOP -- "-$PGID" 2>/dev/null || { log "no pude pausar; salgo"; exit 0; }
  sleep "$REST"
  kill -CONT -- "-$PGID" 2>/dev/null
  log "reanudado PGID $PGID"
done

log "el build (PGID $PGID) ya no existe; fin"
