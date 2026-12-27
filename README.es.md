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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.22.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.22.0) · [Cambios](CHANGELOG.md) · [Verificación 0.22.0](docs/VERIFICATION-0.22.0.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Ni la IA ni la CLI tienen permisos para borrar archivos.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.22.0-88.pkg` (Universal 2) desde [GitHub Releases (`v0.22.0`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
- **`CleanNestMCP` integrado de solo lectura (17 herramientas)**: incluye la CLI de solo lectura `cleannest` (9 comandos) y un servidor MCP stdio de 17 herramientas para que tus agentes de código auditen disco, procesos MCP huérfanos, puertos por Git Worktree, margen de memoria unificada y eficiencia ADE/CI local sin permisos destructivos.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="Vista general Cosmic Sovereign de CleanNest v0.22.0 con placa cinematográfica 1600p 10-bit HEVC y consola de vidrio obsidiana cálida">
      <p align="center"><sub><strong>Cosmic Sovereign (Pro insignia)</strong> · Placa cinematográfica <code>2560×1600 30fps 10-bit HEVC</code> sin copia (<code>33.6 MB</code> integrada) con consola obsidiana cálida</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="Ajustes de CleanNest v0.22.0 con tres pieles (Aurora y Classic gratuitas + Pro Cosmic Sovereign) y estado de placa de 33.6 MB">
      <p align="center"><sub><strong>Tres niveles de piel y estado de placa sin conexión</strong> · <code>Aurora</code> predeterminada gratuita + <code>Classic</code> sin Metal + Pro <code>Cosmic Sovereign</code> (ranura 4K reservada)</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="Popovers duales de barra de menús en CleanNest v0.22.0">
      <p align="center"><sub><strong>Popovers duales de barra de menús</strong> · Centro de modelos locales y monitor en tiempo real de 6 métricas</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="Cápsula flotante de telemetría y tres tarjetas de escritorio en CleanNest v0.22.0">
      <p align="center"><sub><strong>Cápsula flotante y tres tarjetas de escritorio</strong> · Alto contraste oscuro bloqueado (<code>16.22:1–18.71:1</code>) incluso en modo Claro</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Datos sintéticos de demostración (<code>CLEANNEST_DEMO=1</code>) · Interfaz nativa real en macOS · Sin archivos ni procesos privados</sub></p>

## Novedades de v0.22.0 (Build 88)

**La versión v0.22.0 (Build 88)** evoluciona a una **arquitectura de tres pieles**: **`Aurora`** (vidrio óptico obsidiana `#06070B` / porcelana cálida `#F8F6F1`, antes Pro en `0.21.0`) pasa a ser la **piel predeterminada gratuita** junto con **`Classic`** (plana de alto contraste sin Metal y `0.00 FPS`), manteniendo el 100% de las funciones gratuitas abiertas. La licencia comercial sin conexión Ed25519 `CN1` (`$19` Founding Pro / `$79` Team Pack, pago único sin cuenta en la nube) desbloquea la nueva tercera piel insignia **`Cosmic Sovereign`** además del control térmico/curvas de ventilador, con prueba gratuita en memoria (cero escritura en `UserDefaults`) y `0 diff` en las salvaguardas del instalador `.pkg`. Supera localmente **1,178 pruebas XCTest** (`0` fallos, `2` omitidas, `0` dominios `defaults` nuevos, incluidas `CosmicAerialPlateTests` `24/24` y `HoverParallaxRemovalTests` `4/4`), `CleanNestSelfTest`, auditoría trilingüe estricta de **7,137 claves** (`0` faltantes / `0` por revisar / `0` fugas CJK en inglés), auditoría estática de accesibilidad (`0` hallazgos) y `Tools/check-ui.py --strict` (`216` renderizados / `1,854` fotogramas clave / contraste mínimo `16.21` / `0` errores) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.22.0](docs/VERIFICATION-0.22.0.md)):

- **Motor cinematográfico `Cosmic Sovereign` 1600p 10-bit HEVC sin copia**: decodifica por hardware (`AVAssetReader + VTDecompressionSession + CVMetalTextureCache`) la placa integrada de **`33.6 MB`** (`32.05 MiB` / `33,610,957 bytes`) `2560×1600 30fps` sin B-frames; congela al instante a `0.00 FPS` liberando el decodificador en segundo plano mediante `LiveSurfaceGate`; la ranura 4K sin conexión queda marcada como `Reserved` (sin red).
- **Hover firme sin balanceo y máscara de horizonte de sucesos**: elimina el paralaje del fondo por cursor, el desplazamiento magnético del dock y el barrido neón en tarjetas, y aplica `umbraMask` a `interactionStardust`.
- **Mediciones independientes de 60 s en 4 modos (Build 88 + placa `33.6 MB`)**: `Classic` inactiva **0.041% CPU / 36.00 MiB / `0.00 FPS` / sin Metal**; `Cosmic Sovereign` activa **3.209% CPU / 30.35 FPS / 226.81 MiB**; congelada tras 2 s **0.036% CPU / `0.00 FPS` / 64.33 MiB / `0` decodificadores**; salida de prueba a `Classic` **0.044% CPU / `0.00 FPS` / 38.89 MiB / `0` decodificadores**.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.22.0-88.pkg`** (o el archivo alternativo `CleanNest-0.22.0-88.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente (7,137 claves); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 1,178 pruebas unitarias locales (`0` fallos, `2` omitidas, `0` dominios `defaults` añadidos, incluidas `CosmicAerialPlateTests` `24/24` y `HoverParallaxRemovalTests` `4/4`), `CleanNestSelfTest`, la matriz UI estricta (`216` renderizados / `1,854` fotogramas clave) y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, las escrituras SMC en hardware físico, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14. Las mediciones aisladas de 60 s en 4 modos en Build 88 (placa de `33.6 MB`) registraron `0.041%` CPU / `36.00 MiB` / `0.00 FPS` sin Metal en `Classic` inactiva, `3.209%` CPU / `30.35 FPS` / `226.81 MiB` en `Cosmic Sovereign` activo, `0.036%` CPU / `0.00 FPS` / `64.33 MiB` / `0` decodificadores congelado tras 2 s y `0.044%` CPU / `0.00 FPS` / `38.89 MiB` al salir de la prueba hacia `Classic` ([verificación 0.22.0](docs/VERIFICATION-0.22.0.md)). Modelo de licencia dual: código fuente bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)) y licencia comercial sin conexión opcional `CN1` (`$19` Founding Pro / `$79` Team Pack, verificación local Ed25519, sin red).
