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

[Sitio oficial cleannest.si](https://cleannest.si/) · [Última versión](https://github.com/n9896027/CleanNest/releases/latest) · [Verificación 0.13.2](docs/VERIFICATION-0.13.2.md) · [Seguridad](SECURITY.md)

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

## Novedades de 0.13.2 (Build 62)

**La versión 0.13.2 (Build 62)** combina el **plano de control de ejecución de IA de 0.13.0** con un rediseño óptico dual y un HUD de escritorio de arrastre libre con ajuste magnético. Supera las **495 pruebas automatizadas**, la auditoría trilingüe estricta de 3,621 claves y `CleanNestSelfTest` ([verificación 0.13.2](docs/VERIFICATION-0.13.2.md) y [verificación 0.13.0](docs/VERIFICATION-0.13.0.md)):

- **Diseño dual Titanium Light y Obsidian Dark**: sustituye los antiguos acentos verdes por plata titanio y cobalto eléctrico en modo claro predeterminado (`#E5EBF3` / `#0F172A` / `#2563EB`) y negro obsidiana con cian glaciar en modo oscuro (`#090C13` / `#38BDF8`), junto con el nuevo icono de anillo óptico `AppIcon`.
- **Apple Liquid Glass nativo y escalas vernier**: adopta `.glassEffect` nativo en `macOS 26+` (con respaldo `0kzh/glisse` en `macOS 14–15`), un calibre vernier APFS de 44 divisiones en Cockpit y una escala vertical `3B–120B` de ajuste de modelos cuantizados.
- **HUD de escritorio con arrastre libre y ajuste magnético**: permite arrastrar tarjetas desbloqueadas al primer clic, con ajuste magnético de **7pt** entre bordes de widgets (mantén `⌥ Option` para omitirlo) y movimiento fluido entre varios monitores.
- **Plano de control 0.13.0 completo**: recolector seguro (`SIGTERM`) de árboles MCP huérfanos, radar de puertos Darwin y Git Worktree sin subprocesos, sandbox de memoria unificada de 5 segmentos, Dev Doctor con salud `IOKit` de batería y NVMe S.M.A.R.T., caja negra `< 8 KB`, CLI `cleannest` de solo lectura y **MCP 3.0 de solo lectura con 13 herramientas**.

## Descargar e instalar

1. Abre la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) o [cleannest.si](https://cleannest.si/) y descarga **`CleanNest-0.13.2-62.pkg`** (o el archivo alternativo `CleanNest-0.13.2-62.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente; este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español ni sustituir pruebas físicas en Mac Intel o instalaciones limpias en macOS 14. Código disponible bajo [licencia MIT](LICENSE).
