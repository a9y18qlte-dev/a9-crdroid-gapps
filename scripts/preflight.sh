#!/usr/bin/env bash
#
# preflight.sh — comprobaciones estáticas ANTES de compilar LineageOS 24.0
# para el Galaxy A9 2018 (a9y18qlte).
#
# No compila nada: solo lee el árbol. Tarda ~1 minuto y evita descubrir
# a las 3 horas de compilación que falta un módulo o que un HAL sobra.
#
# Uso:
#   bash preflight.sh                    # árbol por defecto
#   bash preflight.sh /ruta/al/arbol     # otro árbol
#
# Código de salida: 0 = todo correcto, 1 = hay errores que romperían el build.

set -uo pipefail

TREE="${1:-$HOME/android/lineage-24.0}"
DEVICE="a9y18qlte"
DEV_DIR="$TREE/device/samsung/$DEVICE"

ERRORS=0
WARNINGS=0
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; WARNINGS=$((WARNINGS+1)); }
err()  { printf '  \033[31m✗\033[0m %s\n' "$*"; ERRORS=$((ERRORS+1)); }
head_() { printf '\n\033[1m%s\033[0m\n' "$*"; }

command -v rg >/dev/null 2>&1 || { echo "Falta ripgrep (rg). Instálalo: sudo apt-get install -y ripgrep"; exit 1; }
export PATH="$HOME/bin:$PATH"

# ---------------------------------------------------------------- 1. árbol
head_ "1. Árbol de compilación"
if [ -d "$TREE/.repo" ]; then
  ok "existe $TREE/.repo"
else
  err "no existe $TREE/.repo (falta repo init/sync)"
fi

if [ -d "$DEV_DIR" ]; then
  ok "device tree presente ($(du -sh "$DEV_DIR" 2>/dev/null | cut -f1))"
else
  err "falta device/samsung/$DEVICE — revisa el manifest local"
fi

FREE_GB=$(df -BG --output=avail "$TREE" 2>/dev/null | tail -1 | tr -dc '0-9')
if [ -n "${FREE_GB:-}" ] && [ "$FREE_GB" -lt 60 ]; then
  warn "solo ${FREE_GB} GB libres; el build necesita ~60 GB de margen"
else
  ok "espacio libre: ${FREE_GB:-?} GB"
fi

# ---------------------------------------------------------------- 2. ramas
head_ "2. Ramas de los repos clave"
branch_of() { git -C "$TREE/$1" rev-parse --abbrev-ref HEAD 2>/dev/null; }

for repo in hardware/samsung hardware/lineage/interfaces; do
  b=$(branch_of "$repo")
  if [ -z "$b" ]; then
    err "$repo no tiene checkout válido (¿sync incompleto?)"
  elif [ "$b" = "lineage-24.0" ] || [ "$b" = "HEAD" ]; then
    ok "$repo en $b"
  else
    err "$repo está en '$b'; se espera lineage-24.0"
  fi
done

# En 24.0 hardware/samsung conserva solo los HIDL que AOSP sigue teniendo
# (keymaster 4.0, radio 1.3, gnss 2.1, sensors 1.0). Los que Android 17
# eliminó deben haber desaparecido.
STALE=""
for d in fastcharge vibrator livedisplay consumerir; do
  [ -d "$TREE/hardware/samsung/hidl/$d" ] && STALE="$STALE $d"
done
if [ -n "$STALE" ]; then
  err "hardware/samsung/hidl tiene HAL eliminados en Android 17:$STALE (rama 22.2)"
else
  ok "hardware/samsung sin los HIDL eliminados en Android 17"
fi

# ---------------------------------------------------------------- 3. repos sanos
head_ "3. Integridad de los checkouts"
BROKEN=$(cd "$TREE" && repo forall -c 'git rev-parse --verify HEAD >/dev/null 2>&1 || echo "$REPO_PATH"' 2>/dev/null | grep -c .)
if [ "${BROKEN:-0}" -eq 0 ]; then
  ok "los $(cd "$TREE" && repo list 2>/dev/null | wc -l) proyectos tienen HEAD válido"
else
  err "$BROKEN proyectos con checkout roto — ejecuta: repo sync -c -j\$(nproc)"
fi

# ---------------------------------------------------------------- 4. módulos
head_ "4. PRODUCT_PACKAGES vs módulos existentes"

# Índice de todo lo que el árbol puede construir.
rg -o --no-filename -g 'Android.bp' -g '!out/**' -g '!.repo/**' \
   'name: *"[A-Za-z0-9_.@\-]+"' "$TREE" 2>/dev/null \
  | sed 's/^name: *"//; s/"$//' > "$TMP/names.txt"
