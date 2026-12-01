# Compilar en un VPS (recomendado)

Azure Pipelines **no sirve** para esto: el plan gratuito exige suscripción de
Azure (tarjeta) y limita cada job a **60 minutos**; quitar el límite cuesta
**40 $/mes**. Un VPS con facturación por horas compila lo mismo por céntimos.

## Especificaciones mínimas

| Recurso | Mínimo | Recomendado |
| --- | --- | --- |
| vCPU | 8 | 16 |
| RAM | 16 GB | 32 GB |
| Disco | 200 GB SSD | 300 GB SSD |
| OS | Ubuntu 24.04 | Ubuntu 24.04 |

Ejemplos (Hetzner Cloud, facturación horaria, ~0,04–0,10 €/h):
`CPX41` (8 vCPU / 16 GB / 240 GB) o `CPX51` (16 vCPU / 32 GB / 360 GB).
Con la nube por horas, una build cuesta **menos de 1 €** y puedes destruir el
servidor después.

## 1. Crear el servidor

1. <https://console.hetzner.com> → *New project* → *Add server*.
2. Imagen: **Ubuntu 24.04**. Tipo: `CPX41` o superior.
3. Añade tu **clave SSH** (o usa la del panel).
4. Crea y apunta la IP.

## 2. Provisionar

```sh
scp -r ~/Proyectos/a9-crdroid-gapps root@IP:/root/
ssh root@IP
bash /root/a9-crdroid-gapps/scripts/setup-buildhost.sh
```

Instala paquetes, `repo`, JDK 21, `ccache` y swap si hace falta.

## 3. Compilar

```sh
bash /root/a9-crdroid-gapps/build.sh /root/android/crdroid-16
```

- `repo sync`: 20–40 min (usa `--partial-clone`).
- Build limpia: 1,5–3 h con 16 vCPU.
- Rebuild con ccache: 20–40 min.

Para que sobreviva a desconexiones:

```sh
tmux new -s build
```

## 4. Descargar el ZIP

```sh
scp root@IP:/root/android/crdroid-16/out/target/product/a9y18qlte/*.zip .
```

## 5. Apagar

**Destruye el servidor** al terminar (o apágalo): el disco se factura aunque
esté apagado.

## Alternativas si no quieres pagar nada

| Opción | Coste | Pega |
| --- | --- | --- |
| GitHub Actions | 0 € | tu cuenta está restringida; hay que resolverlo con soporte |
| Build local (`build.sh`) | 0 € | 4 núcleos / 5,7 GB RAM: 12–24 h y riesgo de OOM |
| Azure Pipelines | 40 $/mes | límite 60 min en el plan gratuito |

## Errores típicos

- **`repo sync` se corta**: relanzar; es reanudable.
- **Disco lleno a mitad de build**: usa un plan con 300 GB o borra
  `out/` y reconstruye.
- **OOM con 16 GB**: el script añade 16 GB de swap; aun así, 32 GB es lo cómodo.
- **Falla `neverallow`**: ver `docs/PORT.md`, sección 3.
