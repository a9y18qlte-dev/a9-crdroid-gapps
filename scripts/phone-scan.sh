#!/data/data/com.termux/files/usr/bin/bash
#
# phone-scan.sh — Revisión de seguridad del teléfono SIN ADB y SIN root.
#
# Pensado para ejecutarse dentro de Termux (F-Droid) en el propio móvil.
#
# Uso:
#   bash phone-scan.sh                 # informe local en ~/phone-scan.txt
#   bash phone-scan.sh --vt CLAVE      # además consulta VirusTotal (API key gratis)
#
# La clave de VirusTotal se obtiene gratis en https://www.virustotal.com/gui/join-us
# (cuenta gratuita, límite 4 consultas/minuto; el script lo respeta).

set -uo pipefail

VT_KEY=""
if [ "${1:-}" = "--vt" ]; then VT_KEY="${2:-}"; fi

OUT="$HOME/phone-scan.txt"
: > "$OUT"

say() { echo "$*" | tee -a "$OUT"; }
head1() { say ""; say "=================================================="; say "$*"; say "=================================================="; }

have() { command -v "$1" >/dev/null 2>&1; }

head1 "INFORME DE SEGURIDAD — $(date '+%Y-%m-%d %H:%M')"
say "Dispositivo : $(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null)"
say "Android     : $(getprop ro.build.version.release 2>/dev/null) (SDK $(getprop ro.build.version.sdk 2>/dev/null))"
say "ROM         : $(getprop ro.build.display.id 2>/dev/null)"
say "Parche      : $(getprop ro.build.version.security_patch 2>/dev/null)"
say "Build type  : $(getprop ro.build.type 2>/dev/null) / tags: $(getprop ro.build.tags 2>/dev/null)"

# ---------------------------------------------------------------- root / integridad
head1 "1. ROOT Y MODIFICACIONES DEL SISTEMA"
ROOT_HITS=0
for p in /system/bin/su /system/xbin/su /sbin/su /su/bin/su /data/local/su /data/local/bin/su; do
  [ -e "$p" ] && { say "  ⚠ binario su encontrado: $p"; ROOT_HITS=$((ROOT_HITS+1)); }
done
for p in /data/adb/magisk /data/adb/modules /sbin/.magisk /system/app/Magisk; do
  [ -e "$p" ] && { say "  ⚠ indicio de Magisk: $p"; ROOT_HITS=$((ROOT_HITS+1)); }
done
if have magisk; then say "  ⚠ comando magisk disponible"; ROOT_HITS=$((ROOT_HITS+1)); fi
[ "$ROOT_HITS" -eq 0 ] && say "  ✅ sin indicios de root (o está bien oculto)"
if [ -r /system/build.prop ]; then
  say "  build.prop legible (normal en ROMs LineageOS/AOSP)"
fi

# ---------------------------------------------------------------- apps de terceros
head1 "2. APLICACIONES INSTALADAS (no del sistema)"
MAP="$HOME/.pm-installers"
pm list packages -i 2>/dev/null | sed 's/^package://' \
  | awk '{inst=$2; sub(/^installer=/,"",inst); if (inst=="") inst="(desconocido)"; print $1"\t"inst}' > "$MAP"

PKGS=$(pm list packages -3 2>/dev/null | sed 's/^package://' | sort)
COUNT=$(echo "$PKGS" | grep -c . || true)
say "Total de apps de usuario: $COUNT"
say ""
say "Paquete | Instalador"
say "--------------------------------------------------"
while IFS="$(printf '\t')" read -r p inst; do
  say "$p | $inst"
done < "$MAP"
say ""
say "Apps cuyo instalador NO es la Play Store (revisar si no las reconoces):"
FOUND_SIDE=0
while IFS="$(printf '\t')" read -r p inst; do
  case "$p" in android|com.android.*|com.google.android.*) continue;; esac
  case "$inst" in
    com.android.vending|com.google.android.packageinstaller|"(desconocido)") ;;
    *) say "  ⚠ $p  (instalador: $inst)"; FOUND_SIDE=$((FOUND_SIDE+1));;
  esac
done < "$MAP"
[ "$FOUND_SIDE" -eq 0 ] && say "  ✅ ninguna fuera de la Play Store"

