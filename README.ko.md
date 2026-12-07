<div align="center">

<img src="docs/images/readme/app-icon.png" width="88" height="88" alt="CleanNest Icon">

# CleanNest

**AI 개발 워크플로를 위한 macOS 런타임 진단 및 복구형 스토리지 관리 도구.**
<br><sub>ADE(Agentic Development Environment) 하단의 런타임 및 스토리지 위생 계층.</sub>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md) · [Español](README.es.md) · **한국어**

[![CI](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/ci.yml)
[![CodeQL](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/n9896027/CleanNest/actions/workflows/codeql.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0F172A?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-2563EB?logo=swift&logoColor=white)
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[공식 웹사이트 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.15.1)](https://github.com/n9896027/CleanNest/releases/tag/v0.15.1) · [변경 내역](CHANGELOG.md) · [0.15.1 검증 기록](docs/VERIFICATION-0.15.1.md) · [보안](SECURITY.md)

</div>

**Claude Code, Codex, Cursor**를 오래 실행한 뒤 창을 닫아도 고아 MCP 프로세스가 백그라운드에 남아 RAM을 계속 차지합니다. 리스닝 포트는 어떤 **Git Worktree**에 속하는지 파악하기 어렵고, **Apple Silicon** 통합 메모리에서 실행 중인 개발 도구와 함께 얼마나 큰 로컬 모델을 올릴 수 있는지도 바로 가늠하기 어렵습니다. CleanNest는 이러한 런타임 상태와 디스크 점유를 하나의 로컬 근거 체인으로 모읍니다. **근거를 먼저 확인하고 직접 결정하며, 모든 파일 정리는 기본값으로 macOS 휴지통으로 이동해 언제든 복구할 수 있습니다.** AI와 CLI에는 삭제 권한이 없습니다.

### 빠른 설치

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 공증 설치 프로그램**: [GitHub Releases (`v0.15.1`)](https://github.com/n9896027/CleanNest/releases) 또는 [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`)에서 Universal 2 공증 `CleanNest-0.15.1-76.pkg`를 바로 다운로드할 수 있습니다. Xcode나 터미널이 필요하지 않습니다.
- **17개 도구 읽기 전용 `CleanNestMCP` 내장**: 9개 명령 읽기 전용 `cleannest` CLI와 17개 도구 읽기 전용 stdio MCP 서버를 함께 제공해, AI 코딩 에이전트가 삭제나 프로세스 종료 권한 없이 디스크 사용량, 고아 MCP 프로세스, 포트-Git Worktree 매핑, 통합 메모리 여유, ADE 컨텍스트 세금 및 로컬 CI 낭비를 점검할 수 있습니다.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 라이트 화면: 항목별 정리 근거 체인과 휴지통 복구 기록">
      <p align="center"><sub><strong>항목별 근거 확인 및 복구형 정리 (라이트)</strong> · 실행 전 디스크 정리 후보와 근거를 검토하고, 모든 항목을 macOS 휴지통과 복구 원장으로 이동</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 다크 화면: 고아 MCP 프로세스, 리스닝 포트, Apple Silicon 통합 메모리 여유">
      <p align="center"><sub><strong>고아 MCP · 포트 · 통합 메모리 진단 (다크)</strong> · 미종료 MCP 프로세스, LAN 노출 포트, <code>3B–120B</code> Apple Silicon 로컬 모델 메모리 여유를 한 화면에서 확인</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>합성 데모 데이터(<code>CLEANNEST_DEMO=1</code>) · 실제 로컬 macOS UI · 개인 파일 및 비공개 프로세스 정보 없음</sub></p>

## v0.15.1(Build 76) 주요 업데이트

**v0.15.1(Build 76)**은 **ADE 효율 및 컨텍스트 거버넌스** 릴리스입니다. 기존 5대 워크스페이스 구조를 유지하며 새 사이드바 항목을 추가하지 않고 하드코딩 프라이버시 기반, LaunchAgent 4종 읽기 전용 심층 점검, ADE 효율·컨텍스트 읽기 전용 점검, 프로젝트 빌드 산출물 핫/콜드 계층화를 도입했습니다. 로컬에서 **698개 자동화 테스트**(실패 0, 조건부 건너뜀 2), `CleanNestSelfTest`, 3개 언어 **4,606개 키** 엄격 소스 감사(누락 0, 검토 필요 0)를 통과했습니다([CHANGELOG.md](CHANGELOG.md) / [0.15.1 검증 기록](docs/VERIFICATION-0.15.1.md)):

- **프라이버시 기반 및 바이트급 plist 허용 목록 파서**: 최대 32홉 심볼릭 링크 추적과 Fail-Closed를 갖춘 하드코딩 `PrivacyPathDenylist`로 파일 열기 전 `.env*`, `.secrets`, `.ssh`, `.gnupg`, `.aws`, `vault` 경로를 차단합니다. LaunchAgent plist 읽기를 자체 바이트급 `LaunchdPlistAllowlistReader`(`512 KiB` 제한 버퍼 + `memset_s` 제로화, `PropertyListSerialization` 폴백 금지, `EnvironmentVariables` 구조적 건너뛰기)로 통합했습니다.
- **LaunchAgent 4종 읽기 전용 심층 점검**: 개발 닥터 내에 조회 가능 / 읽기 전용 점검으로 내장되어 **만료된 예약 작업**, **종료 코드 `127` 실행 고스트**, **`~/Library/LaunchAgents` 디렉터리 잔여물**(`lstat` 전용), **비활성 데몬 및 콜드 가중치**를 확인할 수 있습니다. `healthScore`를 차감하거나 정리 자격을 확대하지 않으며, 종료 코드 `127` 항목은 복사 가능한 `launchctl bootout` 명령 문자열만 제공하고 언인스톨을 대신 실행하지 않습니다.
- **ADE 효율 및 컨텍스트 읽기 전용 점검**: 사이드바 추가 없이 「AI 에이전트 작업 공간」에 내장되며 모든 기능은 **조회 가능 / 읽기 전용 점검**으로만 동작합니다(파일 자동 수정·자동 정리 없음):
  - **컨텍스트 세금 레이더**: `CLAUDE.md`, `AGENTS.md`, `GEMINI.md` 및 Orca Bot `SOUL.md`/`MEMORY.md`의 바이트 수·줄 수와 **바이트 기준 추정 근사 토큰 수**(정확한 토크나이저 계산 아님)를 조회할 수 있고, `SKILL.md` frontmatter `>1 KB` 및 사본 드리프트를 읽기 전용으로 점검합니다.
  - **Orca 자동화 공회전 감지**(메인 앱 및 `cleannest ade` CLI 전용, MCP에서는 실행 금지): 서명 검증 및 `prompt` 제자리 삭제 후 `--precheck`가 없는 고빈도 자동화를 조회하며 **복사 가능한 사전 점검 스크립트 템플릿을 제공**합니다(자동화 설정을 자동 수정하지 않음).
  - **로컬 CI 워크플로 낭비 스캔**: 사용자가 승인한 로컬 워크스페이스 내에서만 `.github/workflows/*.yml|yaml`을 오프라인 스트리밍 스캔(`env:` 값 건너뛰기, 모호한 YAML 구문은 `uncertain`으로 Fail-Closed)하여 경로 필터·동시성 취소 누락과 macOS runner 비용 등급을 조회할 수 있습니다.
- **프로젝트 빌드 산출물 핫/콜드 계층화 및 실행 전 재검증**: 고정 경로 `/usr/bin/git` 읽기 전용 프로브로 `.hot`(7일 보호 읽기 전용 안내), `.dormant`(휴면 콜드 캐시), `.unknown`으로 구분합니다. 휴면 콜드 캐시는 기본 미선택(`isRecommended == false`)이며 수동 확인 후 휴지통으로 이동해 `CleanupExecutionLedger`로 복구할 수 있고, 실행 직전 Git 활동과 열린 파일을 재검증합니다(`.hot`·`.unknown` 선택 불가).
- **9개 명령 CLI · 17개 도구 MCP · 문서 전용 CI 고속 레인**: 읽기 전용 `cleannest` CLI를 **9개 명령**(`cleannest ade [--json]` 추가), 읽기 전용 stdio `CleanNestMCP`를 **17개 도구**(`cleannest.ade_context_tax`, `cleannest.ci_workflow_audit` 추가)로 확장하고 `.github/workflows/ci.yml`에 Fail-Closed 문서 전용 Ubuntu 고속 레인을 도입했습니다.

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
      <img src="docs/images/readme/space-advisor.png" alt="7차원 공간 절약 진단 및 숨겨진 용량 함정">
      <br><strong>5. 7차원 공간 절약 진단 및 휴지통 복구 원장</strong><br>
      <sub><code>code_sign_clone</code>, <code>.turbo/.next</code>, 삭제된 앱 잔여물을 쉬운 설명과 함께 탐지하며 모든 정리는 macOS 휴지통과 복구 원장을 거칩니다.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/containers-simulators.png" alt="컨테이너 가상 디스크 및 Xcode 시뮬레이터 거버넌스">
      <br><strong>6. 컨테이너 & 시뮬레이터 · 9명령 CLI · 17도구 MCP 3.0</strong><br>
      <sub>Docker / OrbStack 가상 디스크 APFS 블록 대조 및 휴지통 우선 시뮬레이터 정리. 9명령 읽기 전용 <code>cleannest</code> CLI와 17개 도구 <code>CleanNestMCP</code>를 제공합니다.</sub>
    </td>
  </tr>
</table>

## 다운로드 및 설치

```bash
brew install --cask n9896027/tap/cleannest
```

1. 또는 [cleannest.si](https://cleannest.si/)(`dl.cleannest.si` 글로벌 에지 미러) 및 [최신 공식 Release](https://github.com/n9896027/CleanNest/releases/latest)에서 **`CleanNest-0.15.1-76.pkg`**(또는 `CleanNest-0.15.1-76.zip`)를 다운로드합니다.
2. `SHA256SUMS`로 해시를 대조한 뒤 macOS 설치 프로그램에서 `/Applications/CleanNest.app` 설치를 확인합니다.
3. 일반 사용 및 업데이트 검증은 macOS 기본 `pkgutil` / `spctl`만 사용하며 **Xcode, Command Line Tools, Homebrew가 필요하지 않습니다**(macOS 14 Sonoma 이상, Universal 2 지원).

## 보안 및 검증 경계

클라우드 텔레메트리나 계정 가입이 없으며 `/System`, `/Library`, 홈 루트, `/Volumes`, 심볼릭 링크는 정리 대상에서 제외되고 `rm -rf`를 사용하지 않습니다. 선택형 로컬 AI는 `http://127.0.0.1:<port>/v1`만 허용하며 삭제나 프로세스 종료 권한이 없습니다([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

앱 내부 UI는 English, 중국어 간체, 중국어 번체 3개 언어 String Catalog(4,606개 키)를 제공합니다. 이 한국어 README는 프로젝트 범위를 정확히 안내하기 위한 문서이며 한국어 UI 번역 완료를 의미하지 않습니다. 또한 로컬 단위 테스트(698개), `CleanNestSelfTest`, Core/Store 프로브, 데모 스크린샷 및 정적 점검은 전체 버튼 수동 GUI 상태 매트릭스 검증, 실기 키보드/VoiceOver 점검, 48시간 연속 상주 테스트, 물리적 Intel 실기, 배터리/팬 없는 Mac, 클린 macOS 14 첫 설치 검증을 대체하지 않습니다([0.15.1 검증 기록](docs/VERIFICATION-0.15.1.md)). 코드는 [GPL-3.0 License](LICENSE)(기여자 라이선스 약관은 [CLA.md](CLA.md))를 따릅니다.
