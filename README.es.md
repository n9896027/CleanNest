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

[Sitio oficial cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.23.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) · [Cambios](CHANGELOG.md) · [Verificación 0.23.0](docs/VERIFICATION-0.23.0.md) · [Seguridad](SECURITY.md)

</div>

Las sesiones largas de **Claude Code, Codex o Cursor** dejan procesos MCP huérfanos consumiendo RAM en segundo plano; los puertos locales se acumulan sin indicar a qué **Git Worktree** pertenecen; y en **Apple Silicon** resulta difícil calcular qué tamaño de modelo local aún cabe en la memoria unificada junto a tus herramientas activas. CleanNest reúne estas señales y el uso de disco en una sola cadena de evidencia local: **inspecciona primero la evidencia, decide tú y mueve cada limpieza a la Papelera de macOS por defecto para que siempre sea recuperable.** Las 17 herramientas MCP gratuitas de solo lectura y la CLI de 9 comandos carecen de permisos de escritura, mientras que las 5 herramientas Pro tokenizadas operan exclusivamente vía UDS autenticado por firma del kernel, tarjetas nativas de aprobación y reversión sin bloqueo de licencia.

### Instalación rápida

```bash
brew install --cask n9896027/tap/cleannest
```

- **Instalador notarizado por Apple**: descarga `CleanNest-0.23.0-89.pkg` (Universal 2) desde [GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) o [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`). No requiere Xcode ni Terminal.
- **`CleanNestMCP` integrado de 22 herramientas (17 solo lectura + 5 Pro tokenizadas)**: incluye la CLI de solo lectura `cleannest` (9 comandos) y un servidor MCP stdio de 22 herramientas (`CleanNestMCP` sin enlace a `CleanNestMutation`): 17 herramientas gratuitas de solo lectura más 5 herramientas Pro tokenizadas sobre UDS autenticado con `SecCodeCheckValidity`, cero parámetros de ruta/PID, tarjetas nativas de confirmación, Papelera primero con reversión permanente exenta de licencia y asistente guiado para 10 clientes y 4 directorios de skills.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="Vista general Cosmic Sovereign de CleanNest con placa cinematográfica 1600p 10-bit HEVC y consola de vidrio obsidiana cálida">
      <p align="center"><sub><strong>Cosmic Sovereign (Pro insignia)</strong> · Placa cinematográfica <code>2560×1600 30fps 10-bit HEVC</code> sin copia (<code>33.6 MB</code> integrada) con consola obsidiana cálida</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="Ajustes de CleanNest con tres pieles (Aurora y Classic gratuitas + Pro Cosmic Sovereign) y estado de placa de 33.6 MB">
      <p align="center"><sub><strong>Tres niveles de piel y estado de placa sin conexión</strong> · <code>Aurora</code> predeterminada gratuita + <code>Classic</code> sin Metal + Pro <code>Cosmic Sovereign</code> (ranura 4K reservada)</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="Popovers duales de barra de menús en CleanNest">
      <p align="center"><sub><strong>Popovers duales de barra de menús</strong> · Centro de modelos locales y monitor en tiempo real de 6 métricas</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="Cápsula flotante de telemetría y tres tarjetas de escritorio en CleanNest">
      <p align="center"><sub><strong>Cápsula flotante y tres tarjetas de escritorio</strong> · Alto contraste oscuro bloqueado (<code>16.22:1–18.71:1</code>) incluso en modo Claro</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>Datos sintéticos de demostración (<code>CLEANNEST_DEMO=1</code>) · Interfaz nativa real en macOS · Sin archivos ni procesos privados</sub></p>

## Novedades de v0.23.0 (Build 89)

**La versión v0.23.0 (Build 89)** introduce el **plano de control Agent-Native para colaboración con IA personal** junto con una **calibración del núcleo gratuito y del protocolo MCP**. `CleanNestMCP` amplía su catálogo a **22 herramientas** (conserva las 17 gratuitas de solo lectura y suma 5 herramientas Pro tokenizadas en dos fases), manteniendo `CleanNestMCP` y `CleanNestCLI` con cero enlace a `CleanNestMutation` y `0 diff` en las salvaguardas del instalador `.pkg`. Supera localmente **1,217 pruebas XCTest** (`0` fallos, `2` omitidas, `0` dominios `defaults` nuevos, incluidas `10/10` ejecuciones consecutivas de `AgentNativeProSecurityAndExecutionTests`), `CleanNestSelfTest`, `Tests/ReleaseFixtures/offline.py`, auditoría trilingüe estricta en doble ruta de **7,336 claves** (`0` faltantes / `0` por revisar / `0` fugas CJK en inglés), auditoría estática de accesibilidad (`0` hallazgos en `94` archivos) y `Tools/check-ui.py --strict` (`216` renderizados / `1,852` fotogramas clave / contraste mínimo `16.21` / `0` errores) ([CHANGELOG.md](CHANGELOG.md) / [verificación 0.23.0](docs/VERIFICATION-0.23.0.md)):

- **Plano de control Agent-Native tokenizado (22 herramientas)**: cero parámetros de ruta o PID, tokens HMAC efímeros validados por expresión regular, UDS local `0700`/`0600` autenticado con `LOCAL_PEERTOKEN` + `SecCodeCheckValidity` (`Identifier=com.zone.cleannest.mcp`), recibos APFS en 3 métricas, Papelera primero con **reversión transaccional permanentemente exenta de licencia**, cola diferida al salir, escudos monotónicos entre IAs, tarjetas nativas Tier 1 y configuración guiada para **10 clientes / 4 directorios de skills** (con `SKILL.md` integrado de `781` bytes).
- **Calibración del núcleo gratuito y MCP**: negociación multiversión (incluida `2024-11-05` con reserva por fecha), parámetro `fresh` con verificación `lstat`/TTL en instantáneas, separación vivo/inactivo en 7 directorios de desarrollo IA (sesiones Orca/Codex, MLX KV, `uv`, `pnpm`, Homebrew downloads y Hugging Face Hub blobs), división por bloqueo `lsof` en `code_sign_clone`, propagación descendente en árboles huérfanos y protección coherente de `toolchains`.
- **Verificación simétrica de firma**: `build.sh` y `scripts/verify-release-candidate.sh` validan de forma simétrica `Identifier=com.zone.cleannest.mcp` en `CleanNestMCP` y `CNShaders.metallib` (macOS 14.0+) tanto en `.app` como en la carga expandida de `.pkg`.

## Descargar e instalar

```bash
brew install --cask n9896027/tap/cleannest
```

1. O abre [cleannest.si](https://cleannest.si/) (espejo global `dl.cleannest.si`) o la [última versión oficial en GitHub](https://github.com/n9896027/CleanNest/releases/latest) y descarga **`CleanNest-0.23.0-89.pkg`** (o el archivo alternativo `CleanNest-0.23.0-89.zip`).
2. Comprueba el hash SHA-256 con `SHA256SUMS` y confirma la instalación en `/Applications/CleanNest.app`.
3. No requiere Xcode, Command Line Tools, Homebrew ni Terminal; las actualizaciones verifican firmas mediante `pkgutil` y `spctl` integrados en macOS (requiere macOS 14 Sonoma o posterior, Universal 2 `arm64 + x86_64`).

## Privacidad, seguridad y límites de verificación

Sin cuentas, anuncios ni telemetría en la nube. `/System`, `/Library`, la raíz del directorio personal, `/Volumes` y los enlaces simbólicos nunca pueden limpiarse, y jamás se usa `rm -rf`. La IA opcional solo acepta `http://127.0.0.1:<port>/v1` con metadatos acotados y carece de permisos de eliminación o control de procesos ([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

La interfaz de la app ofrece inglés, chino simplificado y chino tradicional auditados estrictamente en doble ruta (7,336 claves, 0 faltantes); este README en español describe el alcance del proyecto sin afirmar traducción completa de la interfaz al español. Asimismo, las comprobaciones estáticas, las 1,217 pruebas unitarias locales (`0` fallos, `2` omitidas, `0` dominios `defaults` añadidos, incluidas `10/10` ejecuciones de `AgentNativeProSecurityAndExecutionTests`), `CleanNestSelfTest`, `Tests/ReleaseFixtures/offline.py`, la matriz UI estricta (`216` renderizados / `1,852` fotogramas clave) y las compilaciones locales no sustituyen la matriz manual completa de botones GUI, el recorrido real con teclado/VoiceOver, la interoperabilidad UDS en paquetes notarizados con Developer ID, las escrituras SMC en hardware físico, la prueba continua de 48 h, los Mac Intel físicos, los Mac sin batería/sin ventilador ni una instalación limpia en macOS 14 ([verificación 0.23.0](docs/VERIFICATION-0.23.0.md)). Modelo de licencia dual: código fuente bajo [licencia GPL-3.0](LICENSE) (véase [CLA.md](CLA.md)) y licencia comercial sin conexión opcional `CN1` (`$19` Founding Pro / `$79` Team Pack, verificación local Ed25519, sin red; `pro_undo_transaction` permanece permanentemente exento de licencia).
