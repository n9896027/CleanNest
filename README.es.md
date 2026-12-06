<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**Plano de control de ejecución de IA en macOS y gobernanza segura del almacenamiento local.**

CleanNest unifica árboles de procesos MCP huérfanos, puertos en escucha y ramas Git Worktree, presupuesto de memoria unificada en Apple Silicon, modelos locales, diagnóstico de vida útil de hardware y limpieza reversible en la Papelera dentro de una sola cadena de evidencia en el dispositivo. Primero ves, después verificas y al final decides: ni la IA ni la CLI pueden autorizar borrados.

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · **Español** · [한국어](README.ko.md)

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[Sitio oficial cleannest.si](https://cleannest.si/) · [Última versión](https://github.com/n9896027/CleanNest/releases/latest) · [Cambios 0.15.0](CHANGELOG.md) · [Verificación 0.14.9](docs/VERIFICATION-0.14.9.md) · [Seguridad](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest en modo claro Dehua Nacre Porcelain">
      <p align="center"><sub><strong>Dehua Nacre Porcelain (Claro predeterminado)</strong> · Porcelana blanca esmaltada, brillo nacarado Akoya y ranuras bisque</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest en modo oscuro Obsidian Halo">
      <p align="center"><sub><strong>Obsidian Halo (Oscuro)</strong> · Obsidiana mate, borde de interferencia óptica y barra espectral con perla 3D</sub></p>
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
