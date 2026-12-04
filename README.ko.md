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
[![GPLv3 License](https://img.shields.io/badge/License-GPLv3-38BDF8.svg)](LICENSE)

[공식 웹사이트 cleannest.si](https://cleannest.si/) · [최신 릴리스](https://github.com/n9896027/CleanNest/releases/latest) · [0.14.6 검증 기록](docs/VERIFICATION-0.14.6.md) · [보안](SECURITY.md)

</div>

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/overview.png" alt="CleanNest 0.14.6 조종석 (덕화 진주 백자 라이트 모드)">
      <p align="center"><sub><strong>덕화 진주 백자 (기본 라이트)</strong> · 순백 유약 립, 아코야 진주층 광채 및 비스크 홈</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cockpit-dark.png" alt="CleanNest 0.14.6 조종석 (옵시디언 헤일로 다크 모드)">
      <p align="center"><sub><strong>옵시디언 헤일로 (다크)</strong> · 매트 흑요석 캔버스, 박막 간섭 림 라이트 및 3D 진주 스펙트럼 바</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>합성 데모 데이터(<code>CLEANNEST_DEMO=1</code>) · 실제 로컬 macOS UI · 개인 파일 및 비공개 프로세스 정보 없음</sub></p>

## 0.14.6(Build 71) 주요 업데이트

**0.14.6(Build 71)**은 **옵시디언 헤일로 × 덕화 진주 백자 듀얼 머티리얼 디자인 시스템**, **쉬운 설명의 7차원 공간 절약 진단 및 4대 숨겨진 용량 함정 탐지**, **`22pt` 연속 스쿼클 반투명 데스크톱 HUD**를 도입했습니다. **525개 자동화 테스트**, 3개 언어(4,323개 키) 엄격 소스 감사 및 자체 검사를 모두 통과했습니다([0.14.6 검증 기록](docs/VERIFICATION-0.14.6.md)):

- **듀얼 머티리얼 UI & `22pt` 스쿼클 데스크톱 HUD**: 다크(흑요석 박막 간섭)와 라이트(진주 백자)를 실시간 전환하며, 실제 창 겹침(`CGWindowListCopyWindowInfo`) 감지 기반 네이티브 블러 카드를 제공합니다.
- **7차원 공간 절약 & 4대 숨겨진 함정 · 6종 컨테이너 · 7클라이언트 MCP**: `code_sign_clone`, `.turbo`/`.next`, 삭제된 앱 잔여물, `~/.mlx-serve`를 로그인·대화·코드 손실 없이 휴지통 우선으로 정리합니다.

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
      <br><strong>6. 컨테이너 & 시뮬레이터 · 7명령 CLI · 14도구 MCP 3.0</strong><br>
      <sub>Docker / OrbStack 가상 디스크 APFS 블록 대조 및 휴지통 우선 시뮬레이터 정리. 7명령 읽기 전용 <code>cleannest</code> CLI와 14개 도구 <code>CleanNestMCP</code>를 제공합니다.</sub>
    </td>
  </tr>
</table>

## 다운로드 및 설치

```bash
brew install --cask n9896027/tap/cleannest
```

1. 또는 [최신 공식 Release](https://github.com/n9896027/CleanNest/releases/latest) 및 [cleannest.si](https://cleannest.si/)에서 **`CleanNest-0.14.6-71.pkg`**(또는 `CleanNest-0.14.6-71.zip`)를 다운로드합니다.
2. `SHA256SUMS`로 해시를 대조한 뒤 macOS 설치 프로그램에서 `/Applications/CleanNest.app` 설치를 확인합니다.
3. 일반 사용 및 업데이트 검증은 macOS 기본 `pkgutil` / `spctl`만 사용하며 **Xcode, Command Line Tools, Homebrew가 필요하지 않습니다**(macOS 14 Sonoma 이상, Universal 2 지원).

## 보안 및 검증 경계

클라우드 텔레메트리나 계정 가입이 없으며 `/System`, `/Library`, 홈 루트, `/Volumes`, 심볼릭 링크는 정리 대상에서 제외되고 `rm -rf`를 사용하지 않습니다. 선택형 로컬 AI는 `http://127.0.0.1:<port>/v1`만 허용하며 삭제나 프로세스 종료 권한이 없습니다([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

앱 내부 UI는 English, 중국어 간체, 중국어 번체 3개 언어 String Catalog를 제공합니다. 이 한국어 README는 프로젝트 범위를 정확히 안내하기 위한 문서이며 한국어 UI 번역 완료나 물리적 Intel 실기·클린 macOS 14 설치 검증 대체를 의미하지 않습니다. 코드는 [GPL-3.0 License](LICENSE)(기여자 라이선스 약관은 [CLA.md](CLA.md))를 따릅니다.
