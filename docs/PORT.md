# Port a crDroid 16.0 — checklist técnica

## Estrategia

No se porta un árbol de otro teléfono. El device tree de `a9y18qlte-open` ya
está validado contra LineageOS 23.2 (Android 16), que comparte generación con
crDroid 16.0. El trabajo real es **adaptar la capa de producto y la sepolicy**,
no reescribir hardware.

## 1. Capa de producto

`crdroid_a9y18qlte.mk` ya existe y hereda:

```make
$(call inherit-product, vendor/lineage/config/common_full_phone.mk)
```

crDroid mantiene la ruta `vendor/lineage` como compatibilidad, así que esto
sigue siendo válido. Verifica tras `repo sync` que exista:

```sh
ls vendor/lineage/config/common_full_phone.mk
```

Si en tu rama de crDroid cambia de nombre, ajusta el `inherit` en
`crdroid_a9y18qlte.mk` (y en `lineage_a9y18qlte.mk` si quieres mantener ambos).

## 2. GApps

```sh
export WITH_GAPPS=true     # ANTES de lunch
lunch crdroid_a9y18qlte-user
```

- `vendor/gapps` viene de `MindTheGapps/vendor_gapps`, rama `baklava`.
- Si `lunch` no incluye GApps, comprueba que el proyecto está sincronizado y que
  existe `vendor/gapps/arm64/arm64-vendor.mk`.
- Permisos de apps privilegiadas: si aparece
  `PrivappPermissions violation: ...`, añade la firma o el permiso en
  `vendor/gapps/etc/permissions/` o desactiva esa comprobación solo para debug
  con `PRODUCT_PACKAGES += ...` NO recomendado.

## 3. Sepolicy

Es la causa número uno de bootloop en un port entre bases distintas.

```sh
mka sepolicy
```

Errores típicos: `neverallow` sobre dominios del device tree (cámara, NFC, IMS,
Dolby). Solución correcta: añadir la regla en `sepolicy/vendor/*.te` del device
tree, no relajar `neverallow` global.

## 4. Overlays

- `overlay/` y `overlay-lineage/` se aplican igual.
- Si crDroid define un overlay con el mismo paquete, gana el último en
  `PRODUCT_PACKAGE_OVERLAYS`. Revisa duplicados con:

```sh
grep -rn "PRODUCT_PACKAGE_OVERLAYS" device/samsung/a9y18qlte/
```

## 5. Kernel y vendor

No cambian respecto a Lineage 23.2:

- `TARGET_KERNEL_SOURCE := kernel/samsung/a9y18qlte`
- `TARGET_KERNEL_CONFIG := vendor/sdm660-perf_defconfig vendor/a9y18qlte.config`
- Blobs en `vendor/samsung/a9y18qlte` (base stock `A920FXXS7CVH1`, Android 10).

Si crDroid 16.0 sube el `minSdkVersion` de VINTF por encima del que declaran los
blobs, verás errores de `checkvintf` en el primer arranque: se resuelve
ajustando `compatibility_matrix.xml` / `device_framework_matrix.xml` del device
tree, no los blobs.

## 6. Primer arranque y depuración

```sh
adb logcat -b all          # desde que aparece el logo
adb shell dmesg            # kernel
adb shell getprop | grep -i crdroid
```

Si no llega a ADB:

- recovery → `Advanced → Log` y revisar el error de instalación;
- comprobar que formateaste `/data` (venías de otra ROM);
- verificar que el `.zip` es de `a9y18qlte` y no de otro device.

## 7. Forkear el device tree (recomendado para iterar)

```sh
gh repo fork a9y18qlte-open/android_device_samsung_a9y18qlte --clone
cd android_device_samsung_a9y18qlte
git switch -c crdroid-16.0
# ...cambios...
git push -u origin crdroid-16.0
```

Y en `local_manifests/a9y18qlte.xml`:

```xml
<project name="<tu-usuario>/android_device_samsung_a9y18qlte"
         path="device/samsung/a9y18qlte"
         remote="github" revision="crdroid-16.0" />
```

Ventaja: CI compila tus cambios sin tocar el árbol original y puedes abrir PRs
upstream.

## Orden de trabajo sugerido

1. Build limpia sin GApps → confirmar que arranca.
2. Activar `WITH_GAPPS` → confirmar arranque con Play Store.
3. Arreglar sepolicy/overlays que fallen.
4. Solo entonces añadir tweaks propios.
