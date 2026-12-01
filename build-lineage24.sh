#!/usr/bin/env bash
#
# Compila LineageOS 24.0 (Android 17) + GApps para Galaxy A9 2018 (a9y18qlte).
#
# Uso:
#   ./build-lineage24.sh [directorio_de_trabajo]
#
# Ejemplo:
#   ./build-lineage24.sh ~/android/lineage-24.0

set -euo pipefail

DEVICE="a9y18qlte"
ROM_BRANCH="lineage-24.0"
LUNCH_TARGET="lineage_${DEVICE}-user"
WORKDIR="${1:-$HOME/android/lineage-24.0}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="$PROJECT_DIR/local_manifests/lineage-24.0.xml"

JOBS="${JOBS:-$(nproc)}"

echo "==> Árbol: $WORKDIR"
echo "==> Objetivo: $LUNCH_TARGET (GApps activadas)"
echo "==> Jobs: $JOBS"

mkdir -p "$WORKDIR"
cd "$WORKDIR"

# 1. Manifest de LineageOS 24.0
if [ ! -d .repo ]; then
  echo "==> repo init"
  repo init -u https://github.com/LineageOS/android.git -b "$ROM_BRANCH" \
             --partial-clone --clone-filter=blob:limit=10M
fi

# 2. Local manifest (device, kernel, vendor, hardware/samsung, GApps)
echo "==> Local manifest"
mkdir -p .repo/local_manifests
cp -f "$MANIFEST" .repo/local_manifests/lineage-24.0.xml

# 3. Fuentes
echo "==> repo sync"
repo sync -c -j"$JOBS" --force-sync --no-clone-bundle --no-tags

# 4. Entorno (WITH_GAPPS antes de lunch)
export WITH_GAPPS=true
source build/envsetup.sh
lunch "$LUNCH_TARGET"

# 5. Compilar
echo "==> mka bacon"
mka bacon -j"$JOBS"

echo
echo "==> ZIP(s):"
ls -lh out/target/product/"$DEVICE"/*.zip 2>/dev/null || ls -lh out/target/product/"$DEVICE"/
