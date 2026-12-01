#!/usr/bin/env bash
#
# Provisiona un Ubuntu 24.04 (VPS o bare metal) para compilar Android.
# Uso:  bash setup-buildhost.sh
#
set -euo pipefail

echo "==> Paquetes"
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  bc bison build-essential ccache curl flex g++-multilib gcc-multilib \
  git git-lfs gnupg gperf imagemagick lib32ncurses-dev lib32z1-dev \
  libelf-dev liblz4-tool libssl-dev libxml2 libxml2-utils lzop \
  pngcrush rsync squashfs-tools xsltproc zip zlib1g-dev \
  openjdk-21-jdk python3 unzip

git lfs install --system

echo "==> repo"
mkdir -p "$HOME/bin"
curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo"
chmod +x "$HOME/bin/repo"
grep -q 'HOME/bin' "$HOME/.bashrc" || echo 'export PATH="$HOME/bin:$PATH"' >> "$HOME/.bashrc"
export PATH="$HOME/bin:$PATH"

echo "==> Swap (si hay menos de 32 GB de RAM)"
RAM_GB=$(free -g | awk '/^Mem:/{print $2}')
if [ "${RAM_GB:-0}" -lt 32 ]; then
  if [ ! -f /swapfile ]; then
    sudo fallocate -l 16G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=16384
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
  fi
fi

echo "==> Disco"
df -h /

echo
echo "Listo. Compila con:"
echo "  ~/a9-crdroid-gapps/build.sh ~/android/crdroid-16"
