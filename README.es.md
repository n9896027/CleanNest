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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.19.2)](https://github.com/n9896027/CleanNest/releases/tag/v0.19.2) · [Cambios](CHANGELOG.md) · [Verificación 0.19.2](docs/VERIFICATION-0.19.2.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.19.2-85.pkg` (Universal 2) desde [GitHub Releases (`v0.19.2`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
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

## Novedades de v0.19.2 (Build 85)

**La versión v0.19.2 (Build 85)** restaura el sistema visual plano y ligero en porcelana (`#F8F6F1`) y obsidiana (`#08090D`) de `v0.18.1`, eliminando las etapas pseudo-3D y los bucles de redibujado CoreGraphics de `v0.19.0`, a la vez que conserva todas las mejoras no visuales de `v0.19.0` y las correcciones de instalador/actualizador de `v0.19.1`. Supera localmente **1,120 pruebas XCTest** (`0` fallos, `2` omitidas por condición, `0` dominios `defaults` nuevos), `CleanNestSelfTest`, la auditoría trilingüe estricta de **6,955 claves** (`0` faltantes / `0` por revisar / `0` fugas CJK en inglés), auditoría estática de accesibilidad (`0` hallazgos) y `Tools/check-ui.py --strict` (`216` renderizados / `2,346` fotogramas clave / contraste mínimo `16.09` / `0` errores) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.19.2](docs/VERIFICATION-0.19.2.md)):

- **Restauración visual plana y contraste en modo oscuro**: reemplaza las etapas pseudo-3D y bucles CG por `ProgressView` lineal nativo y tarjetas planas, corrige el contraste de botones con borde en modo oscuro (`.cnGlassButton()` en macOS 26+) y elimina degradados azul-violeta residuales.
- **Capacidades no visuales de `v0.19.0` conservadas**: adelgazamiento inteligente de modelos locales y worktrees Git, endurecimiento de transacciones MCP/paquetes de reglas, serialización del libro de limpieza fuera del hilo principal y puertas de muestreo por visibilidad (`WindowVisibilityProbe` / `MotionEnvironment.allowsSampling`).
- **Correcciones de actualización y aislamiento de `v0.19.1` conservadas**: ciclo de cierre y relanzamiento `.pkg` endurecido, protección `0600` `active-write-lock.json`, comprobación automática de actualizaciones cada 24 h con ventana independiente y `InMemoryTestDefaults`.
- **Huella física aislada de 60 s (Universal 2 Build 85)**: `--menubar-only` `0.2034%` CPU y **30.75 MiB** final (pico máximo **33.86 MiB**); escritorio tres tarjetas `0.2287%` CPU y **30.95 MiB** (pico **33.39 MiB**); cápsula flotante `0.1661%` CPU y **30.72 MiB** (pico **32.72 MiB**), todo estrictamente `< 0.5%` CPU y `< 50 MiB`.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.19.2-85.pkg`** (o el archivo alternativo `CleanNest-0.19.2-85.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (6,955 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 1,120 pruebas unitarias locales (`0` fallos, `2` omitidas, `0` dominios `defaults` añadidos), `CleanNestSelfTest`, la matriz UI estricta (`216` renderizados / `2,346` fotogramas clave) y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, las escrituras SMC en hardware físico, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14. La huella física aislada de 60 s terminó en 30.75 MiB (`31,489 KB`, pico máximo 33.86 MiB) en `--menubar-only`, 30.95 MiB (pico 33.39 MiB) en escritorio de tres tarjetas y 30.72 MiB (pico 32.72 MiB) en cápsula flotante, todo por debajo de 50 MiB y 0.5% CPU ([verificación 0.19.2](docs/VERIFICATION-0.19.2.md)). Modelo de licencia dual: código fuente bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)) y licencia comercial sin conexión opcional `CN1` (verificación local Ed25519, sin red).