rg -o --no-filename -g 'Android.mk' -g '!out/**' -g '!.repo/**' \
   'LOCAL_MODULE[[:space:]]*:=[[:space:]]*[A-Za-z0-9_.@\-]+' "$TREE" 2>/dev/null \
  | sed 's/.*:=[[:space:]]*//' >> "$TMP/names.txt"
# Módulos con nombre generado: name: "gralloc.%s" -> prefijo "gralloc."
rg -o --no-filename -g 'Android.bp' -g '!out/**' -g '!.repo/**' \
   'name: *"[A-Za-z0-9_.@\-]*%s[A-Za-z0-9_.@\-]*"' "$TREE" 2>/dev/null \
  | sed 's/^name: *"//; s/"$//; s/%s.*//' | sort -u > "$TMP/prefixes.txt"
sort -u "$TMP/names.txt" -o "$TMP/names.txt"

# Paquetes que pide el device tree.
for f in "$DEV_DIR/device.mk" "$DEV_DIR/lineage_${DEVICE}.mk" "$DEV_DIR/BoardConfig.mk"; do
  [ -f "$f" ] || continue
  awk '/PRODUCT_PACKAGES *\+=/{flag=1; next} flag && /^\s*$/{flag=0} flag{print}' "$f" \
    | grep -oE '^\s+[A-Za-z0-9_.@\-]+' | tr -d ' '
done | sort -u > "$TMP/pkgs.txt"

MISSING=0
while read -r p; do
  [ -z "$p" ] && continue
  grep -qxF "$p" "$TMP/names.txt" && continue
  # variantes .vendor / .recovery / .32 las genera Soong a partir del módulo base
  base="${p%.vendor}"; base="${base%.recovery}"
  grep -qxF "$base" "$TMP/names.txt" && continue
  # nombres generados con %s
  matched=0
  while read -r pre; do
    [ -z "$pre" ] && continue
    case "$p" in "$pre"*) matched=1; break;; esac
  done < "$TMP/prefixes.txt"
  [ "$matched" -eq 1 ] && continue
  err "módulo inexistente en PRODUCT_PACKAGES: $p"
  MISSING=$((MISSING+1))
done < "$TMP/pkgs.txt"

if [ "$MISSING" -eq 0 ]; then
  ok "los $(wc -l < "$TMP/pkgs.txt") paquetes del device tree existen como módulos"
fi

# ---------------------------------------------------------------- 5. HALs
head_ "5. Interfaces declaradas en manifest.xml"

# HALs que LineageOS/Android 17 han eliminado y que rompen el build.
for dead in vendor.lineage.fastcharge vendor.lineage.livedisplay@2.0 android.hardware.vibrator@1.0 android.hardware.ir@1.0 android.hardware.configstore; do
  if grep -rqF "$dead" "$DEV_DIR/device.mk" "$DEV_DIR/manifest.xml" 2>/dev/null; then
    err "referencia a HAL eliminado en Android 17: $dead"
  fi
done
[ "$ERRORS" -eq 0 ] && ok "sin referencias a HAL eliminados en Android 17"

# Cada <fqname>@X.Y::IFoo de un HAL android.hardware.* debería tener su .hal.
python3 - "$DEV_DIR/manifest.xml" "$TREE" <<'PY' || true
import re, sys, os
man, tree = sys.argv[1], sys.argv[2]
if not os.path.exists(man):
    sys.exit(0)
xml = open(man, encoding="utf-8").read()
missing = []
for blk in re.findall(r"<hal[^>]*>(.*?)</hal>", xml, re.S):
    name = re.search(r"<name>(.*?)</name>", blk)
    if not name:
        continue
    name = name.group(1)
    for fq in re.findall(r"<fqname>@([0-9.]+)::", blk):
        # interfaces del propio AOSP
        cand = os.path.join(tree, "hardware/interfaces", name.replace("android.hardware.", "").replace(".", "/"), fq)
        cand2 = os.path.join(tree, "hardware/interfaces", name.split(".", 2)[-1].replace(".", "/"), fq)
        if os.path.isdir(cand) or os.path.isdir(cand2):
            continue
        # interfaces de Qualcomm / Samsung (vendor, no siempre en el árbol)
        if not name.startswith("android.hardware."):
            continue
        missing.append(f"{name}@{fq}")
for m in sorted(set(missing)):
    print(f"  \033[33m!\033[0m HAL declarado sin directorio de interfaz: {m}")
PY

# ---------------------------------------------------------------- resumen
head_ "RESUMEN"
if [ "$ERRORS" -eq 0 ]; then
  printf '  \033[32mListo para compilar\033[0m — %d aviso(s)\n' "$WARNINGS"
  exit 0
else
  printf '  \033[31m%d error(es)\033[0m, %d aviso(s) — corrige antes de gastar horas de build\n' "$ERRORS" "$WARNINGS"
  exit 1
fi
