#!/usr/bin/env bash
#
# oracle-build.sh — build de LineageOS 24.0 + MindTheGapps en Oracle Cloud
# Always Free: VM Arm Ampere A1 Flex (ARM64), 4 OCPU / 24 GB RAM / 200 GB disco.
#
# Requisitos previos (en la máquina que corre este script):
#   · OCI CLI autenticado (oci setup-config --auth-type API_KEY --regional us-ashburn-1)
#   · ORACLE_COMPARTMENT_ID=<compartment oci>
#   · ORACLE_IMAGE_OCID=<ubuntu arm64 image oci>
#
# Uso:
#   ORACLE_COMPARTMENT_ID=ocid1.compartment..::x  ORACLE_IMAGE_OCID=Canonical.UbuntuServer.Aarch64.24.04.aarch64_64-20240930 \
#     bash scripts/oracle-build.sh
#
# Después el build remoto corre el flujo completo: deps → repo init/sync →
# patch namespace → preflight → lunch → mka bacon.

set -euo pipefail

REGION="${ORACLE_REGION:-us-ashburn-1}"
SHAPE="${ORACLE_SHAPE:-VM.Standard.A1.Flex}"
OCPUS="${ORACLE_OCPUS:-4}"
MEMORY="${ORACLE_MEMORY:-24}"
DISK_GB="${ORACLE_DISK_GB:-100}"
IMAGE_OCID="${ORACLE_IMAGE_OCID:-Canonical.UbuntuServer.Aarch64.24.04.aarch64_64-20240930}"
NAME="a9y18qlte-builder"
SSH_USER="${ORACLE_SSH_USER:-ubuntu}"
KEY="${ORACLE_SSH_KEY:-/home/luis/.ssh/id_ed25519}"
AD_JSON=$(oci os availability-domain list -c "$REGION" -f ocid1.availabilitydomain..::unique --query 'data[0].location' -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)["location"])')
AD=$(echo "$AD_JSON" | tr -d '"')
COMPARTMENT="${ORACLE_COMPARTMENT_ID:?setea ORACLE_COMPARTMENT_ID}"

log() { echo "[$(date '+%H:%M:%S')] $*" | tee -a /tmp/opencode/oracle-build.log; }

log "== creando VM $SHAPE ($OCPUS OCPU / ${MEMORY}GB / ${DISK_GB}GB) en $REGION =="
VM_JSON=$(oci os vm create \
  --availability-domain "$AD" \
  --compartment-id "$COMPARTMENT" \
  --shape "$SHAPE" \
  --size "$OCPUS" \
  --memory "$MEMORY" \
  --os-name "Canonical Ubuntu 24.04" \
  --os-version "24.04" \
  --image-id "$IMAGE_OCID" \
  --disk-size "$DISK_GB" \
  --display-name "$NAME" \
  --ssh-authorized-key-file "$KEY" \
  --wait-for-state RUNNING \
  --json)
VM_ID=$(echo "$VM_JSON" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["id"])')
echo "$VM_ID" > /tmp/opencode/oracle-vm-id
log "VM creada: $VM_ID"

log "== public ip =="
IP=$(oci os vm public-ip get --vm-id "$VM_ID" -c "$REGION" | python3 -c 'import sys,json;print(json.load(sys.stdin)["data"]["ip-address"])')
log "IP: $IP"

log "== entorno remoto =="
REMOTE_SETUP=$(cat <<'EOS'
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq git git-lfs bc bison build-essential ccache curl flex g++-multilib gcc-multilib gnupg gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev liblz4-tool libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush rsync schedtool squashfs-tools xsltproc zip zlib1g-dev python3 openjdk-21-jdk-headless ripgrep rsync
git lfs install --skip-repo
mkdir -p /home/ubuntu/bin
curl -s https://storage.googleapis.com/git-repo-downloads/repo > /home/ubuntu/bin/repo
chmod a+rx /home/ubuntu/bin/repo
git config --global user.name "a9 builder"
git config --global user.email "builder@localhost"
mkdir -p /home/ubuntu/android/lineage-24.0
cd /home/ubuntu/android/lineage-24.0
if [ ! -d .repo ]; then
  repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --partial-clone --clone-filter=blob:limit=10M
  mkdir -p .repo/local_manifests
  cp -f /home/ubuntu/Proyectos/a9-crdroid-gapps/local_manifests/lineage-24.0.xml .repo/local_manifests/
  repo sync -c -j4
fi
cd /home/ubuntu/android/lineage-24.0
bash /home/ubuntu/Proyectos/a9-crdroid-gapps/scripts/preflight.sh /home/ubuntu/android/lineage-24.0 || exit 1
export PATH="/home/ubuntu/bin:$PATH"
export WITH_GAPPS=true
export WITH_DEXPREOPT=false
export LC_ALL=C
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR=/home/ubuntu/.ccache
export CCACHE_COMPRESS=1
export CCACHE_COMPRESSLEVEL=6
export CCACHE_MAXSIZE=20G
export GOGC=50
export GOMEMLIMIT=3GiB
export GOMAXPROCS=3
export JOBS=4
source build/envsetup.sh
lunch "lineage_a9y18qlte cp2a user"
setsid nohup bash /home/ubuntu/Proyectos/a9-crdroid-gapps/scripts/run-build.sh /home/ubuntu/android/lineage-24.0 4 >> /home/ubuntu/android/lineage-24.0/build.log 2>&1 < /dev/null &
EOS
)
log "== ejecutando setup+build remoto =="
oci os exec -c "$COMPARTMENT" --vm "$VM_ID" --ssh -i "$KEY" -p 22 -l "$SSH_USER" --command "bash -lc '$REMOTE_SETUP'"

log "== TERMINADO (el build corre en background remota; consulta /tmp/opencode/oracle-build.log y luego el status remoto) =="
