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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.2)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.2) · [Cambios](CHANGELOG.md) · [Verificación 0.15.2](docs/VERIFICATION-0.15.2.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.15.2-77.pkg` (Universal 2) desde [GitHub Releases (`v0.15.2`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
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

## Novedades de v0.15.2 (Build 77)

**La versión v0.15.2 (Build 77)** amplía `v0.15.1` (eficiencia ADE, base de privacidad codificada, auditoría profunda de LaunchAgent y clasificación térmica de artefactos) con **protección Fail-Fast en la entrada GUI/CLI y correlación de modelos locales activos**. Supera localmente **719 pruebas XCTest** (`0` fallos, `2` omitidas por condición), `CleanNestSelfTest` y la auditoría trilingüe estricta de **4,606 claves** (`0` faltantes / `0` por revisar) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.15.2](docs/VERIFICATION-0.15.2.md)):

- **Guardia Fail-Fast de argumentos CLI antes de AppKit (`GUILaunchArgumentGuard`)**: valida los argumentos de `CleanNest.app/Contents/MacOS/CleanNest` contra una lista blanca compartida con `CleanNestCLIParser.supportedVerbs` antes de iniciar AppKit/SwiftUI. Si recibe subcomandos CLI o `--help`/`-h`/`--version`/`-v`/`--json`, finaliza de inmediato con código `64` (`EX_USAGE`), imprime la guía hacia `/Applications/CleanNest.app/Contents/Helpers/cleannest` en `stderr` y deja `stdout` vacío, preservando `--menubar-only`, `-psn_*` y opciones válidas de AppKit; CLI y MCP mantienen aislamiento físico sin enlazar `CleanNestMutation`.
- **Exclusión de modelos locales activos frente a falsos avisos de inactividad (`ActiveLocalModelMatcher` y `LocalModelRuntimeDiscovery`)**: unifica la detección de motores locales en ejecución (MLX Serve, oMLX, MLX-LM, Ollama, LM Studio, llama.cpp y servidores compatibles con OpenAI) entre el asesor de espacio GUI, la CLI `cleannest advisor` y MCP (`cleannest.space_advisor_report` / `cleannest.local_models`), con resolución canónica de enlaces simbólicos, protección de directorios raíz/ancestros y aislamiento entre motores.
- **Compañero Doctor for Orca y sincronización documental**: incorpora la sección de [Doctor for Orca](https://github.com/n9896027/orca-doctor) en los README chino e inglés y alinea arquitectura, modelo de amenazas, MCP, `skills/cleannest/` y los 6 README (**719 pruebas** y **4,606 claves**).

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.15.2-77.pkg`** (o el archivo alternativo `CleanNest-0.15.2-77.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (4,606 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 719 pruebas unitarias locales, `CleanNestSelfTest` y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14 ([verificación 0.15.2](docs/VERIFICATION-0.15.2.md)). Código disponible bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)).
