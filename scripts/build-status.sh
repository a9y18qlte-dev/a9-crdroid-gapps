#!/usr/bin/env bash
#
# build-status.sh — estado de la compilación en una pantalla.
#
# Lo lee el informe automático cada 20 minutos. No modifica nada.
#
# Uso: bash build-status.sh [directorio_de_trabajo]

set -uo pipefail

WORKDIR="${1:-$HOME/android/lineage-24.0}"
STATUS="${STATUS_FILE:-/tmp/opencode/build-status}"
LOG="$WORKDIR/build.log"
ZIP_GLOB="$WORKDIR/out/target/product/a9y18qlte/lineage-24.0-*-UNOFFICIAL-a9y18qlte.zip"

# --- estado guardado por el supervisor -------------------------------------
state="parado"; started=0; active=0; rested=0; pgid=""
if [ -f "$STATUS" ]; then
  # shellcheck disable=SC1090
  . "$STATUS" 2>/dev/null || true
fi

# --- ¿el proceso sigue vivo? ----------------------------------------------
alive=0
if [ -n "${pgid:-}" ] && kill -0 -- "-$pgid" 2>/dev/null; then
  alive=1
fi
if [ "$alive" -eq 0 ] && [ "$state" = "building" -o "$state" = "resting" ]; then
  state="terminado?"
fi

# --- progreso de ninja -----------------------------------------------------
progress=""
if [ -f "$LOG" ] && [ "$state" != "parado" ] && [ "$state" != "done" ]; then
  raw=$(grep -oE '\[ *[0-9]+% *[0-9]+/[0-9]+\]' "$LOG" 2>/dev/null | tail -1 | tr -d '[]' | sed 's/^ *//; s/  */ /g')
  # el ninja de bootstrap muestra "1/1": no sirve como progreso real
  n=${raw##*/}
  if [ -n "$n" ] && [ "$n" -gt 100 ] 2>/dev/null; then progress="$raw"; fi
fi

# --- temperatura -----------------------------------------------------------
temp="?"
if command -v sensors >/dev/null 2>&1; then
  t=$(sensors 2>/dev/null | awk '/Tctl|Package id 0/{gsub(/[+°C]/,"",$2); print $2; exit}')
  [ -n "${t:-}" ] && temp="${t}°C"
else
  for z in /sys/class/thermal/thermal_zone*/temp; do
    v=$(cat "$z" 2>/dev/null) || continue
    [ -n "$v" ] && { temp="$((v/1000))°C"; break; }
  done
fi

# --- memoria ---------------------------------------------------------------
mem=$(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{printf "%.1f/%.0f GB", (t-a)/1048576, t/1048576}' /proc/meminfo)
swp=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{if(t>0) printf "%.1f/%.0f GB", (t-f)/1048576, t/1048576; else print "sin swap"}' /proc/meminfo)

# --- tiempo ----------------------------------------------------------------
fmt() { local s=$1; printf '%dh %02dm' $((s/3600)) $(((s%3600)/60)); }
now=$(date +%s)
if [ "$started" -gt 0 ]; then
  total=$((now - started))
  when="desde $(date -d "@$started" '+%H:%M')"
else
  total=0; when=""
fi

# --- ETA aproximada --------------------------------------------------------
eta=""
if [ -n "$progress" ]; then
  pct=$(echo "$progress" | grep -oE '^[0-9]+')
  if [ -n "${pct:-}" ] && [ "$pct" -gt 3 ] && [ "$active" -gt 120 ]; then
    # tiempo activo hasta ahora, escalado al total
    remain=$(( active * (100 - pct) / pct ))
    eta="quedan ~$(fmt "$remain") activos"
  fi
fi

# --- próximo descanso ------------------------------------------------------
rest_info=""
if [ "${REST_EVERY:-3600}" -gt 0 ] && [ "$state" = "building" ]; then
  left=$(( REST_EVERY - active ))
  [ "$left" -lt 0 ] && left=0
  rest_info="descanso en $(fmt "$left") (${REST_LEN:-600}s)"
elif [ "$state" = "resting" ]; then
  rest_info="EN DESCANSO"
fi

# --- zip -------------------------------------------------------------------
zip=""
for f in $ZIP_GLOB; do [ -f "$f" ] && zip="$f"; done

# --- salida ----------------------------------------------------------------
case "$state" in
  building) icon="🟢 compilando" ;;
  resting)  icon="⏸️  descanso" ;;
  done)     icon="✅ terminado" ;;
  failed)   icon="❌ falló" ;;
  *)        icon="⚪ $state" ;;
esac

echo "ESTADO: $icon"
[ -n "$when" ] && echo "TIEMPO: activo $(fmt "$active") | descanso $(fmt "$rested") | total $(fmt "$total") ($when)"
[ -n "$progress" ] && echo "PROGRESO: $progress${eta:+  ·  $eta}"
[ -n "$rest_info" ] && echo "DESCANSO: $rest_info"
disk=$(df -BG --output=avail "$WORKDIR" 2>/dev/null | tail -1 | tr -dc '0-9')
echo "TEMP: $temp | RAM: $mem | SWAP: $swp | DISCO: ${disk:-?} GB libres"
[ -n "$zip" ] && echo "ZIP: $(ls -lh "$zip" | awk '{print $5, $9}')"
if [ "$state" = "failed" ]; then
  echo "ÚLTIMO ERROR:"
  grep -E "^(FAILED|error:|\*\*\*)" "$LOG" 2>/dev/null | tail -3 | sed 's/^/  /'
fi
