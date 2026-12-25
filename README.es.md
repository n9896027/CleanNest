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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.21.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.21.0) · [Cambios](CHANGELOG.md) · [Verificación 0.21.0](docs/VERIFICATION-0.21.0.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.21.0-87.pkg` (Universal 2) desde [GitHub Releases (`v0.21.0`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
- **`CleanNestMCP` integrado de solo lectura (17 herramientas)**: incluye la CLI de solo lectura `cleannest` (9 comandos) y un servidor MCP stdio de 17 herramientas para que tus agentes de código auditen disco, procesos MCP huérfanos, puertos por Git Worktree, margen de memoria unificada y eficiencia ADE/CI local sin permisos destructivos.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="Vista general clara Warm Porcelain de CleanNest v0.21.0 con indicador de candidatos recuperables, tarjetas de disco/memoria/energía térmica y escaneo de solo lectura">
      <p align="center"><sub><strong>Vista general Warm Porcelain y escaneo de solo lectura (Claro)</strong> · Indicador central de candidatos recuperables, tarjetas de telemetría en vivo y registro plegable bajo demanda</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="Vista general oscura Obsidian Night Aurora de CleanNest v0.21.0 con núcleo aurora Metal nativo, telemetría en vivo y barra flotante">
      <p align="center"><sub><strong>Vista general Obsidian Night Aurora y telemetría en vivo (Oscuro)</strong> · Núcleo aurora Metal nativo con métricas de disco, memoria y energía térmica sobre la barra de navegación flotante</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Datos sintéticos de demostración (<code>CLEANNEST_DEMO=1</code>) · Interfaz nativa real en macOS · Sin archivos ni procesos privados</sub></p>

## Novedades de v0.21.0 (Build 87)

**La versión v0.21.0 (Build 87)** introduce la **arquitectura de doble piel en un solo esqueleto**: piel predeterminada gratuita **`Classic` sin Metal** de alto contraste junto con la piel **`Aurora` de vidrio óptico** desbloqueable permanentemente con la licencia comercial sin conexión `CN1`, sincronizada en vivo en los cinco hosts (ventana principal, dos popovers de barra de menús, tres tarjetas de escritorio y cápsula flotante adaptable) en modos Sistema, Claro y Oscuro. Todas las funciones gratuitas permanecen 100% abiertas en `Classic`, con prueba en vivo en memoria de `Aurora` y `0 diff` en todas las salvaguardas del instalador y actualizador de `v0.19.1`. Supera localmente **1,148 pruebas XCTest** (`0` fallos, `2` omitidas por condición, `0` dominios `defaults` nuevos), `CleanNestSelfTest`, la auditoría trilingüe estricta de **7,028 claves** (`0` faltantes / `0` por revisar / `0` fugas CJK en inglés), auditoría estática de accesibilidad (`0` hallazgos) y `Tools/check-ui.py --strict` (`216` renderizados / `1,854` fotogramas clave / contraste mínimo `15.99` / `0` errores) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.21.0](docs/VERIFICATION-0.21.0.md)):

- **Puerta estricta sin Metal en `Classic` y prueba en vivo de `Aurora`**: `CNMetalShaderCatalog` pasa a inicialización estrictamente diferida (`0.00 FPS` e indicador 2D estático en `Classic`); al salir de la prueba en memoria de `Aurora`, `MTKView` se desmonta de inmediato y vuelve a `0.00 FPS`.
- **Pulido visual y cero escritura en preferencias del host**: corregida la fuga CJK en inglés, ajustados los márgenes del subtítulo circular, eliminada la truncación CJK en `FloatingPillNav`, ampliado el popover de monitorización a `736pt` para las 6 métricas predeterminadas y añadido `EphemeralSnapshotDefaults` en memoria (`0` bytes escritos en `com.zone.cleannest`).
- **Mediciones independientes de 60 s en 7 modos (Build 87)**: `Classic` sin Metal y `0.00 FPS` en sus 4 modos (`--menubar-only` **0.000% CPU / 20.00 MiB**, tres tarjetas **0.036% / 22.50 MiB**, cápsula **0.072% / 18.83 MiB**, vista general inactiva **0.062% / 36.97 MiB**); `Aurora` activo **2.116% CPU / 20.68 FPS / 226.28 MiB**, congelado **0.075% CPU / 0.00 FPS / 65.94 MiB** y salida de prueba a `Classic` **0.061% CPU / 0.00 FPS / 44.52 MiB**.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.21.0-87.pkg`** (o el archivo alternativo `CleanNest-0.21.0-87.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (7,028 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 1,148 pruebas unitarias locales (`0` fallos, `2` omitidas, `0` dominios `defaults` añadidos), `CleanNestSelfTest`, la matriz UI estricta (`216` renderizados / `1,854` fotogramas clave) y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, las escrituras SMC en hardware físico, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14. Las mediciones aisladas de 60 s en 7 modos registraron `0.00 FPS` sin Metal en todos los modos `Classic` (`20.00 MiB` / `0.000%` CPU en `--menubar-only`, `22.50 MiB` / `0.036%` en tres tarjetas, `18.83 MiB` / `0.072%` en cápsula, `36.97 MiB` / `0.062%` en vista general inactiva), `2.116%` CPU / `20.68 FPS` / `226.28 MiB` en `Aurora` activo, `0.075%` CPU / `0.00 FPS` / `65.94 MiB` congelado tras 2 s de gracia y `0.061%` CPU / `0.00 FPS` / `44.52 MiB` al salir de la prueba hacia `Classic` ([verificación 0.21.0](docs/VERIFICATION-0.21.0.md)). Modelo de licencia dual: código fuente bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)) y licencia comercial sin conexión opcional `CN1` (verificación local Ed25519, sin red).
