#!/data/data/com.termux/files/usr/bin/bash
#
# phone-scan.sh (v2) — Revisión de seguridad del teléfono SIN ADB y SIN root.
#
# Funciona también en móviles que bloquean los comandos de shell
# (Huawei/Honor/EMUI, Xiaomi/HyperOS y algunos Samsung): en esos casos
# detecta el bloqueo y te indica la ruta exacta en Ajustes.
#
# Uso:
#   bash phone-scan.sh                 # informe en ~/phone-scan.txt
#   bash phone-scan.sh --vt CLAVE      # además consulta VirusTotal
#
# Clave gratuita de VirusTotal: https://www.virustotal.com/gui/join-us

set -uo pipefail

VT_KEY=""
if [ "${1:-}" = "--vt" ]; then VT_KEY="${2:-}"; fi

OUT="$HOME/phone-scan.txt"
: > "$OUT"

say() { echo "$*" | tee -a "$OUT"; }
head1() { say ""; say "=================================================="; say "$*"; say "=================================================="; }
have() { command -v "$1" >/dev/null 2>&1; }

# Ejecuta un comando de Android y devuelve vacío si el fabricante lo bloquea.
android_cmd() {
  local out
  out=$("$@" 2>/dev/null)
  case "$out" in
    *"Failure"*|*"Failed transaction"*|*"Permission Denial"*|*"Unknown command"*|*"error:"*) echo "" ;;
    *) echo "$out" ;;
  esac
}

BLOCKED=0

head1 "INFORME DE SEGURIDAD — $(date '+%Y-%m-%d %H:%M')"
say "Dispositivo : $(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null)"
say "Android     : $(getprop ro.build.version.release 2>/dev/null) (SDK $(getprop ro.build.version.sdk 2>/dev/null))"
say "ROM         : $(getprop ro.build.display.id 2>/dev/null)"
say "Parche      : $(getprop ro.build.version.security_patch 2>/dev/null)"
say "Build       : $(getprop ro.build.type 2>/dev/null) / $(getprop ro.build.tags 2>/dev/null)"
say "Debuggable  : $(getprop ro.debuggable 2>/dev/null) (0 = normal)"

# ---------------------------------------------------------------- root
head1 "1. ROOT Y MODIFICACIONES DEL SISTEMA"
ROOT_HITS=0
for p in /system/bin/su /system/xbin/su /sbin/su /su/bin/su /data/local/su; do
  [ -e "$p" ] && { say "  ⚠ binario su: $p"; ROOT_HITS=$((ROOT_HITS+1)); }
done
for p in /data/adb/magisk /data/adb/modules /sbin/.magisk; do
  [ -e "$p" ] && { say "  ⚠ indicio de Magisk: $p"; ROOT_HITS=$((ROOT_HITS+1)); }
done
[ "$ROOT_HITS" -eq 0 ] && say "  ✅ sin indicios de root"
say "  Arranque verificado: $(getprop ro.boot.verifiedbootstate 2>/dev/null || echo 'n/d') (green = sin manipular)"

# ---------------------------------------------------------------- apps
head1 "2. APLICACIONES INSTALADAS (no del sistema)"
PKGS=$(android_cmd pm list packages -3 | sed 's/^package://' | sort)
if [ -z "$PKGS" ]; then
  PKGS=$(android_cmd cmd package list packages -3 | sed 's/^package://' | sort)
fi

if [ -z "$PKGS" ]; then
  BLOCKED=1
  say "  ⛔ este móvil bloquea la consulta de apps desde Termux"
  say "     (Huawei/Honor/EMUI y algunos Xiaomi lo hacen; NO es signo de virus)"
  say ""
  say "  Hazlo a mano (30 segundos):"
  say "    Ajustes → Aplicaciones → ver 'Ordenar por: fecha de instalación'"
  say "    Ajustes → Seguridad → Administradores de dispositivo"
  say "    Ajustes → Aplicaciones → Permisos especiales → Acceso a notificaciones"
  say "    Ajustes → Accesibilidad → Servicios instalados"
