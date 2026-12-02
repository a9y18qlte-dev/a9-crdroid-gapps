#!/bin/bash
#
# Startup script de la VM de Google Cloud: crea el usuario "builder" y lanza
# la compilación de LineageOS 24.0 + GApps con cloud-build.sh.
#
# Se ejecuta automáticamente al arrancar la VM (metadata startup-script-url).

exec > /var/log/a9-startup.log 2>&1
set -x

if [ -e /var/lib/a9-build-started ]; then
  echo "ya lanzado antes; nada que hacer"
  exit 0
fi
touch /var/lib/a9-build-started

id builder >/dev/null 2>&1 || useradd -m -s /bin/bash builder
echo 'builder ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder

echo "== esperando red =="
for i in $(seq 1 30); do
  curl -sfI https://github.com >/dev/null && break
  sleep 5
done

su - builder -c 'curl -fsSL https://raw.githubusercontent.com/steaks-base/a9-crdroid-gapps/main/scripts/cloud-build.sh -o ~/cloud-build.sh && bash ~/cloud-build.sh'

echo "== FIN (código $?) =="
