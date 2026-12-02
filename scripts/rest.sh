#!/usr/bin/env bash
#
# rest.sh — descanso manual para el build de LineageOS en ejecución.
#
# Uso:
#   bash scripts/rest.sh 600   # pausa el build 10 min, luego reanuda
#   bash scripts/rest.sh       # pausa ahora y espera (no auto-reanuda)
#
# Para reanudar a mano:
#   kill -CONT -- -<pgid>
#
# El PGID se lee de /tmp/opencode/build-status.

set -uo pipefail
SEG="${1:-600}"
STATUS="${STATUS_FILE:-/tmp/opencode/build-status}"
PGID=$(awk -F= '/^pgid/{print $2}' "$STATUS" 2>/dev/null)
[ -z "$PGID" ] && { echo "no encuentro pgid en $STATUS"; exit 1; }

echo "PAUSANDO build (pgid=$PGID) durante ${SEG}s..."
kill -STOP -- "-$PGID" 2>/dev/null || { echo "no se pudo pausar"; exit 1; }
echo "descanso iniciado (${SEG}s)"
if [ "${2:-}" = "--wait" ]; then sleep "$SEG"; kill -CONT -- "-$PGID" 2>/dev/null; echo "reanudado"; fi