else
  COUNT=$(echo "$PKGS" | grep -c . || true)
  say "Total de apps de usuario: $COUNT"
  say ""
  INST=$(android_cmd pm list packages -i | sed 's/^package://')
  if [ -n "$INST" ]; then
    say "Paquete | Instalador"
    say "--------------------------------------------------"
    echo "$INST" | while read -r line; do
      p=${line%% *}; i=${line#*installer=}
      [ "$i" = "$line" ] && i="(desconocido)"
      say "$p | $i"
    done
  else
    say "Instaladores: no disponibles en este fabricante"
    echo "$PKGS" | sed 's/^/  /' | tee -a "$OUT"
  fi
fi

# ---------------------------------------------------------------- permisos
head1 "3. PERMISOS PELIGROSOS ACTIVOS"
ACC=$(android_cmd settings get secure enabled_accessibility_services)
NL=$(android_cmd settings get secure enabled_notification_listeners)

if [ -z "$ACC" ] && [ -z "$NL" ]; then
  BLOCKED=1
  say "  ⛔ el fabricante bloquea la lectura de estos ajustes"
  say "  Compruébalo a mano: Ajustes → Accesibilidad y Ajustes → Notificaciones → Acceso"
else
  if [ -n "$ACC" ] && [ "$ACC" != "null" ]; then
    say "Servicios de accesibilidad (leen toda la pantalla y pueden pulsar por ti):"
    echo "$ACC" | tr ':' '\n' | sed 's/^/  ⚠ /' | tee -a "$OUT"
  else
    say "  ✅ sin servicios de accesibilidad activos"
  fi
  if [ -n "$NL" ] && [ "$NL" != "null" ]; then
    say "Lectores de notificaciones (ven tus mensajes):"
    echo "$NL" | tr ':' '\n' | sed 's/^/  ⚠ /' | tee -a "$OUT"
  else
    say "  ✅ sin lectores de notificaciones"
  fi
fi

# ---------------------------------------------------------------- APKs
head1 "4. APKs GUARDADOS EN EL TELÉFONO"
mapfile -t APKS < <(find /sdcard -maxdepth 4 -type f -iname "*.apk" 2>/dev/null | head -100)
if [ "${#APKS[@]}" -eq 0 ]; then
  say "  ✅ no hay archivos .apk en el almacenamiento"
else
  say "Encontrados ${#APKS[@]} archivos .apk:"
  : > "$HOME/.apk-hashes"
  for f in "${APKS[@]}"; do
    H=$(sha256sum "$f" 2>/dev/null | awk '{print $1}')
    say "  $(du -h "$f" 2>/dev/null | cut -f1)  ${f#/sdcard/}"
    say "      sha256: $H"
    [ -n "$H" ] && echo "$H|${f#/sdcard/}" >> "$HOME/.apk-hashes"
  done
fi

# ---------------------------------------------------------------- VirusTotal
if [ -n "$VT_KEY" ] && [ -s "$HOME/.apk-hashes" ]; then
  head1 "5. CONSULTA A VIRUSTOTAL"
  say "Consultando $(wc -l < "$HOME/.apk-hashes") hashes (4/min para no exceder el límite)..."
  while IFS='|' read -r H NAME; do
    R=$(curl -s --max-time 20 -H "x-apikey: $VT_KEY" "https://www.virustotal.com/api/v3/files/$H")
    MAL=$(echo "$R" | grep -o '"malicious":[0-9]*' | head -1 | cut -d: -f2)
    SUS=$(echo "$R" | grep -o '"suspicious":[0-9]*' | head -1 | cut -d: -f2)
    if [ -z "$MAL" ]; then
      say "  ?  $NAME — no está en VirusTotal"
    elif [ "$MAL" -gt 0 ] || [ "${SUS:-0}" -gt 0 ]; then
      say "  ⚠  $NAME — $MAL malicioso, $SUS sospechoso"
    else
      say "  ✅ $NAME — limpio (0 detecciones)"
    fi
    sleep 16
  done < "$HOME/.apk-hashes"
  rm -f "$HOME/.apk-hashes"
fi

# ---------------------------------------------------------------- resumen
head1 "RESUMEN"
if [ "$BLOCKED" -eq 1 ]; then
  say "Este fabricante limita los comandos, así que el análisis automático"
  say "es parcial. Lo que SÍ puedes hacer, sin instalar nada:"
  say "  • Huawei/Honor: Optimizador → Análisis de virus (motor Avast integrado)"
  say "  • Xiaomi: Seguridad → Análisis → Antivirus (motor Avast/Tencent)"
  say "  • Cualquiera con Play Store: Play Store → perfil → Play Protect → Analizar"
else
  say "Revisa a mano en Ajustes: administradores de dispositivo, accesibilidad,"
  say "acceso a notificaciones y 'Mostrar sobre otras apps'."
fi
say ""
say "Informe: $OUT"
say "Ábrelo con: termux-open $OUT"
