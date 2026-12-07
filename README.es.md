<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**Diagnóstico de ejecución local en macOS y limpieza reversible de almacenamiento para flujos de desarrollo con IA.**
<br><sub>La capa de higiene de ejecución y almacenamiento bajo tu ADE (Agentic Development Environment).</sub>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · **Español** · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) · [Cambios](CHANGELOG.md) · [Verificación 0.15.1](docs/VERIFICATION-0.15.1.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.15.1-76.pkg` (Universal 2) desde [GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
- **`CleanNestMCP` integrado de solo lectura (17 herramientas)**: incluye la CLI de solo lectura `cleannest` (9 comandos) y un servidor MCP stdio de 17 herramientas para que tus agentes de código auditen disco, procesos MCP huérfanos, puertos por Git Worktree, margen de memoria unificada y eficiencia ADE/CI local sin permisos destructivos.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="Vista clara de CleanNest con evidencia de limpieza y recuperación en la Papelera">
      <p align="center"><sub><strong>Evidencia por elemento y limpieza reversible (Claro)</strong> · Revisa candidatos de disco antes de actuar; todo se mueve a la Papelera con registro de restauración</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="Vista oscura de CleanNest con procesos MCP huérfanos, puertos y memoria unificada">
      <p align="center"><sub><strong>Procesos MCP, puertos y memoria unificada (Oscuro)</strong> · Detecta ayudantes MCP huérfanos, puertos expuestos en LAN y margen <code>3B–120B</code> en Apple Silicon</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Datos sintéticos de demostración (<code>CLEANNEST_DEMO=1</code>) · Interfaz nativa real en macOS · Sin archivos ni procesos privados</sub></p>

## Novedades de v0.15.1 (Build 76)

**La versión v0.15.1 (Build 76)** es la entrega de **Eficiencia ADE y Gobernanza de Contexto**: manteniendo los 5 espacios de trabajo sin añadir elementos a la barra lateral, incorpora base de privacidad codificada, auditoría profunda de solo lectura de LaunchAgent en 4 categorías, inspección de solo lectura de eficiencia/contexto ADE y clasificación térmica de artefactos de compilación. Supera localmente **698 pruebas XCTest** (`0` fallos, `2` omitidas por condición), `CleanNestSelfTest` y la auditoría trilingüe estricta de **4,606 claves** (`0` faltantes / `0` por revisar) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.15.1](docs/VERIFICATION-0.15.1.md)):

- **Base de privacidad y lector plist por lista blanca a nivel de bytes**: añade `PrivacyPathDenylist` no configurable (hasta 32 saltos de enlace simbólico, Fail-Closed) para bloquear `.env*`, `.secrets`, `.ssh`, `.gnupg`, `.aws` y rutas con `vault` antes de abrir archivos; migra la lectura de plists de LaunchAgent a `LaunchdPlistAllowlistReader` (búfer acotado de `512 KiB` borrado con `memset_s`, sin respaldo en `PropertyListSerialization`, omitiendo estructuralmente `EnvironmentVariables`).
- **Auditoría profunda de solo lectura de LaunchAgent (4 categorías)**: integrada en el diagnóstico de entorno como inspección visible / de solo lectura para **tareas programadas rotas**, **procesos fantasma con código de salida `127`**, **residuos en `~/Library/LaunchAgents`** (solo `lstat`) y **demonios desactivados con pesos fríos**. Nunca resta de `healthScore` ni amplía criterios de limpieza; para código `127` solo ofrece un comando `launchctl bootout` copiable sin ejecutar desinstalaciones en tu nombre.
- **Inspección de solo lectura de eficiencia y contexto ADE**: integrada en el espacio de agentes sin añadir pestañas laterales; toda función es estrictamente **visible / inspección de solo lectura** y nunca modifica ni limpia archivos automáticamente:
  - **Radar de impuesto de contexto**: permite consultar bytes, líneas y **tokens aproximados estimados por bytes** (no conteo exacto de tokenizador) en `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` y Orca Bot `SOUL.md`/`MEMORY.md`, además de revisar frontmatter `>1 KB` y copias divergentes de `SKILL.md`;
  - **Detección de ejecuciones en vacío de Orca** (solo app principal y CLI `cleannest ade`, excluido de MCP): tras verificar firma y borrar `prompt` en memoria, muestra automatizaciones frecuentes sin `--precheck` y **ofrece plantillas copiables de scripts de comprobación previa** (sin modificar automáticamente las automatizaciones);
  - **Escaneo local de desperdicio en CI**: analiza sin conexión `.github/workflows/*.yml|yaml` solo en espacios de trabajo autorizados (omitiendo valores de `env:` y marcando sintaxis ambigua como `uncertain`) para revisar filtros de ruta, cancelación concurrente y coste de runners macOS.
- **Clasificación térmica de artefactos de proyecto y reverificación previa**: usa `/usr/bin/git` en modo solo lectura para separar `.hot` (aviso de protección de 7 días), `.dormant` (caché fría) y `.unknown`. Las cachés inactivas quedan desmarcadas por defecto (`isRecommended == false`), se envían a la Papelera solo tras confirmación manual con restauración en `CleanupExecutionLedger` y verifican de nuevo la actividad Git y archivos abiertos justo antes de ejecutar (`.hot` y `.unknown` nunca son seleccionables).
- **CLI de 9 comandos, MCP de 17 herramientas y carril rápido de CI para documentación**: amplía la CLI de solo lectura `cleannest` a **9 comandos** (añade `cleannest ade [--json]`) y `CleanNestMCP` stdio de solo lectura a **17 herramientas** (añade `cleannest.ade_context_tax` y `cleannest.ci_workflow_audit`), e introduce el carril rápido Fail-Closed en Ubuntu para cambios solo de documentación en `.github/workflows/ci.yml`.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.15.1-76.pkg`** (o el archivo alternativo `CleanNest-0.15.1-76.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (4,606 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 698 pruebas unitarias locales, `CleanNestSelfTest`, las sondas Core/Store y las capturas de demostración no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14 ([verificación 0.15.1](docs/VERIFICATION-0.15.1.md)). Código disponible bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)).
