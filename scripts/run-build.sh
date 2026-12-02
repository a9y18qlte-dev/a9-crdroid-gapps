#!/usr/bin/env bash
#
# Lanza la compilación de LineageOS 24.0 + GApps para a9y18qlte.
# Pensado para correr dentro de una unidad systemd (sobrevive a reinicios
# del servidor de OpenCode). No hace repo sync: asume fuentes ya descargadas.
#
# Uso:
#   ./run-build.sh [directorio_de_trabajo] [jobs]
#
# Log: <directorio_de_trabajo>/build.log

set -uo pipefail

DEVICE="a9y18qlte"
# LineageOS 24.0 usa release configs: lunch <producto> <release> <variant>
LUNCH_PRODUCT="lineage_${DEVICE}"
LUNCH_RELEASE="${LUNCH_RELEASE:-cp2a}"
LUNCH_VARIANT="${LUNCH_VARIANT:-user}"
LUNCH_TARGET="$LUNCH_PRODUCT $LUNCH_RELEASE $LUNCH_VARIANT"
WORKDIR="${1:-$HOME/android/lineage-24.0}"
JOBS="${2:-4}"
LOG="$WORKDIR/build.log"

cd "$WORKDIR" || { echo "no existe $WORKDIR"; exit 1; }

stamp() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

{
  stamp "== build LineageOS 24.0 iniciada (jobs=$JOBS) =="

  export PATH="$HOME/bin:$PATH"
  export WITH_GAPPS=true
  # El dexpreopt (dex2oat de cada app) se lleva una parte grande del build.
  # Sin él el zip sale antes; el primer arranque del móvil tarda algo más.
  export WITH_DEXPREOPT="${WITH_DEXPREOPT:-false}"
  export LC_ALL=C
  # soong_build es Go: bajar GOGC reduce el pico de memoria a costa de algo
  # de CPU. En 6 GB de RAM evita que el analisis se vaya a 40 GB de swap.
  export GOGC="${GOGC:-50}"
  # Limite duro y suave del heap de Go (soong_build): si se acerca, hace GC
  # en vez de seguir creciendo y arrastrar todo el sistema al swap.
  export GOMEMLIMIT="${GOMEMLIMIT:-3GiB}"
  export GOMAXPROCS="${GOMAXPROCS:-3}"
  export USE_CCACHE=1
  export CCACHE_EXEC=/usr/bin/ccache
  export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
  export CCACHE_COMPRESS=1
  export CCACHE_COMPRESSLEVEL=6
  export CCACHE_MAXSIZE=50G

  ccache -M 50G >/dev/null 2>&1 || true
  stamp "ccache: $(ccache -s 2>/dev/null | awk '/cache size/{print; exit}')"

  SWAP_MB=$(awk '/^SwapTotal:/{print int($2/1024)}' /proc/meminfo)
  stamp "swap total: ${SWAP_MB} MB | RAM: $(awk '/^MemTotal:/{print int($2/1048576)}' /proc/meminfo) GB"
  if [ "$SWAP_MB" -lt 16000 ]; then
    stamp "AVISO: menos de 16 GB de swap. El build puede morir por falta de memoria."
    stamp "       Activa el swapfile antes:  sudo swapon /swapfile"
  fi

  if [ ! -f build/envsetup.sh ]; then
    stamp "ERROR: no encuentro build/envsetup.sh (árbol incompleto)"
    exit 1
  fi

  # shellcheck disable=SC1091
  source build/envsetup.sh

  stamp "lunch $LUNCH_TARGET"
  lunch "$LUNCH_TARGET" || { stamp "ERROR: lunch falló"; exit 1; }

  stamp "mka bacon -j$JOBS"
  mka bacon -j"$JOBS"
  rc=$?

  stamp "mka terminó con código $rc"
  if [ "$rc" -eq 0 ]; then
    ls -lh out/target/product/"$DEVICE"/*.zip 2>/dev/null
    stamp "== ZIP listo =="
  else
    stamp "== BUILD FALLÓ; últimas líneas =="
    ls -l out/target/product/"$DEVICE"/*.zip 2>/dev/null || true
  fi
  exit "$rc"
} >> "$LOG" 2>&1
