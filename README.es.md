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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.20.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.20.0) · [Cambios](CHANGELOG.md) · [Verificación 0.20.0](docs/VERIFICATION-0.20.0.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.20.0-86.pkg` (Universal 2) desde [GitHub Releases (`v0.20.0`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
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

## Novedades de v0.20.0 (Build 86)

**La versión v0.20.0 (Build 86)** introduce el sistema visual de vidrio óptico multicapa **Obsidian Night Aurora y Warm Porcelain**, el núcleo aurora nativo **Metal `MTKView` Compute** controlado por **`LiveSurfaceGate`** (`0.00 FPS` en segundo plano tras 2 s de gracia), 5 tipos unificados de controles ópticos, navegación flotante elástica, `ActivityIsland`, `HoldToConfirmButton`, `ToastStack`, escenario Pro con lente radial APFS y HUDs residentes sin desbordamiento de marco con cápsula de ancho adaptativo arrastrable, conservando con `0 diff` todas las salvaguardas del instalador y actualizador de `v0.19.1`. Supera localmente **1,139 pruebas XCTest** (`0` fallos, `2` omitidas por condición, `0` dominios `defaults` nuevos), `CleanNestSelfTest`, la auditoría trilingüe estricta de **7,005 claves** (`0` faltantes / `0` por revisar / `0` fugas CJK en inglés), auditoría estática de accesibilidad (`0` hallazgos) y `Tools/check-ui.py --strict` (`216` renderizados / `3,246` fotogramas clave / contraste mínimo `16.21` / `0` errores) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.20.0](docs/VERIFICATION-0.20.0.md)):

- **Vidrio óptico multicapa y controles unificados**: tokens `L0`/`L1`/`L2`, 5 tipos de controles ópticos (`CNOpticalControls`), `FloatingPillNav`, `ActivityIsland`, `HoldToConfirmButton` y `ToastStack`.
- **Núcleo Metal Compute y `LiveSurfaceGate`**: `CNShaders.metallib` precompilado para macOS 14.0+ (`PlatformMajor: 14`) y sellado bajo firma Universal 2 (~20 FPS activo, congelación a `0.00 FPS` conservando el último fotograma no vacío tras 2 s en segundo plano).
- **Mediciones independientes de 60 s en 6 modos (Universal 2 Build 86)**: `--menubar-only` **0.1336% CPU y 20.13 MiB** (pico 21.63 MiB), tres tarjetas visibles (`3` paneles verificados) **0.058% CPU y 27.45 MiB** (pico 46.74 MiB), cápsula visible (`1` panel verificado) **0.067% CPU y 19.03 MiB** (oculta **0.071% / 19.28 MiB / 0.00 FPS**), `MTKView` activo **2.274% CPU / 20.68 FPS / 227.16 MiB**, congelado **0.074% CPU / 0.00 FPS / 64.42 MiB**.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.20.0-86.pkg`** (o el archivo alternativo `CleanNest-0.20.0-86.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (7,005 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 1,139 pruebas unitarias locales (`0` fallos, `2` omitidas, `0` dominios `defaults` añadidos), `CleanNestSelfTest`, la matriz UI estricta (`216` renderizados / `3,246` fotogramas clave) y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, las escrituras SMC en hardware físico, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14. Las mediciones aisladas de 60 s en 6 modos registraron 20.13 MiB (pico 21.63 MiB, `0.1336%` CPU) en `--menubar-only`, 27.45 MiB (pico 46.74 MiB, `0.058%` CPU, `3` paneles verificados) en tres tarjetas visibles, 19.03 MiB (`0.067%` CPU, `1` panel verificado) en cápsula visible (`19.28 MiB` / `0.071%` / `0.00 FPS` oculta), `2.274%` CPU / `20.68 FPS` / `227.16 MiB` en `MTKView` activo y `0.074%` CPU / `0.00 FPS` / `64.42 MiB` congelado tras 2 s de gracia ([verificación 0.20.0](docs/VERIFICATION-0.20.0.md)). Modelo de licencia dual: código fuente bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)) y licencia comercial sin conexión opcional `CN1` (verificación local Ed25519, sin red).
