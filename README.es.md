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
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[Sitio oficial cleannest.si](https://cleannest.si/) · [Última versión](https://github.com/n9896027/CleanNest/releases/latest) · [Verificación 0.14.2](docs/VERIFICATION-0.14.2.md) · [Seguridad](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 en modo claro Titanium Optical">
      <p align="center"><sub><strong>Titanium Optical · Electric Cobalt (Claro predeterminado)</strong> · Calibre APFS de 44 marcas y telemetría de hardware</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 en modo oscuro Space Black Obsidian">
      <p align="center"><sub><strong>Space Black Obsidian · Glacial Cyan (Oscuro)</strong> · Liquid Glass nativo y jerarquía tabular de alto contraste</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Datos sintéticos de demostración (<code>CLEANNEST_DEMO=1</code>) · Interfaz nativa real en macOS · Sin archivos ni procesos privados</sub></p>

## Novedades de 0.14.2 (Build 65)

**La versión 0.14.2 (Build 65)** incorpora un **motor de segundo plano sin subprocesos** (`< 1 ms` mediante Darwin `proc_pidinfo`), una **barra de menús óptica unificada libre del notch con insignia `GUARD`**, **conciliación APFS en 6 pilas de contenedores (Docker Desktop / OrbStack / Podman Machine / Colima / Lima / Apple Container) y limpieza de Homebrew**, además del **asistente integrado de MCP de solo lectura para 7 clientes** (Claude Desktop, Cursor, Claude Code, Codex, Windsurf, Gemini CLI y Zed) y el **Homebrew Tap oficial** (`brew install --cask n9896027/tap/cleannest`). Supera **512 pruebas automatizadas**, la auditoría trilingüe estricta de **3,786 claves** y `CleanNestSelfTest` ([verificación 0.14.2](docs/VERIFICATION-0.14.2.md)):

- **Motor ultrabajo consumo y barra de menús `GUARD`**: elimina `lsof`/`ps` en reposo y muestra alertas instantáneas ante procesos MCP huérfanos o puertos `0.0.0.0` expuestos en LAN.
- **6 pilas de contenedores, Homebrew, CLI de 7 comandos y MCP 3.0 de 14 herramientas**: bloquea volúmenes en modo 100% solo lectura, previsualiza `brew cleanup --dry-run -s` e integra copia de seguridad `0600` antes de registrar MCP.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) o [cleannest.si](https://cleannest.si/) y descarga **`CleanNest-0.14.2-65.pkg`** (o el archivo alternativo `CleanNest-0.14.2-65.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente; este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español ni sustituir pruebas físicas en Mac Intel o instalaciones limpias en macOS 14. Código disponible bajo [licencia MIT](LICENSE).
