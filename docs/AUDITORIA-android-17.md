# Auditoría del árbol contra Android 17 (LineageOS 24.0)

Fecha: 2026-12-01
Dispositivo: Samsung Galaxy A9 2018 (`a9y18qlte`, SM-A920F, sdm660)
Árbol: `~/android/lineage-24.0` (1246 proyectos)

Objetivo: encontrar **antes de compilar** todo lo que rompería el build en
Android 17, sin gastar horas de VM ni tocar el compilador.

---

## Método

Sin compilar nada, se construyó un índice de **55 281 módulos** leyendo
`name: "..."` de todos los `Android.bp` y `LOCAL_MODULE` de todos los
`Android.mk` del árbol (excluyendo `out/` y `.repo/`). Después se cruzó con
los **223 paquetes** que el device tree añade a `PRODUCT_PACKAGES`, y se
revisaron las interfaces declaradas en `manifest.xml`.

Todo esto está automatizado en `scripts/preflight.sh` (14 s, sin compilar).

---

## Resultado

| Comprobación | Estado |
|---|---|
| 1246 proyectos con HEAD válido | ✅ |
| Ramas `lineage-24.0` en hardware/samsung y hardware/lineage | ✅ |
| 223 `PRODUCT_PACKAGES` resuelven a un módulo real | ✅ |
| Sin HALs eliminados en Android 17 en device.mk / manifest | ✅ |
| Sin `hardware/samsung/hidl/{fastcharge,vibrator,livedisplay,consumerir}` | ✅ |
| `BOARD_VNDK_VERSION` | ⚠️ ignorado por el build (VNDK eliminado) |

---

## Defecto encontrado y corregido

### `disable_configstore` en `PRODUCT_PACKAGES`

`device/samsung/a9y18qlte/device.mk` pedía el módulo `disable_configstore`,
que **no existe en ninguna parte del árbol**. El commit `357c0ff`
("Drop the configstore HAL") quitó el HAL pero añadió ese paquete como
sustituto; el módulo nunca existió.

En Android 17 el configstore está muerto y el paquete sobra. Se eliminó,
igual que hizo LineageOS upstream:

```
LineageOS/android_device_sony_nile-common 7271f81
nile-common: Remove disable_configstore from PRODUCT_PACKAGES
"Configstore is dead in CP2A."
```

Commit local en el device tree: `8bacd9e`.

Como el repo `a9y18qlte-open/android_device_samsung_a9y18qlte` es de solo
lectura para esta cuenta, `scripts/cloud-build.sh` aplica el mismo cambio con
un parche idempotente antes de compilar (produce un `device.mk` idéntico al
commit local).

Sin este arreglo, el build habría abortado con un error de módulo
desconocido **después** de horas de compilación.

---

## Verificado como correcto (no tocar)

- `hardware/samsung` en `lineage-24.0` conserva solo los HIDL que AOSP aún
  tiene: `keymaster@4.0`, `radio@1.3`, `gnss@2.1`, `sensors@1.0-impl`.
  Los cuatro HAL que rompían el build en la rama 22.2
  (`vendor.lineage.fastcharge@1.0`, `vendor.lineage.livedisplay@2.0`,
  `android.hardware.vibrator@1.0`, `android.hardware.ir@1.0`) ya no están.
- `vendor.lineage.livedisplay-service.samsung-qcom` y
  `vendor.lineage.touch-service.samsung` existen como **AIDL** en
  `hardware/samsung/aidl/`, que es lo que Android 17 espera.
- `libhidltransport` y `libhwbinder` siguen en el árbol
  (`system/libhidl`, `system/libhwbinder`): los blobs de Samsung de Android 10
  los necesitan y se pueden seguir empaquetando.
- `sound_trigger.primary.sdm660` y `gralloc.sdm660` no aparecen como módulos
  literales porque Soong los genera desde `sound_trigger.primary.%s` y
  `gralloc.%s` según `TARGET_BOARD_PLATFORM`. El preflight los reconoce como
  nombres con plantilla.
- Los tipos SELinux del device tree (`sysfs_lcd`,
  `sysfs_livedisplay_tuneable`, `hal_lineage_livedisplay_sysfs`) siguen
  definidos en `device/lineage/sepolicy/common`.

---

## Riesgos que quedan (no rompen el build, sí el arranque)

1. **VNDK eliminado.** `BOARD_VNDK_VERSION := current` se ignora
   (`build/make/core/config.mk` lo vacía). Los blobs viejos de Samsung
   (Android 10) esperaban VNDK 30; ahora enlazan contra las bibliotecas del
   vendor directamente. Si algo falla al arrancar, el síntoma típico es un
   `dlopen` fallido en `logcat` por `libc.so`/`libcutils.so`.
2. **HALs HIDL de runtime.** `init.a9y18qlte.rc` arranca servicios
   `keymaster@3.0`, `gatekeeper@1.0` y `contexthub@1.0`. Si el árbol no
   empaqueta esos binarios, el servicio no arranca (no rompe el build).
   Con `hardware/samsung` en 24.0 lo normal es que los sustituyan las
   versiones AIDL de `hardware/samsung/aidl/`.
3. **`assemble_vintf` no valida contra la matriz del framework** en este
   árbol (`assemble_vintf -i … -o …`, sin `-c`), así que un HAL declarado
   de más no da error de compilación, solo de runtime.

---

## Cómo repetir la auditoría

```bash
bash scripts/preflight.sh                 # árbol por defecto
bash scripts/preflight.sh /ruta/al/arbol  # otro árbol
```

Sale con código 1 si hay algo que rompería el build. `scripts/cloud-build.sh`
lo ejecuta automáticamente después del `repo sync` y **aborta antes de
compilar** si falla.
