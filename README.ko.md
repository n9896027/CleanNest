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

[공식 웹사이트 cleannest.si](https://cleannest.si/) · [GitHub Releases (v0.23.0)](https://github.com/n9896027/CleanNest/releases/tag/v0.23.0) · [변경 내역](CHANGELOG.md) · [0.23.0 검증 기록](docs/VERIFICATION-0.23.0.md) · [보안](SECURITY.md)

</div>

**Claude Code, Codex, Cursor**를 오래 실행한 뒤 창을 닫아도 고아 MCP 프로세스가 백그라운드에 남아 RAM을 계속 차지합니다. 리스닝 포트는 어떤 **Git Worktree**에 속하는지 파악하기 어렵고, **Apple Silicon** 통합 메모리에서 실행 중인 개발 도구와 함께 얼마나 큰 로컬 모델을 올릴 수 있는지도 바로 가늠하기 어렵습니다. CleanNest는 이러한 런타임 상태와 디스크 점유를 하나의 로컬 근거 체인으로 모읍니다. **근거를 먼저 확인하고 직접 결정하며, 모든 파일 정리는 기본값으로 macOS 휴지통으로 이동해 언제든 복구할 수 있습니다.** 17개 무료 읽기 전용 MCP 도구와 9개 명령 CLI에는 쓰기 권한이 없으며, Pro 토큰화 협업 도구는 커널 서명 검증 UDS, 네이티브 승인 카드, 영구 라이선스 면제 휴지통 복구로 엄격히 제어됩니다.

### 빠른 설치

```bash
brew install --cask n9896027/tap/cleannest
```

- **Apple 공증 설치 프로그램**: [GitHub Releases (`v0.23.0`)](https://github.com/n9896027/CleanNest/releases) 또는 [cleannest.si](https://cleannest.si/) (`dl.cleannest.si`)에서 Universal 2 공증 `CleanNest-0.23.0-89.pkg`를 바로 다운로드할 수 있습니다. Xcode나 터미널이 필요하지 않습니다.
- **22개 도구 `CleanNestMCP` 내장(17 읽기 전용 + 5 Pro 토큰화 협업)**: 9개 명령 읽기 전용 `cleannest` CLI와 22개 도구 stdio MCP 서버(`CleanNestMutation` 링크 0)를 함께 제공합니다. 17개 무료 읽기 전용 도구에 더해 5개 Pro 토큰화 협업 도구는 `SecCodeCheckValidity` 커널 서명 검증 로컬 UDS, 경로/PID 무인자 스키마, 네이티브 승인 카드, 휴지통 우선 및 영구 라이선스 면제 복구를 지원하며 10개 클라이언트/4개 스킬 디렉터리 온보딩을 제공합니다.

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-whale-overview.png" alt="CleanNest Cosmic Sovereign 플래그십 개요: 1600p 10-bit HEVC 제로카피 시네마 플레이트와 웜 옵시디언 글래스 콘솔">
      <p align="center"><sub><strong>Cosmic Sovereign(Pro 플래그십)</strong> · 제로카피 <code>2560×1600 30fps 10-bit HEVC</code> 시네마 플레이트(<code>33.6 MB</code> 내장) + 웜 옵시디언 콘솔</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/settings-three-skins.png" alt="CleanNest 설정 화면의 3단계 스킨 전환 및 33.6 MB 1600p 내장 플레이트 상태">
      <p align="center"><sub><strong>3단계 스킨 전환 & 오프라인 소재 상태</strong> · 무료 기본 <code>Aurora</code> + 제로 Metal <code>Classic</code>, Pro 전용 <code>Cosmic Sovereign</code>(4K 슬롯 예약)</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/cosmic-menubar-popovers.png" alt="CleanNest 듀얼 메뉴 바 팝오버">
      <p align="center"><sub><strong>듀얼 메뉴 바 팝오버</strong> · 로컬 모델 런타임 센터와 6개 지표 실시간 모니터</sub></p>
    </td>
    <td width="50%">
      <img src="docs/images/readme/cosmic-floating-capsule.png" alt="CleanNest 플로팅 텔레메트리 캡슐 및 데스크톱 3카드">
      <p align="center"><sub><strong>플로팅 텔레메트리 캡슐 & 데스크톱 3카드</strong> · 라이트 시스템 설정에서도 고대비 다크(<code>16.22:1–18.71:1</code>) 자동 유지</sub></p>
    </td>
  </tr>
</table>

<p align="center"><sub>합성 데모 데이터(<code>CLEANNEST_DEMO=1</code>) · 실제 로컬 macOS UI · 개인 파일 및 비공개 프로세스 정보 없음</sub></p>

## v0.23.0(Build 89) 주요 업데이트

**v0.23.0(Build 89)**은 개인 AI 협업을 위한 **Agent-Native 제어 플레인**과 **무료 코어 인식·MCP 프로토콜 보정**을 함께 제공합니다. `CleanNestMCP`는 총 **22개 도구**(영구 무료 읽기 전용 17개 + Pro 2단계 토큰화 제어 도구 5개)로 확장되었으며, `CleanNestMCP`와 `CleanNestCLI`는 여전히 `CleanNestMutation` 링크가 전혀 없습니다(설치 프로그램·업데이터 보호 로직 `0 diff`). 로컬에서 **1,217개 자동화 테스트**(실패 0, 조건부 건너뜀 2, 추가 `defaults domains` 0, `AgentNativeProSecurityAndExecutionTests` 10/10 연속 통과), `CleanNestSelfTest`, `Tests/ReleaseFixtures/offline.py`, 3개 언어 **7,336개 키** 이중 경로 엄격 소스 감사(누락 0, 검토 필요 0, 영어 CJK 누출 0), 정적 접근성 감사(94개 파일 0건), `Tools/check-ui.py --strict`(216 렌더링 / 1,852 키프레임 / 최소 대비 16.21 / 오류 0)를 모두 통과했습니다([CHANGELOG.md](CHANGELOG.md) / [0.23.0 검증 기록](docs/VERIFICATION-0.23.0.md)):

- **Agent-Native 토큰화 제어 플레인(22개 도구)**: 경로/PID 무인자 스키마 및 정규식 HMAC 단기 토큰, `0700`/`0600` 로컬 UDS + `LOCAL_PEERTOKEN` + 커널 `SecCodeCheckValidity`(`Identifier=com.zone.cleannest.mcp`) 인증, APFS 3지표 영수증, 휴지통 우선 및 **영구 라이선스 면제 트랜잭션 복구**, 종료 트리거 지연 정리 큐, 단조 증가 크로스 AI 보호 방패, 네이티브 Tier 1 승인 카드, **10개 클라이언트 / 4개 스킬 디렉터리** 온보딩(`781`바이트 `SKILL.md` 내장)을 제공합니다.
- **무료 코어 인식 및 MCP 프로토콜 보정**: `2024-11-05` 포함 다중 버전 MCP 날짜 폴백 협상, 스냅샷 `fresh` 인자 및 자동 `lstat`/TTL 검증, 7종 AI 개발자 디렉터리(Orca/Codex 세션, MLX KV, `uv`, `pnpm` 하드링크 분리, Homebrew 다운로드, Hugging Face Hub 고립/구버전 blob) 활성·비활성 분리, `code_sign_clone` `lsof` 잠금 이분, 고아 프로세스 트리 하향 전파 및 `toolchains` 보호 일관성을 반영했습니다.
- **대칭 서명 검증 보강**: `build.sh`와 `scripts/verify-release-candidate.sh`가 `.app` 및 전개 `.pkg` 모두에서 `CleanNestMCP`의 `Identifier=com.zone.cleannest.mcp`와 macOS 14.0+ `CNShaders.metallib`을 대칭 검증합니다.

## 6대 핵심 기능

<table>
  <tr>
    <td width="50%">
      <img src="docs/images/readme/runtime-ports.png" alt="제로 서브프로세스 포트 및 Git Worktree 레이더">
      <br><strong>1. 제로 서브프로세스 포트 & Git Worktree 레이더</strong><br>
      <sub><code>proc_pidinfo</code>로 커널 소켓을 직접 읽어 리스닝 포트를 프로세스, 작업 디렉터리, Git Worktree 브랜치로 역매핑하고 <code>0.0.0.0</code> LAN 노출을 경고합니다.</sub>
    </td>
    <td width="50%">
      <img src="docs/images/readme/local-model-runtime.png" alt="로컬 모델 런타임 센터: 로컬 추론 서비스 토폴로지, 모델 가중치 점유 및 활성 모델 보호">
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
      <br><strong>6. 컨테이너 & 시뮬레이터 · 9명령 CLI · 22도구 MCP</strong><br>
      <sub>Docker / OrbStack 가상 디스크 APFS 블록 대조 및 휴지통 우선 시뮬레이터 정리. 9명령 읽기 전용 <code>cleannest</code> CLI와 22개 도구 <code>CleanNestMCP</code>(17 읽기 전용 + 5 Pro 토큰화, 10개 클라이언트 / 4개 스킬 디렉터리 지원)를 제공합니다.</sub>
    </td>
  </tr>
</table>

## 다운로드 및 설치

```bash
brew install --cask n9896027/tap/cleannest
```

1. 또는 [cleannest.si](https://cleannest.si/)(`dl.cleannest.si` 글로벌 에지 미러) 및 [최신 공식 Release](https://github.com/n9896027/CleanNest/releases/latest)에서 **`CleanNest-0.23.0-89.pkg`**(또는 `CleanNest-0.23.0-89.zip`)를 다운로드합니다.
2. `SHA256SUMS`로 해시를 대조한 뒤 macOS 설치 프로그램에서 `/Applications/CleanNest.app` 설치를 확인합니다.
3. 일반 사용 및 업데이트 검증은 macOS 기본 `pkgutil` / `spctl`만 사용하며 **Xcode, Command Line Tools, Homebrew가 필요하지 않습니다**(macOS 14 Sonoma 이상, Universal 2 지원).

## 보안 및 검증 경계

클라우드 텔레메트리나 계정 가입이 없으며 `/System`, `/Library`, 홈 루트, `/Volumes`, 심볼릭 링크는 정리 대상에서 제외되고 `rm -rf`를 사용하지 않습니다. 선택형 로컬 AI는 `http://127.0.0.1:<port>/v1`만 허용하며 삭제나 프로세스 종료 권한이 없습니다([SECURITY.md](SECURITY.md) / [PRIVACY.md](PRIVACY.md)).

앱 내부 UI는 English, 중국어 간체, 중국어 번체 3개 언어 String Catalog(7,336개 키, 이중 경로 엄격 소스 감사 누락 0)를 제공합니다. 이 한국어 README는 프로젝트 범위를 정확히 안내하기 위한 문서이며 한국어 UI 번역 완료를 의미하지 않습니다. 또한 로컬 단위 테스트(1,217개, 실패 0, 조건부 건너뜀 2, 신규 `defaults domains` 0, `AgentNativeProSecurityAndExecutionTests` 10/10 연속 통과), `CleanNestSelfTest`, `Tests/ReleaseFixtures/offline.py`, 엄격 UI 매트릭스(216 렌더링 / 1,852 키프레임), 로컬 빌드 및 정적 점검(94개 파일 0건)은 전체 버튼 수동 GUI 상태 매트릭스 검증, 실기 키보드/VoiceOver 점검, 공증 Developer ID 기반 서드파티 클라이언트 UDS 연동, 물리적 팬 Mac의 특권 헬퍼 SMC 쓰기, 48시간 연속 상주 테스트, 물리적 Intel 실기, 배터리/팬 없는 Mac, 클린 macOS 14 첫 설치 검증을 대체하지 않습니다([0.23.0 검증 기록](docs/VERIFICATION-0.23.0.md)). 이중 라이선스 모델: 저장소 소스 코드는 [GPL-3.0 License](LICENSE)(기여자 약관은 [CLA.md](CLA.md))를 따르며, 선택형 오프라인 `CN1` 상업 라이선스(`$19` Founding Pro / `$79` Team Pack, 로컬 Ed25519 검증, 네트워크 없음; `pro_undo_transaction` 복구는 영구 라이선스 면제)를 제공합니다.
