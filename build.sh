#!/usr/bin/env bash
#
# Compila crDroid 16.0 + GApps para Samsung Galaxy A9 2018 (a9y18qlte).
#
# Uso:
#   ./build.sh [directorio_de_trabajo]
#
# Ejemplo:
#   ./build.sh ~/android/crdroid-16
#
# Requisitos previstos: 16 GB RAM, 8+ núcleos, 250 GB libres,
# repo + git-lfs + JDK 21 + ccache.

set -euo pipefail

DEVICE="a9y18qlte"
ROM_BRANCH="16.0"
LUNCH_TARGET="crdroid_${DEVICE}-user"
WORKDIR="${1:-$HOME/android/crdroid-16}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

JOBS="$(nproc)"

echo "==> Árbol de trabajo: $WORKDIR"
echo "==> Objetivo: $LUNCH_TARGET (GApps activadas)"
echo "==> Jobs: $JOBS"

mkdir -p "$WORKDIR"
cd "$WORKDIR"

# 1. Manifest principal de crDroid
if [ ! -d .repo ]; then
  echo "==> repo init"
  repo init -u https://github.com/crdroidandroid/android.git -b "$ROM_BRANCH" --git-lfs \
             --partial-clone --clone-filter=blob:limit=10M
fi

# 2. Nuestro local manifest (device, kernel, vendor, hardware/samsung, GApps)
echo "==> Instalando local manifest"
mkdir -p .repo/local_manifests
cp -f "$PROJECT_DIR/local_manifests/a9y18qlte.xml" .repo/local_manifests/

# 3. Sincronizar fuentes
echo "==> repo sync"
repo sync -c -j"$JOBS" --force-sync --no-clone-bundle --no-tags

# 4. Entorno. WITH_GAPPS debe existir ANTES de lunch:
#    las product configs se resuelven en ese momento.
export WITH_GAPPS=true
source build/envsetup.sh
lunch "$LUNCH_TARGET"

# 6. Compilar
echo "==> mka bacon"
mka bacon -j"$JOBS"

ZIP="out/target/product/${DEVICE}/crdroid-${DEVICE}"*.zip
echo
echo "==> Listo. ZIP(s):"
ls -lh $ZIP 2>/dev/null || ls -lh out/target/product/"${DEVICE}"/
