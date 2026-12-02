# Compilación local con descansos (a9y18qlte)

Guía de la vía local: es la única gratis que cabe en el PC, pero también la
más lenta (4 núcleos, 5.7 GB RAM).

## Antes de empezar (una sola vez)

El build necesita swap de verdad; sin él muere por falta de memoria:

```bash
sudo mkswap /swapfile && sudo swapon /swapfile && free -h
```

Debe aparecer `Swap:` con ~37 GB (5.7 GB de zram + 32 GB de swapfile).

Si vas a dejar el portátil compilando, **no cierres la tapa**: en KDE la
suspensión automática ya está desactivada (`AutoSuspendAction=0`), pero
cerrar la tapa suspende por defecto (`HandleLidSwitch=suspend`).

## Lanzar

```bash
setsid nohup bash ~/Proyectos/a9-crdroid-gapps/scripts/build-supervised.sh \
  >/tmp/opencode/launch.log 2>&1 < /dev/null &
```

Hace todo:

| Qué | Cómo |
|---|---|
| Compila | `run-build.sh` con `-j4`, `WITH_DEXPREOPT=false`, ccache 50 GB |
| Descansa | 10 min cada 60 min de trabajo real (SIGSTOP/SIGCONT al grupo) |
| No suspende | `systemd-inhibit --what=sleep:idle` |
| Escribe estado | `/tmp/opencode/build-status` |

Para cambiar el ritmo:

```bash
ACTIVE=3600 REST=600 bash scripts/build-supervised.sh   # 60/10 (por defecto)
REST=0 bash scripts/build-supervised.sh                 # sin descansos
ACTIVE=2700 REST=300 bash scripts/build-supervised.sh   # 45/5
```

## Ver el estado

```bash
bash ~/Proyectos/a9-crdroid-gapps/scripts/build-status.sh
```

```
ESTADO: 🟢 compilando
TIEMPO: activo 3h 12m | descanso 0h 20m | total 3h 32m (desde 21:30)
PROGRESO: 43% 12045/28690  ·  quedan ~4h 10m activos
DESCANSO: descanso en 0h 38m (600s)
TEMP: 71.2°C | RAM: 3.1/6 GB | SWAP: 4.2/38 GB
```

## Parar

```bash
touch /tmp/opencode/rest-cycle.stop   # no aplica al supervisor
pkill -f "[b]uild-supervised.sh"      # corta el supervisor
pkill -f "[m]ka bacon"                # y el build
```

## Coste de los descansos

10 min por hora son **+17 % de tiempo total**. Con 4 núcleos eso son unas
2 horas extra en un build de 12. Sirven para que la CPU no sostenga 70 °C+
durante medio día; si prefieres velocidad pura, `REST=0`.

## Después

El zip queda en:

```
out/target/product/a9y18qlte/lineage-24.0-*-UNOFFICIAL-a9y18qlte.zip
```
