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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.0) · [Cambios](CHANGELOG.md) · [Verificación 0.14.9](docs/VERIFICATION-0.14.9.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.15.0-75.pkg` (Universal 2) desde [GitHub Releases (`v0.15.0`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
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

## Novedades de 0.15.0 (Build 75)

**La versión 0.15.0 (Build 75)** es una entrega de **«Convergencia y Confianza»** sobre `0.14.6–0.14.9` (diseño Obsidian Halo × Dehua Nacre Porcelain, `-88.9%` de memoria en segundo plano, `WidgetKit` firmado, memoria unificada sin doble conteo, espejo `dl.cleannest.si`, CLI de 8 comandos y MCP de 15 herramientas). No añade nuevas acciones de alto riesgo, refuerza el aislamiento por origen/`ETag` en descargas `206`, la guarda generacional de salida XPC y el aviso honesto de diagnósticos `.uncertain`, y supera localmente **598 pruebas XCTest** (`0` fallos, `2` omitidas por condición), la auditoría trilingüe estricta de **4,441 claves** (`0` faltantes / `0` por revisar) y `CleanNestSelfTest` ([CHANGELOG.md](CHANGELOG.md) / último registro notarizado [verificación 0.14.9](docs/VERIFICATION-0.14.9.md)):

- **Bloqueo de concurrencia, HTTP `206` Fail-Closed, sincronización `WidgetKit` y límites `launchd`**: evita que el muestreo silencioso de 60 s sobrescriba limpiezas o mantenimiento activos; exige coincidencia estricta de `Content-Range` (longitud total y desplazamiento) en descargas `206` borrando `.part` ante cualquier desacuerdo; mantiene la sincronización `WidgetKit` cada 5 minutos aunque el HUD de escritorio esté desactivado; limita el respaldo `launchd` a archivos `.plist` regulares del usuario bajo `~/Library/LaunchAgents` (verificación `lstat` sin enlaces simbólicos) y usa `proc_pidpath` para rutas con espacios como LM Studio.
- **Cierre completo de Mantenimiento (4 acciones existentes + `ControlCenter`) y mejoras de flujo**: muestreo sin subprocesos con Darwin `proc_pid_rusage`, relanzamiento seguro sin `killall` (`open -a Finder` / `launchctl kickstart`), inclusión y verificación por objetivo de `ControlCenter` en macOS 11+ con libro de 40 registros PID e IDs estables en inglés; asciende el Asesor de Espacio a subpestaña principal, añade limpieza a la Papelera con registro de restauración para enlaces simbólicos rotos (`~/.local/bin` y `/opt/homebrew/bin` escribible, Fail-Closed con `lstat`) y permite filtrar puertos directamente al hacer clic desde la barra de menú.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.15.0-75.pkg`** (o el archivo alternativo `CleanNest-0.15.0-75.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (4,441 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas y las 598 pruebas unitarias locales no sustituyen la verificación real notarizada (recarga en vivo de `ControlCenter`, actualización en segundo plano de `WidgetKit` firmado y prueba continua de 48 h), ni las pruebas físicas en Mac Intel o instalaciones limpias en macOS 14. Código disponible bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)).
