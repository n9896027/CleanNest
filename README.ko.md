<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**AI 개발 워크플로를 위한 온디바이스 macOS 런타임 제어 평면 및 안전한 스토리지 거버넌스.**

고아 MCP 프로세스 트리, 리스닝 포트 및 Git Worktree, Apple Silicon 통합 메모리 예산과 로컬 LLM, 하드웨어 수명 진단, 휴지통 우선 복구형 정리를 하나의 검증 가능한 로컬 근거 체인으로 통합합니다. 먼저 확인하고 검증한 뒤 직접 결정하세요 — AI와 CLI는 절대 삭제를 승인하거나 실행할 수 없습니다.

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · **한국어**

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![MIT License](https://img.shields.io/badge/License-MIT-38BDF8.svg)](LICENSE)

[공식 웹사이트 cleannest.si](https://cleannest.si/) · [최신 릴리스](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.2 검증 기록](docs/VERIFICATION-0.14.2.md) · [보안](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.13.2 조종석 (티타늄 옵티컬 라이트 모드)">
      <p align="center"><sub><strong>티타늄 옵티컬 · 일렉트릭 코발트 (기본 라이트)</strong> · 44눈금 APFS 버니어 게이지 및 하드웨어 텔레메트리</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.13.2 조종석 (스페이스 블랙 옵시디언 다크 모드)">
      <p align="center"><sub><strong>스페이스 블랙 옵시디언 · 글레이셜 시안 (다크)</strong> · 네이티브 Liquid Glass 및 고정밀 데이터 계층</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>합성 데모 데이터(<code>CLEANNEST_DEMO=1</code>) · 실제 로컬 macOS UI · 개인 파일 및 비공개 프로세스 정보 없음</sub></p>

## 0.14.2(Build 65) 주요 업데이트

**0.14.2(Build 65)**는 **제로 서브프로세스 백그라운드 초저전력 엔진**, **노치 안전 통합 옵티컬 메뉴바 및 `GUARD` 배지**, **6종 컨테이너 가상 디스크(Docker Desktop / OrbStack / Podman Machine / Colima / Lima / Apple Container) 및 Homebrew 캐시 거버넌스**, 그리고 **7개 클라이언트 지원 읽기 전용 MCP 제어 등록 도우미**와 **공식 Homebrew Tap**(`brew install --cask n9896027/tap/cleannest`)을 제공합니다. **512개 자동화 테스트**, 3개 언어(3,786개 키) 엄격 소스 감사 및 자체 검사를 모두 통과했습니다([0.14.2 검증 기록](docs/VERIFICATION-0.14.2.md)).

- **제로 서브프로세스 대기 게이트 & `GUARD` 메뉴바**: `< 1 ms` Darwin `proc_pidinfo` 사전 게이트로 유휴 시 `lsof`/`ps` 실행을 제거하고, 폭을 약 38% 줄인 통합 메뉴바와 고아 MCP·`0.0.0.0` LAN 노출 경고 배지를 제공합니다.
- **6종 컨테이너·시뮬레이터·Homebrew 거버넌스 & 7클라이언트 MCP**: 볼륨 100% 읽기 전용 잠금, `brew cleanup --dry-run -s` 사전 검증, Claude Desktop / Cursor / Claude Code / Codex / Windsurf / Gemini CLI / Zed(`context_servers`) `0600` 백업 등록을 지원합니다.

## 6대 핵심 기능

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="제로 서브프로세스 포트 및 Git Worktree 레이더">
      <br><strong>1. 제로 서브프로세스 포트 & Git Worktree 레이더</strong><br>
      <sub><code>proc_pidinfo</code>로 커널 소켓을 직접 읽어 리스닝 포트를 프로세스, 작업 디렉터리, Git Worktree 브랜치로 역매핑하고 <code>0.0.0.0</code> LAN 노출을 경고합니다.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="5분할 통합 메모리 샌드박스 및 로컬 모델 센터">
      <br><strong>2. 5분할 통합 메모리 샌드박스 & 로컬 모델 센터</strong><br>
      <sub>Wired / Active / Compressed / 모델 상주 / 여유 메모리를 분리해 <code>3B–120B</code> 모델 여유를 계산하고, oMLX·Ollama·LM Studio 데몬 토폴로지와 공유 모델 가중치를 중복 제거합니다.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/agent-workspace.png" alt="Agent 작업 공간 및 데스크톱 클라이언트 점검">
      <br><strong>3. Agent 작업 공간 & 고아 MCP 정리</strong><br>
      <sub>Claude, Codex, Cursor 등 23개 로컬 AI 앱을 서명 기반으로 분류하고, 호스트 종료 후 남은 유휴 고아 MCP 트리를 <code>(PID, 시작 시각)</code> 재검증 후 안전하게 종료합니다.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/system-alerts.png" alt="개발 환경 진단: IOKit 배터리 및 NVMe 수명">
      <br><strong>4. 개발 닥터 · 실시간 텔레메트리 · 블랙박스</strong><br>
      <sub>Rosetta 2 전용 앱, 깨진 <code>LaunchAgents</code>, <code>PATH</code> 충돌을 점검하고 <code>IOKit</code> 배터리/NVMe S.M.A.R.T. 수명을 읽으며 급격한 이상 시 <code>&lt; 8 KB</code> 스냅샷을 남깁니다.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cleanup-review.png" alt="근거 중심의 안전한 정리">
      <br><strong>5. 근거 중심 공간 정리 및 휴지통 복구 원장</strong><br>
      <sub>독립 서명 XPC 스캐너 격리, 활성 파일 사전 재검증, 전체 SHA-256 중복 확인을 수행하며 모든 정리는 macOS 휴지통과 항목별 복구 원장을 거칩니다.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="컨테이너 가상 디스크 및 Xcode 시뮬레이터 거버넌스">
      <br><strong>6. 컨테이너 & 시뮬레이터 · 7명령 CLI · 14도구 MCP 3.0</strong><br>
      <sub>Docker / OrbStack 가상 디스크 APFS 블록 대조 및 휴지통 우선 시뮬레이터 정리. 7명령 읽기 전용 <code>cleannest</code> CLI와 14개 도구 <code>CleanNestMCP</code>를 제공합니다.</sub>
    </td>
  </tr>
</table>

## 다운로드 및 설치

```bash
brew install --cask n9896027/tap/cleannest
```

1. 또는 [최신 공식 Release](https://github.com/n9896027/CleanNest/releases/latest) 및 [cleannest.si](https://cleannest.si/)에서 **`CleanNest-0.14.2-65.pkg`**(또는 `CleanNest-0.14.2-65.zip`)를 다운로드합니다.
2. `SHA256SUMS`로 해시를 대조한 뒤 macOS 설치 프로그램에서 `/Applications/CleanNest.app` 설치를 확인합니다.
3. 일반 사용 및 업데이트 검증은 macOS 기본 `pkgutil` / `spctl`만 사용하며 **Xcode, Command Line Tools, Homebrew가 필요하지 않습니다**(macOS 14 Sonoma 이상, Universal 2 지원).

## 보안 및 검증 경계

클라우드 텔레메트리나 계정 가입이 없으며 `/System`, `/Library`, 홈 루트, `/Volumes`, 심볼릭 링크는 정리 대상에서 제외되고 `rm -rf`를 사용하지 않습니다. 선택형 로컬 AI는 `http://127.0.0.1:<port>/v1`만 허용하며 삭제나 프로세스 종료 권한이 없습니다([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

앱 내부 UI는 English, 중국어 간체, 중국어 번체 3개 언어 String Catalog를 제공합니다. 이 한국어 README는 프로젝트 범위를 정확히 안내하기 위한 문서이며 한국어 UI 번역 완료나 물리적 Intel 실기·클린 macOS 14 설치 검증 대체를 의미하지 않습니다. 코드는 [MIT License](LICENSE)를 따릅니다.
