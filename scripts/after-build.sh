#!/usr/bin/env bash
#
# after-build.sh — recoge el zip y deja el árbol listo para limpiar.
#
# Hace, en este orden:
#   1. Localiza el zip del build.
#   2. Comprueba que es un zip válido (no truncado).
#   3. Calcula su SHA-256.
#   4. Lo copia a ~/lineage-zip/ con nombre claro.
#   5. Imprime los comandos de limpieza (no borra nada por su cuenta).
#
# Uso:
#   bash after-build.sh              # recoge y verifica
#   bash after-build.sh --clean      # además borra out/ y desactiva el swap
#
# Con --clean pide sudo solo para el swap; el resto es tuyo.

set -uo pipefail

WORKDIR="${WORKDIR:-$HOME/android/lineage-24.0}"
DEST="${DEST:-$HOME/lineage-zip}"
DEVICE="a9y18qlte"

ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
err()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

ZIP=$(ls -t "$WORKDIR"/out/target/product/"$DEVICE"/lineage-24.0-*-UNOFFICIAL-"$DEVICE".zip 2>/dev/null | head -1)
if [ -z "$ZIP" ]; then
  err "no hay ningún zip en out/target/product/$DEVICE/"
  echo "  (¿terminó el build? comprueba: bash scripts/build-status.sh)"
  exit 1
fi

echo "Zip encontrado: $ZIP"
echo "Tamaño:         $(du -h "$ZIP" | cut -f1)"

# --- 1. verificar integridad ----------------------------------------------
echo
echo "Verificando integridad..."
if command -v unzip >/dev/null 2>&1; then
  if unzip -tq "$ZIP" >/dev/null 2>&1; then
    ok "zip válido ($(unzip -l "$ZIP" | tail -1 | awk '{print $2}') archivos)"
  else
    err "el zip está corrupto o truncado; NO lo copies al teléfono"
    exit 1
  fi
else
  warn "unzip no instalado; se omite la verificación"
fi

# --- 2. sha256 -------------------------------------------------------------
SHA=$(sha256sum "$ZIP" | cut -d' ' -f1)
ok "sha256: $SHA"

# --- 3. copiar a un sitio seguro ------------------------------------------
mkdir -p "$DEST"
BASE=$(basename "$ZIP")
cp -f "$ZIP" "$DEST/$BASE"
echo "$SHA  $BASE" > "$DEST/$BASE.sha256"
ok "copiado a $DEST/$BASE"

# --- 4. instrucciones de limpieza -----------------------------------------
echo
echo "=================================================="
echo " ZIP LISTO"
echo "=================================================="
echo "  $DEST/$BASE"
echo "  $DEST/$BASE.sha256"
echo
echo "Para flashearlo: cópialo al móvil y usa LineageOS Recovery"
echo "(Apply update → Apply from ADB, o sideload desde el PC)."
echo

if [ "${1:-}" != "--clean" ]; then
  echo "Cuando quieras liberar espacio:"
  echo
  echo "  bash $0 --clean"
  echo
  echo "Eso hará:"
  echo "  · borrar $WORKDIR/out          (~$(du -sh "$WORKDIR/out" 2>/dev/null | cut -f1))"
  echo "  · desactivar y borrar /swapfile y /swapfile2 (~80 GB)"
  echo "  · NO toca .repo (73 GB): lo necesitas para recompilar sin volver a descargar"
  exit 0
fi

# --- 5. limpieza opcional --------------------------------------------------
echo "== Limpieza =="
if [ -d "$WORKDIR/out" ]; then
  rm -rf "$WORKDIR/out"
  ok "out/ borrado"
fi

for f in /swapfile /swapfile2; do
  [ -e "$f" ] || continue
  if sudo swapoff "$f" 2>/dev/null; then
    sudo rm -f "$f" && ok "$f borrado"
  else
    warn "no pude desactivar $f (¿sudo?)"
  fi
done

echo
df -h "$HOME" | tail -1
echo
echo "Conservado:"
echo "  $DEST/$BASE        (el zip)"
du -sh "$WORKDIR/.repo" 2>/dev/null | sed 's/^/  .repo: /'
echo
echo "Si tampoco vas a recompilar nunca más:  rm -rf $WORKDIR"
