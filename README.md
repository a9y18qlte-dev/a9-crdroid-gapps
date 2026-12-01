# Port de crDroid 16.0 (Android 16) + GApps al Galaxy A9 2018

ROM: **crDroid 16.0** · Dispositivo: **SM-A920F / `a9y18qlte`** · SoC SDM660 · arm64 · non-A/B

## Qué hay en este repo

```text
.
├── local_manifests/
│   └── a9y18qlte.xml        ← device tree, kernel, vendor, hardware/samsung, GApps
├── .github/workflows/
│   └── build.yml            ← compila en GitHub Actions y sube el .zip
├── build.sh                 ← compilación local en una máquina
├── docs/PORT.md             ← qué revisar/ajustar en el port
└── README.md
```

## Piezas (verificadas)

| Pieza | Repo | Rama |
| --- | --- | --- |
| Device tree | `a9y18qlte-open/android_device_samsung_a9y18qlte` | `lineage-23.2` |
| Kernel 4.19 | `a9y18qlte-open/android_kernel_samsung_a9y18qlte` | `lineage-23.2` |
| Blobs | `a9y18qlte-open/android_vendor_samsung_a9y18qlte` | `lineage-23.2` |
| HAL Samsung | `LineageOS/android_hardware_samsung` | `lineage-22.2` |
| GApps | `MindTheGapps/vendor_gapps` | `baklava` (Android 16) |

El árbol ya incluye `crdroid_a9y18qlte.mk`, que hereda
`vendor/lineage/config/common_full_phone.mk` (crDroid mantiene esa ruta) y
activa GApps con `WITH_GAPPS=true`, heredando
`vendor/gapps/arm64/arm64-vendor.mk`.

## Opción 1 — CI en GitHub (recomendado)

> ⚠️ Si `gh workflow run` devuelve `Actions has been disabled for this user`,
> tu cuenta está restringida. Usa **Azure Pipelines** (`docs/AZURE.md`) o
> resuelve la restricción con soporte de GitHub.

```sh
git init -b main
git add .
git commit -m "Port crDroid 16.0 + GApps para a9y18qlte"
# crea el repo vacío en tu cuenta y luego:
git remote add origin git@github.com:<tu-usuario>/a9-crdroid-gapps.git
git push -u origin main
```

En GitHub: **Actions → Build crDroid - a9y18qlte (GApps) → Run workflow**.
Al terminar, el `.zip` queda en *Artifacts*.

> El runner gratuito tiene 4 vCPU / 16 GB y corta a las 6 h. Con ccache suele
> entrar, pero la primera build sin caché puede quedarse justa. Si falla por
> tiempo, usa un runner propio o un plan de pago con más núcleos.

## Opción 2 — VPS por horas (recomendado ahora)

Guía completa en [`docs/VPS.md`](docs/VPS.md). Resumen:

```sh
scp -r ~/Proyectos/a9-crdroid-gapps root@IP:/root/
ssh root@IP
bash /root/a9-crdroid-gapps/scripts/setup-buildhost.sh
bash /root/a9-crdroid-gapps/build.sh /root/android/crdroid-16
```

Hetzner `CPX41` (8 vCPU / 16 GB / 240 GB): build completa por menos de 1 €.

## Opción 3 — Azure Pipelines (no recomendado)

Solo viable pagando 40 $/mes: el plan gratuito corta los jobs a 60 minutos.
Detalles en [`docs/AZURE.md`](docs/AZURE.md).

## Opción 4 — Local

Requisitos: 16 GB RAM (o 16 GB de swap), 8+ núcleos, 250 GB libres, `repo`,
`git-lfs`, JDK 21, `ccache`.

```sh
chmod +x build.sh
./build.sh ~/android/crdroid-16
```

Salida: `out/target/product/a9y18qlte/crdroid-a9y18qlte-*.zip`

## Instalación en el teléfono

1. Bootloader desbloqueado y recovery compatible (TWRP/ofox de
   `a9y18qlte-open/a9y18qlte-recovery`).
2. `Format Data` (no solo wipe; vas a cambiar de ROM).
3. Flashea el `.zip`. **No flashes GApps aparte**: ya van incluidas.
4. Reinicia. El primer arranque tarda varios minutos.

No es un dispositivo A/B: nada de slots ni `fastboot --slot`.

## Avisos

- Build de **test-keys**: no pasa Play Integrity sin módulos (PlayIntegrityFix).
- Guarda el `recovery.img` de tu base stock para volver atrás.
- El proyecto original publica builds firmadas; comparar comportamiento
  conviene antes de reportar bugs.
