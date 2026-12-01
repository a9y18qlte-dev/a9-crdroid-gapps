# Compilar en Azure Pipelines

> ⛔ **No recomendado para este proyecto.** El plan gratuito de agentes
> Microsoft-hosted exige vincular una suscripción de Azure (tarjeta) y limita
> cada job a **60 minutos**; Android necesita 3-5 h. Quitar el límite cuesta
> **40 $/mes**. Usa `docs/VPS.md` o GitHub Actions.
>
> Este documento se mantiene solo por si en el futuro compras capacidad.

GitHub Actions está bloqueado en tu cuenta, así que usamos Azure DevOps.

## 1. Crear cuenta y proyecto (una vez)

1. Entra en <https://dev.azure.com> e inicia sesión con tu cuenta Microsoft.
2. Crea una organización si no la tienes.
3. **New project** → nombre `a9-crdroid` → visibilidad **Public** (así tienes más
   minutos gratis) → Create.

## 2. Subir el código a Azure Repos

Opcional pero recomendado: evita depender de GitHub mientras tu cuenta siga
restringida.

```fish
cd ~/Proyectos/a9-crdroid-gapps
git remote add azure https://dev.azure.com/TU-ORG/a9-crdroid/_git/a9-crdroid
git push azure main
```

Si te pide credenciales, usa un **PAT de Azure DevOps** (User settings →
Personal access tokens → scope *Code: Read & Write*).

> En Azure Repos el repo debe existir antes: *Repos → Files → Initialize*.

## 3. Crear el pipeline

1. **Pipelines → New pipeline**.
2. *Where is your code?* → **Azure Repos Git** (o GitHub si prefieres).
3. Selecciona el repo.
4. *Configure* → **Existing Azure Pipelines YAML file** →
   `/azure-pipelines.yml`.
5. **Run**.

Parámetros por defecto: `romBranch=16.0`, `withGapps=true`.
Con esos valores se compila crDroid 16.0 con MindTheGapps incluido.

## 4. Recoger el resultado

Al terminar, en la ejecución → pestaña **Artifacts** →
`crdroid-a9y18qlte-gapps`. Dentro está
`crdroid-a9y18qlte-*.zip`, listo para flashear.

## Límites reales del plan gratuito

| Recurso | Valor |
| --- | --- |
| Minutos/mes | 1.800 (≈ 4-6 builds con ccache) |
| Agente | 4 vCPU, 16 GB RAM, Ubuntu 24.04 |
| Disco útil | ~80 GB tras la limpieza del pipeline |
| Tiempo máximo por job | 350 min (configurado) |

El pipeline usa `repo init --partial-clone` para reducir el peso de las fuentes.
Aun así, el disco es el punto más frágil: el paso *Liberar espacio* aborta si
quedan menos de 90 GB. Si te pasa, la alternativa es un VPS con 200 GB+.

## Solución de problemas

- **`Actions has been disabled` en GitHub**: es la cuenta, no el YAML; no afecta
  a Azure.
- **Falla `repo sync` por red**: relanzar el job; `repo sync` es reanudable.
- **Falla por `neverallow` en sepolicy**: ver `docs/PORT.md`, sección 3.
- **Se queda sin minutos**: las builds posteriores aprovechan la cache de ccache,
  la primera es la cara.
