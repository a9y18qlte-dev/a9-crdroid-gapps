#!/usr/bin/env bash
#
# Compila LineageOS 24.0 + MindTheGapps para el Galaxy A9 2018 (a9y18qlte)
# en una VM Ubuntu x86_64 recién creada (cloud gratuito).
#
# Requisitos: Ubuntu 22.04/24.04 x86_64, 8+ vCPU, 32 GB RAM, 250 GB SSD.
#
# Uso:
#   bash cloud-build.sh            # clon parcial (recomendado)
#   SPEED=1 bash cloud-build.sh    # clon superficial (--depth=1), más rápido
#
# Al final deja el zip en:
#   ~/android/lineage-24.0/out/target/product/a9y18qlte/
#
# Todo el progreso se registra en ~/cloud-build.log

set -euo pipefail

PROJECT_REPO="https://github.com/steaks-base/a9-crdroid-gapps.git"
ROM_BRANCH="lineage-24.0"
DEVICE="a9y18qlte"
WORKDIR="$HOME/android/lineage-24.0"
JOBS="${JOBS:-$(nproc)}"
LOG="$HOME/cloud-build.log"

exec > >(tee -a "$LOG") 2>&1

stamp() { echo "[$(date '+%H:%M:%S')] $*"; }

stamp "== 0. Comprobaciones =="
[ "$(id -u)" -ne 0 ] || { echo "No ejecutes esto como root; usa el usuario normal con sudo."; exit 1; }
ARCH="$(uname -m)"
[ "$ARCH" = "x86_64" ] || { echo "Se necesita x86_64 (AOSP no compila en ARM). Detectado: $ARCH"; exit 1; }
FREE_GB=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
[ "$FREE_GB" -ge 140 ] || { echo "Hacen falta 140+ GB libres; hay ${FREE_GB} GB."; exit 1; }
stamp "CPU: $(nproc) hilos | RAM: $(free -g | awk '/Mem:/{print $2}') GB | Disco libre: ${FREE_GB} GB"

stamp "== 1. Dependencias =="
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update -qq
sudo apt-get install -y -qq \
  bc bison build-essential ccache curl flex g++-multilib gcc-multilib git git-lfs \
  gnupg gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev liblz4-tool \
  libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush rsync schedtool \
  squashfs-tools xsltproc zip zlib1g-dev python3 openjdk-21-jdk-headless ripgrep

git lfs install --skip-repo
git config --global user.name "a9 builder"
git config --global user.email "builder@localhost"
git config --global color.ui false

stamp "== 2. repo =="
mkdir -p "$HOME/bin"
curl -s https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo"
chmod a+x "$HOME/bin/repo"
export PATH="$HOME/bin:$PATH"
stamp "repo $(repo --version 2>/dev/null | head -1)"

stamp "== 3. Proyecto (manifest local) =="
if [ ! -d "$HOME/Proyectos/a9-crdroid-gapps" ]; then
  git clone --depth=1 "$PROJECT_REPO" "$HOME/Proyectos/a9-crdroid-gapps"
fi

stamp "== 4. repo init =="
mkdir -p "$WORKDIR"
cd "$WORKDIR"
if [ ! -d .repo ]; then
  if [ "${SPEED:-0}" = "1" ]; then
    repo init -u https://github.com/LineageOS/android.git -b "$ROM_BRANCH" \
      --depth=1 --no-clone-bundle
  else
    repo init -u https://github.com/LineageOS/android.git -b "$ROM_BRANCH" \
      --partial-clone --clone-filter=blob:limit=10M --no-clone-bundle
  fi
fi

mkdir -p .repo/local_manifests
cp -f "$HOME/Proyectos/a9-crdroid-gapps/local_manifests/lineage-24.0.xml" \
      .repo/local_manifests/lineage-24.0.xml

stamp "== 5. repo sync (-j$JOBS) =="
repo sync -c -j"$JOBS" --no-clone-bundle --no-tags

stamp "== 6. Correcciones del árbol (Android 17) =="
DEV_MK="device/samsung/a9y18qlte/device.mk"
if ! grep -q "hardware/google/pixel/usb" "$DEV_MK"; then
  sed -i 's|^\(\s*\)hardware/google/pixel/power-libperfmgr \\|\1hardware/google/pixel/usb \\\n\1hardware/google/pixel/power-libperfmgr \\|' "$DEV_MK"
  stamp "device.mk: namespace hardware/google/pixel/usb añadido"
else
  stamp "device.mk: namespace ya correcto"
fi

# disable_configstore ya no existe como módulo en Android 17 (configstore está
# muerto en CP2A). Mismo cambio que LineageOS/android_device_sony_nile-common
# 7271f81. Sin esto el build aborta con "unknown module".
python3 - "$DEV_MK" <<'PY'
import re, sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
new = re.sub(r"# Configstore\nPRODUCT_PACKAGES \+= \\\n\s*disable_configstore\n\n?", "", src)
if new != src:
    open(path, "w", encoding="utf-8").write(new)
    print("device.mk: disable_configstore eliminado")
else:
    print("device.mk: sin disable_configstore")
PY

stamp "== 7. Comprobaciones previas (preflight) =="
# Detecta módulos inexistentes, HALs eliminados en Android 17 y repos rotos
# antes de gastar horas compilando.
if ! bash "$HOME/Proyectos/a9-crdroid-gapps/scripts/preflight.sh" "$WORKDIR"; then
  stamp "PREFLIGHT FALLÓ: corrige los errores de arriba antes de compilar."
  exit 1
fi

stamp "== 8. Compilación (mka bacon -j$JOBS) =="
export WITH_GAPPS=true
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR="$HOME/.ccache"
export CCACHE_COMPRESS=1
export CCACHE_COMPRESSLEVEL=6
ccache -M 50G >/dev/null

# shellcheck disable=SC1091
source build/envsetup.sh
lunch "lineage_${DEVICE}" cp2a user
mka bacon -j"$JOBS"

stamp "== 9. Resultado =="
ls -lh out/target/product/"$DEVICE"/*.zip
stamp "== ZIP listo; descárgalo con scp =="
