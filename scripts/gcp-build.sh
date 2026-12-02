#!/usr/bin/env bash
#
# Provisiona una VM gratuita (crédito de Google Cloud) y compila la ROM ahí.
#
# Se ejecuta en el PC local con gcloud ya autenticado:
#   bash scripts/gcp-build.sh
#
# Salida:
#   10 = no hay cuenta de facturación (falta activar la prueba gratuita de $300)
#    0 = VM creada y compilación lanzada
#
# La VM se autodestruye a las 8 h para no consumir crédito de más.

set -uo pipefail

export PATH="$HOME/google-cloud-sdk/bin:$PATH"

PROJECT_ID="${PROJECT_ID:-a9-lineage-build}"
ZONE="${ZONE:-us-central1-a}"
INSTANCE="${INSTANCE:-a9-build}"
MACHINE="${MACHINE:-n2-standard-16}"
DISK_GB="${DISK_GB:-250}"
MAX_HOURS="${MAX_HOURS:-8}"

say() { echo "[$(date '+%H:%M:%S')] $*"; }

BILLING=$(gcloud billing accounts list --filter=open=true --format="value(name)" 2>/dev/null | head -1)
if [ -z "$BILLING" ]; then
  say "NO_BILLING: no hay cuenta de facturación abierta."
  exit 10
fi
say "cuenta de facturación: $BILLING"

if ! gcloud projects describe "$PROJECT_ID" >/dev/null 2>&1; then
  say "creando proyecto $PROJECT_ID"
  gcloud projects create "$PROJECT_ID" --name="A9 Lineage Build" || exit 1
fi

gcloud config set project "$PROJECT_ID" >/dev/null 2>&1
gcloud billing projects link "$PROJECT_ID" --billing-account="$BILLING" >/dev/null 2>&1 \
  || { say "no pude vincular facturación al proyecto"; exit 1; }

say "habilitando Compute Engine"
gcloud services enable compute.googleapis.com --project="$PROJECT_ID" >/dev/null 2>&1

if gcloud compute instances describe "$INSTANCE" --zone="$ZONE" >/dev/null 2>&1; then
  say "la VM $INSTANCE ya existe"
else
  say "creando red y regla SSH"
  gcloud compute networks describe a9net >/dev/null 2>&1 \
    || gcloud compute networks create a9net --subnet-mode=auto >/dev/null 2>&1
  gcloud compute firewall-rules describe a9-allow-ssh >/dev/null 2>&1 \
    || gcloud compute firewall-rules create a9-allow-ssh --network=a9net \
         --allow=tcp:22 --source-ranges=0.0.0.0/0 >/dev/null 2>&1

  say "creando VM $INSTANCE ($MACHINE, ${DISK_GB}GB SSD, máx ${MAX_HOURS}h)"
  gcloud compute instances create "$INSTANCE" \
    --zone="$ZONE" \
    --machine-type="$MACHINE" \
    --image-family=ubuntu-2404-lts-amd64 \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size="${DISK_GB}GB" \
    --boot-disk-type=pd-ssd \
    --network=a9net \
    --max-run-duration="${MAX_HOURS}h" \
    --instance-termination-action=DELETE \
    --metadata=startup-script-url=https://raw.githubusercontent.com/steaks-base/a9-crdroid-gapps/main/scripts/cloud-startup.sh
fi

IP=$(gcloud compute instances describe "$INSTANCE" --zone="$ZONE" \
     --format="value(networkInterfaces[0].accessConfigs[0].natIP)" 2>/dev/null)
say "VM lista: $INSTANCE ($IP) — compilando"
echo "$IP"