# ---------------------------------------------------------------- permisos peligrosos
head1 "3. PERMISOS PELIGROSOS ACTIVOS"
ACC=$(settings get secure enabled_accessibility_services 2>/dev/null)
if [ -n "$ACC" ] && [ "$ACC" != "null" ]; then
  say "Servicios de accesibilidad (pueden leer TODA la pantalla y pulsar por ti):"
  echo "$ACC" | tr ':' '\n' | sed 's/^/  ⚠ /' | tee -a "$OUT"
else
  say "  ✅ sin servicios de accesibilidad activos"
fi

NL=$(settings get secure enabled_notification_listeners 2>/dev/null)
if [ -n "$NL" ] && [ "$NL" != "null" ]; then
  say "Lectores de notificaciones (ven tus mensajes):"
  echo "$NL" | tr ':' '\n' | sed 's/^/  ⚠ /' | tee -a "$OUT"
else
  say "  ✅ sin lectores de notificaciones"
fi

ADM=$(pm list packages -d 2>/dev/null | sed 's/^package://')
if [ -n "$ADM" ]; then
  say "Apps deshabilitadas: $(echo "$ADM" | tr '\n' ' ')"
fi

if have dumpsys; then
  DP=$(dumpsys device_policy 2>/dev/null | grep -iE "admin=|DeviceAdminInfo" | head -10)
  if [ -n "$DP" ]; then
    say "Administradores de dispositivo:"
    echo "$DP" | sed 's/^/  /' | tee -a "$OUT"
  fi
fi

# ---------------------------------------------------------------- APKs en almacenamiento
head1 "4. APKs GUARDADOS EN EL TELÉFONO"
mapfile -t APKS < <(find /sdcard -maxdepth 4 -type f -iname "*.apk" 2>/dev/null | head -100)
if [ "${#APKS[@]}" -eq 0 ]; then
  say "  ✅ no hay archivos .apk en el almacenamiento"
else
  say "Encontrados ${#APKS[@]} archivos .apk:"
  for f in "${APKS[@]}"; do
    H=$(sha256sum "$f" 2>/dev/null | awk '{print $1}')
    say "  $(du -h "$f" 2>/dev/null | cut -f1)  ${f#/sdcard/}"
    say "      sha256: $H"
    echo "$H|${f#/sdcard/}" >> "$HOME/.apk-hashes"
  done
fi

# ---------------------------------------------------------------- VirusTotal
if [ -n "$VT_KEY" ] && [ -f "$HOME/.apk-hashes" ]; then
  head1 "5. CONSULTA A VIRUSTOTAL"
  say "Consultando $(wc -l < "$HOME/.apk-hashes") hashes (4/min para no exceder el límite)..."
  while IFS='|' read -r H NAME; do
    R=$(curl -s --max-time 20 -H "x-apikey: $VT_KEY" \
        "https://www.virustotal.com/api/v3/files/$H")
    MAL=$(echo "$R" | grep -o '"malicious":[0-9]*' | head -1 | cut -d: -f2)
    SUS=$(echo "$R" | grep -o '"suspicious":[0-9]*' | head -1 | cut -d: -f2)
    if [ -z "$MAL" ]; then
      say "  ?  $NAME — no está en VirusTotal (súbelo a mano si desconfías)"
    elif [ "$MAL" -gt 0 ] || [ "${SUS:-0}" -gt 0 ]; then
      say "  ⚠  $NAME — $MAL motores lo marcan como malicioso, $SUS sospechoso"
    else
      say "  ✅ $NAME — limpio (0 detecciones)"
    fi
    sleep 16
  done < "$HOME/.apk-hashes"
  rm -f "$HOME/.apk-hashes"
fi

# ---------------------------------------------------------------- resumen
head1 "RESUMEN"
say "Revisa a mano, en Ajustes:"
say "  • Seguridad → Administradores de dispositivo"
say "  • Accesibilidad → apps que no reconozcas"
say "  • Apps → Permisos especiales → Mostrar sobre otras apps"
say "  • Batería → apps que consumen sin usarlas"
say ""
say "Informe guardado en: $OUT"
say "Compártelo o ábrelo con: termux-open $OUT"
