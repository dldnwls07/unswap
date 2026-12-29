[English](README.md) · [한국어](README.ko.md)

<div align="center">
  <img src="docs/images/app-icon.png" alt="Unswap" width="96" height="96" />
  <h1>Unswap</h1>
  <p><strong>지금 쓰고 있는 맥의 메모리 여유 공간을 되찾으세요.</strong><br /><sub><em>Get your headroom back on the Mac you actually have.</em></sub></p>
  <p>
    <code>v0.6.2</code> · macOS 15+ · Apple Silicon (<code>arm64</code>) · 텔레메트리 없음 · MIT 라이선스
  </p>
  <p>
    <a href="#주요-기능">주요 기능</a> ·
    <a href="#안전-모델">안전 모델</a> ·
    <a href="#지원-프로세스-규칙">지원 규칙</a> ·
    <a href="#지원-개발자-캐시">개발자 캐시</a> ·
    <a href="#cli-unswap-cli">CLI</a> ·
    <a href="#미서명-빌드-설치-방법">설치</a> ·
    <a href="#소스에서-빌드하기">빌드</a> ·
    <a href="#자주-묻는-질문-faq">FAQ</a>
  </p>
</div>

Unswap은 Apple Silicon 맥(`macOS 15+`, `arm64` 전용)을 위한 가벼운 메뉴 막대 앱 및 CLI(`unswap-cli`)입니다. 잊고 있던 개발용 백그라운드 프로세스와 비대해진 캐시/임시 파일을 감지하고, 근거를 확인한 뒤 안전하게 정리할 수 있도록 돕습니다.

<p align="center">
  <img src="docs/images/unswap-readme-ko.gif" alt="Unswap v0.6.2 소개 루프" width="820" />
</p>

<p align="center">
  <img src="docs/images/processes-ko.png" alt="Unswap 개발 프로세스 화면: 앱이 남긴 서버와 판정 근거" width="820" />
</p>

<p align="center">
  <img src="docs/images/caches-ko.png" alt="Unswap 개발자 캐시 및 안전 확인 인스펙터" width="820" />
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/dashboard-ko.png" alt="Unswap 하드웨어 대시보드" width="100%" /><br />
      <sub><strong>대시보드</strong> — 하드웨어 정보, 탐지된 프로세스·캐시 및 확보한 메모리 요약</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/memory-ko.png" alt="Unswap 메모리 압박 그래프 및 세부 항목" width="100%" /><br />
      <sub><strong>메모리</strong> — 압박 추이, 스왑, 메모리를 쓰는 도구, 앱이 남긴 프로세스</sub>
    </td>
  </tr>
</table>

---

## 주요 기능

- **메뉴 막대 및 빠른 팝오버**: 실시간 메모리 압박 표시와 빠른 정리 버튼(회수할 메모리 표시)을 제공하고, Stats·iStat Menus와 함께 쓸 때를 위해 메모리가 부족할 때만 압박을 보여주는 조용한 아이콘을 고를 수 있으며, 백그라운드 동작 모드(`Cmd+Q`/`Cmd+W` 시 메뉴 막대 유지, 창 닫기만 유지, 함께 종료)를 선택할 수 있습니다.
- **Process Guardian**: `.inspector` 패널로 판정 근거를 보여주고, 어떤 앱이 남긴 프로세스인지 알려주며(Unswap이 실행 중인 것을 본 앱), 이름이나 LISTEN 포트(`:5173`)로 검색할 수 있습니다. 정리해도 계속 되살아나는 데몬은 안내하고, 원클릭 일괄 정리(Gradle 우선 종료 → 재스캔 → Kotlin) 및 선택형(기본값 꺼짐) 유휴 Gradle/Kotlin 데몬 자동 정리를 지원합니다.
- **허용 목록 기반 개발자 캐시 정리**: 허용 목록에 등록된 개발자 캐시 40개 경로만 스캔하며, 유지되는 항목·복구 방식·캐시를 쓰는 도구(Gradle/Kotlin, Xcode, Homebrew, npm, Yarn)가 실행 중일 때의 차단 여부를 안내한 뒤 macOS 휴지통으로 안전하게 이동합니다.
- **메모리 부족 알림 (선택형)**: 메모리 압박이 높아지거나 스왑이 RAM의 4분의 1을 넘으면 한 시간에 최대 한 번 조용한 배너로 알리고, 정리할 수 있는 유휴 개발 프로세스를 함께 보여줍니다. 누르면 근거 화면이 열리며, 알림이 정리를 실행하지는 않습니다.
- **캐시 증가 추세**: 스캔할 때마다 캐시 크기를 기억하고, 하루 2GB 이상 늘어나는 캐시를 표시해 디스크를 채우기 전에 알아챌 수 있습니다.
- **정리 기록 (History)**: 로컬 `history.jsonl`에 정리 내역을 저장하고, 종료 10초 뒤 실제 확보된 메모리와 데몬 재실행(respawn) 여부를 추적합니다. 결과별로 거르고, 보이는 기록을 JSON으로 내보낼 수 있습니다.
- **대시보드 및 메모리 화면**: Apple Silicon 사양, 디스크 여유 공간, 스왑 사용량, 최근 15분 메모리 압박 그래프 및 앱/와이어드/압축/여유 메모리 세부 내역, 그리고 어떤 개발 도구가 메모리를 얼마나 쓰는지(정리 가능한 양 포함), 어떤 앱이 프로세스를 남겼는지를 보여줍니다.
- **차분한 네이티브 디자인**: SwiftUI/AppKit 기반 macOS 15+ 디자인, 절제된 macOS 26+ Liquid Glass 컨트롤, 동작 줄이기(Reduce Motion) 지원, 한국어/영어 현지화를 제공합니다.

---

## 하는 일 / 하지 않는 일

### 하는 일
- RAM과 스왑을 점유 중인 개발 프로세스를 감지합니다. (Gradle 8/9, Kotlin 2.x 데몬은 안전 수동 / 선택형 자동 정리 지원, Node.js/Python/MCP 서버는 감지 전용, 단 고아 MCP 서버와 고아 개발 서버는 수동 정리 가능)
- 허용 목록에 등록된 개발자 캐시를 스캔하고, 승인한 항목만 macOS 휴지통으로 안전하게 이동해 언제든 복원할 수 있습니다.
- 프로세스 식별 정보, 메모리 점유량, 안전 판정 근거, 정리 기록(History), 하드웨어 대시보드와 단축키(`Cmd+1`–`5`, `Cmd+R`, `Cmd+,`)를 제공합니다.
- 가벼운 메뉴 막대 UI와 `unswap-cli` 명령(`scan`, `explain`, `clean`, `caches`, `watch`, `help`, `--help`, `--version`)을 제공합니다.

### 하지 않는 일
- **직접 켜지 않으면 자동으로 프로세스를 종료하지 않습니다** — 자동 정리는 기본적으로 꺼져 있습니다. 설정에서 켜면 유휴 Gradle·Kotlin 데몬만, 수동 버튼과 같은 종료 직전 안전 검사를 통과한 경우에 정리합니다. 보호한 도구는 건드리지 않고, 정리해도 계속 다시 실행되는 도구는 건너뜁니다. Node·Python·MCP는 자동으로 정리하지 않고 디스크 캐시는 항상 승인이 필요합니다.
- **`SIGKILL`(`kill -9`)을 사용하지 않습니다** — 오직 `SIGTERM`만 사용합니다.
- **알 수 없는(Unknown) 프로세스를 종료하지 않습니다** — 식별되지 않거나 모호한 프로세스는 건드리지 않습니다.
- **root, 시스템, 다른 사용자의 프로세스를 건드리지 않습니다** — 현재 사용자 UID 소유 프로세스만 검사합니다.
- **다른 프로세스의 환경 변수나 `~/.npmrc` 등 인증 파일을 읽지 않습니다.**
- **원격 분석(텔레메트리)을 수집하거나 전송하지 않습니다.**

---

## 안전 모델

모든 프로세스 정리 동작은 엄격한 5단계 파이프라인을 거칩니다:

```text
Identify (식별) ──▶ Assess (판단) ──▶ Approve (승인) ──▶ Revalidate (재검증) ──▶ SIGTERM only
```

1. **Identify (식별)**: 현재 UID 소유 프로세스의 `argv`만 확인합니다(환경 변수는 버립니다).
2. **Assess (판단)**: 순수 도메인 규칙이 안전한 정리 대상인지 판별합니다. **Unknown 프로세스는 절대 종료하지 않습니다.**
3. **Approve (승인)**: UI/CLI에서 사용자가 직접 승인한 대상(90초 유휴 기준) 또는 설정에서 켠 선택형 자동 정리(기본값 꺼짐, 유휴 Gradle/Kotlin 데몬 전용)만 진행하며, 두 경로 모두 동일한 재검증을 거칩니다.
4. **Revalidate (재검증)**: 시그널 전송 직전에 `PID`, 프로세스 시작 시각(`startMicros`), 실행 파일 경로(`proc_pidpath` 실행 교체 검사), 보호 상태, 최소 3초간의 CPU/디스크 활동률을 다시 확인합니다.
5. **SIGTERM only**: 격리된 단일 종료 경로(`SignalTerminator.swift`)가 `fileprivate` 이니셜라이저로 보호된 `RevalidatedTarget` 토큰만 받아 `SIGTERM`을 전송하며, SwiftLint 규칙으로 강제됩니다.

### 캐시 안전 가드
- **엄격한 허용 목록(40개 경로)**: `DevToolCacheCatalog`에 정확히 등록된 경로만 정리 대상으로 취급합니다.
- **심볼릭 링크 및 컨테이너 별칭 차단**: 경로 내 심볼릭 링크와 샌드박스 컨테이너의 사용자 폴더 별칭(`Documents`, `Downloads`, `Desktop`, `Pictures`, `Music`, `Movies`)은 거부합니다.
- **실행 중인 소유자 확인**: Gradle, Xcode, npm, Yarn, Homebrew 캐시는 해당 도구가 실행 중이면(npm은 설치 중일 때만, Gradle 캐시는 Kotlin 데몬이 떠 있어도), 또는 프로세스 목록을 확인할 수 없으면 정리를 차단합니다.
- **보호 경로 제외 목록**: `.npmrc`, `.netrc`, `.pypirc`, `.ssh`, `.gnupg`, `.aws`, `.aws/cli/cache`, `.yarn/berry/cache`, `.jupyter/runtime`, `.cache/huggingface`, `.cache/torch`, `.cache/tensorflow`, `.cache/wandb`는 절대 건드리지 않습니다.
- **휴지통 우선 복구**: 승인된 캐시는 영구 삭제 대신 macOS 휴지통으로 이동하므로 언제든 복원할 수 있습니다.

---

## 지원 프로세스 규칙

| 대상 | 모드 | 범위 |
| --- | --- | --- |
| Gradle 8 / 9 데몬 | 감지 + 수동 / 선택형 자동 정리 | 재검증 후 안전한 `SIGTERM` 정리 (10초 유예, Kotlin보다 먼저 종료) |
| Kotlin 2.x 컴파일러 데몬 | 감지 + 수동 / 선택형 자동 정리 | 재검증 후 안전한 `SIGTERM` 정리 (5초 유예) |
| Node.js 개발 프로세스 | 감지 전용, 고아 Vite·Next.js 개발 서버는 수동 정리 | 고아 = 띄운 터미널·에디터·에이전트가 종료됨. 연결된 클라이언트가 있으면 정리하지 않음 |
| Python 개발 프로세스 | 감지 전용, 고아 uvicorn·`http.server` 서버는 수동 정리 | Node.js와 같음. launchd가 실행하는 서비스는 건드리지 않음 |
| MCP 서버 (`npx`, `npm exec`, `uvx`, Node 진입점) | 감지 전용, 고아일 때 수동 정리 | 고아 = 띄운 앱이 종료됐고 LISTEN 포트·들어오는 연결이 없음 |

---

## 지원 개발자 캐시

Unswap은 홈 디렉터리(`~/`) 아래의 허용 목록 40개 경로만 스캔합니다:

| 생태계 | 도구 | 경로 | 안전 등급 | 복구 방식 |
| --- | --- | --- | --- | --- |
| Python | `uv` | `~/.cache/uv`, `~/Library/Caches/uv` | 안전 | 자동 재생성 |
| Python | `pip` | `~/Library/Caches/pip`, `~/.cache/pip` | 안전 | 자동 재생성 |
| Python | `Poetry` | `~/Library/Caches/pypoetry/{cache,artifacts}`, `~/.cache/pypoetry/{cache,artifacts}` | 안전 | 자동 재생성 |
| JVM / Android | `Gradle` | `~/.gradle/caches`, `~/.gradle/wrapper/dists` *(Gradle/Kotlin 실행 중 차단)* | 안전 | 자동 재생성 |
| JVM / Android | `Maven` | `~/.m2/repository` *(기본 미선택)* | 주의 | 로컬 아티팩트 포함 가능 |
| Swift / Apple | `Xcode` | `~/Library/Developer/Xcode/DerivedData` *(Xcode나 xcodebuild 실행 중에는 차단)* | 안전 | 자동 재생성 |
| Swift / Apple | `Xcode` | `~/Library/Developer/Xcode/{iOS,watchOS} DeviceSupport` *(기본 선택 해제, Xcode 실행 중에는 차단)* | 주의 | 기기를 다시 연결하면 복사됨 |
| Swift / Apple | `SwiftPM` | `~/Library/Caches/org.swift.swiftpm` | 안전 | 자동 재생성 |
| Swift / Apple | `CocoaPods` | `~/Library/Caches/CocoaPods` | 안전 | 자동 재생성 |
| JS / TS | `npm` | `~/.npm/_cacache` *(npm이나 npx가 설치 중이면 차단)* | 안전 | 자동 재생성 |
| JS / TS | `Yarn 1` | `~/Library/Caches/Yarn` *(Yarn 실행 중에는 차단)* | 안전 | 자동 재생성 |
| JS / TS | `Bun` | `~/.bun/install/cache` | 안전 | 자동 재생성 |
| JS / TS | `Deno` | `~/Library/Caches/deno`, `~/.cache/deno` | 안전 | 자동 재생성 |
| JS / TS | `node-gyp` | `~/Library/Caches/node-gyp`, `~/.cache/node-gyp` | 안전 | 자동 재생성 |
| JS / TS | `Electron` | `~/Library/Caches/electron`, `~/Library/Caches/electron-builder` | 안전 | 자동 재생성 |
| JS / TS | `Playwright` | `~/Library/Caches/ms-playwright`, `~/.cache/ms-playwright` *(기본 미선택)* | 주의 | 수동 재설치 필요 |
| JS / TS | `Puppeteer` | `~/.cache/puppeteer` *(기본 미선택)* | 주의 | 수동 재설치 필요 |
| Rust | `Cargo` | `~/.cargo/registry/{cache,index}`, `~/.cargo/git/{db,checkouts}` | 안전 | 자동 재생성 |
| macOS | `Homebrew` | `~/Library/Caches/Homebrew` *(brew 실행 중에는 차단)* | 안전 | 필요하면 다시 받음 |
| Go | `Go build` | `~/Library/Caches/go-build` | 안전 | 자동 재생성 |
| Dart / Flutter | `Pub` | `~/.pub-cache/{hosted,git}` *(기본 미선택)* | 주의 | 수동 재설치 필요 |
| .NET | `NuGet` | `~/.local/share/NuGet/http-cache` *(기본 미선택)* | 안전 | 자동 재생성 |
| .NET | `NuGet` | `~/.nuget/packages` *(기본 미선택)* | 주의 | 로컬 아티팩트 포함 가능 |
| 공통 | 중단된 다운로드 조각 | `~/.cache`, `~/.npm/_npx` *(1시간 동안 변화 없는 `*.tmp.<pid>.<id>` 파일만, 폴더 자체는 옮기지 않음)* | 안전 | 필요하면 다시 받음 |

인증·자격 증명 및 ML 모델 캐시 경로(`.npmrc`, `.netrc`, `.pypirc`, `.ssh`, `.gnupg`, `.aws`, `.aws/cli/cache`, `.yarn/berry/cache`, `.jupyter/runtime`, `.cache/huggingface`, `.cache/torch`, `.cache/tensorflow`, `.cache/wandb`)는 명시적으로 제외되어 스캔하거나 수정하지 않습니다.

---

## CLI (`unswap-cli`)

```sh
unswap-cli scan [--json [--raw] [--all]] [--interval <sec>]
unswap-cli explain <pid> [--interval <sec>]
unswap-cli clean <pid> [--dry-run] [--interval <sec>]
unswap-cli caches [--json]
unswap-cli caches clean <id> [--dry-run]
unswap-cli watch [--interval <sec>] [--count <n>] [--json]
unswap-cli --help | -h | help | --version | -v
```

| 명령 | 설명 |
| --- | --- |
| `scan` | 탐지한 개발 프로세스를 도구·메모리·상태와 함께 보여 줍니다. `--json`은 전체 진단 결과를 JSON으로 출력합니다 (`--raw`, `--all`). |
| `explain <pid>` | 단일 PID의 규칙 매칭 결과, 식별 정보 및 안전 근거를 출력합니다. |
| `clean <pid>` | 안전 후보에 대해 재검증 후 `SIGTERM` 정리 파이프라인을 실행합니다 (`--dry-run` 시 시그널 미전송). |
| `caches` | 발견된 허용 목록 개발자 캐시를 나열합니다 (`--json` 지원). `caches clean <id> [--dry-run]`으로 휴지통 이동을 수행합니다. |
| `watch` | 주기적 프로세스 스캔 결과를 스트리밍합니다 (리다이렉션 유실 방지를 위한 줄 버퍼 출력; `--interval`, `--count`, `--json`). |

### 코딩 에이전트 스킬

[`skills/unswap/SKILL.md`](skills/unswap/SKILL.md)는 코딩 에이전트(Claude Code, Codex 등 `SKILL.md`를 읽는 도구)가 "왜 스왑이 쌓였지?"에 `unswap-cli`로 답하게 합니다. 먼저 읽기만 하고, 정리 전에는 항상 dry-run을 거치며, 사용자가 승인한 것만 정리하고, `kill`이나 `rm`으로 우회하지 않습니다. `PATH`에 `unswap-cli`가 있어야 합니다.

Claude Code에서는 플러그인으로 설치합니다.

```sh
claude plugin marketplace add dldnwls07/unswap
claude plugin install unswap@unswap
```

플러그인에는 세션 시작 확인도 들어 있습니다. 실행한 앱이나 세션이 끝났는데도 남아 있는 MCP 서버가 있으면 Claude Code가 개수, 메모리, 이름을 한 줄로 보여 줍니다. 읽기만 하고 정리하지 않으며, 알릴 것이 없거나 `unswap-cli`가 없으면 아무것도 표시하지 않습니다. 스킬만 쓰려면 `skills/unswap/`을 `~/.claude/skills/unswap/`에 복사하세요.

---

## 단축키

| 단축키 | 동작 |
| --- | --- |
| `Cmd+1` | 대시보드 |
| `Cmd+2` | 개발 프로세스 |
| `Cmd+3` | 캐시 |
| `Cmd+4` | 기록 |
| `Cmd+5` | 메모리 |
| `Cmd+,` | 설정 |
| `Cmd+R` | 캐시 새로고침 |
| `Cmd+O` | 메인 창 열기 (메뉴 막대 팝오버에서) |
| `Cmd+W` | 메인 창 닫기 (백그라운드 동작 모드가 끔이 아니면 메뉴 막대에서 계속 실행) |
| `Cmd+Q` | 백그라운드 동작 모드가 켬이면 창만 닫고 메뉴 막대 유지, 그 외에는 Unswap 종료 |
| `Cmd+Opt+Q` | Unswap 종료 (백그라운드 동작 모드가 켬일 때만) |

---

## 미서명 빌드 설치 방법

Unswap은 **미서명(ad-hoc 서명)** 빌드로 배포됩니다. 아래 세 가지 방법 중 하나를 선택하세요.

### 방법 1: 소스에서 직접 빌드
아래의 [소스에서 빌드하기](#소스에서-빌드하기) 절차를 따라 `Unswap.app`과 `unswap-cli`를 로컬에서 직접 빌드합니다.

### 방법 2: `curl` + SHA-256 검증
릴리스 아카이브와 체크섬 파일을 내려받아 검증한 뒤 실행합니다:

```sh
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.6.2/Unswap-v0.6.2-macos-arm64.zip
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.6.2/Unswap-v0.6.2-macos-arm64.zip.sha256
shasum -a 256 -c Unswap-v0.6.2-macos-arm64.zip.sha256
unzip Unswap-v0.6.2-macos-arm64.zip
```

CLI 아카이브를 내려받으려면 `Unswap-v0.6.2-macos-arm64.zip`을 `unswap-cli-v0.6.2-macos-arm64.zip`으로 바꾼 뒤, `unswap-cli`를 `PATH`에 있는 폴더로 옮기세요.

### 방법 3: 브라우저 다운로드 + "그래도 열기 (Open Anyway)"
Unswap은 Apple 공증(Notarization)을 받지 않아 브라우저로 내려받으면 macOS Gatekeeper 경고가 표시됩니다:
1. `Unswap.app`을 `/Applications`로 옮긴 뒤 한 번 실행을 시도합니다.
2. **시스템 설정 → 개인정보 보호 및 보안**을 엽니다.
3. Unswap 관련 차단 안내 옆의 **그래도 열기(Open Anyway)**를 클릭합니다.

---

## 소스에서 빌드하기

요구 사항:
- Apple Silicon Mac (`arm64`), **macOS 15+**
- **Xcode `27.3`** ([`.xcode-version`](.xcode-version) 참고)

```sh
git clone https://github.com/dldnwls07/unswap.git
cd unswap

# 1. UnswapKit + unswap-cli 빌드 및 테스트
cd Packages/UnswapKit
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors
cd ../..

# 2. Unswap.app 빌드 (ad-hoc 서명 Release)
xcodebuild -project Unswap.xcodeproj -scheme Unswap -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/release-derived \
  ARCHS=arm64 CODE_SIGN_IDENTITY="-" ENABLE_HARDENED_RUNTIME=YES \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES build

# 3. SwiftLint 실행
./scripts/install-swiftlint.sh
./.tools/bin/swiftlint lint --config .swiftlint.yml
```

---

## 개인정보 보호

- **텔레메트리 없음**: 사용량 추적, 분석, 크래시 자동 업로드가 전혀 없습니다.
- **외부 요청 단 1건**: 주 1회 GitHub Releases에서 새 버전 여부를 확인하는 요청 외에는 어떠한 네트워크 통신도 하지 않습니다.
- **민감 정보 비접근**: 다른 프로세스의 환경 변수를 읽지 않으며, `~/.npmrc` 및 자격 증명 파일에 접근하지 않습니다.

---

## 제거 방법

Mac에서 Unswap을 완전히 삭제하려면:

1. 실행 중인 Unswap을 종료합니다.
2. **시스템 설정 → 일반 → 로그인 항목**에서 Unswap이 등록되어 있다면 제거합니다.
3. `/Applications/Unswap.app` (및 `PATH`에 복사한 `unswap-cli` 바이너리)을 삭제합니다.
4. 애플리케이션 지원 폴더를 삭제합니다:
   ```sh
   rm -rf ~/Library/Application\ Support/Unswap/
   ```
5. 환경설정 plist 파일(존재하는 경우)을 삭제합니다:
   ```sh
   rm -f ~/Library/Preferences/*unswap*.plist
   ```
6. Claude Code 플러그인을 설치했다면 제거합니다:
   ```sh
   claude plugin uninstall unswap@unswap
   claude plugin marketplace remove unswap
   ```

---

## 자주 묻는 질문 (FAQ)

### 그냥 `rm -rf ~/Library/Caches` 하면 안 되나요?
`~/Library/Caches`를 통째로 지워도 이미 메모리와 스왑을 기가바이트 단위로 점유하고 있는 Gradle/Kotlin 데몬 프로세스는 사라지지 않습니다. 반대로 실행 중인 앱이나 빌드의 캐시를 무작정 지우면 작업 상태가 깨지거나 불필요한 전체 재빌드가 발생합니다. Unswap은 상주 프로세스 감지와 검증된 규칙 기반 정리를 구분해 안전하게 처리합니다.

### 그냥 `idletimeout`을 설정하면 되지 않나요?
도구별 `idletimeout`은 해당 옵션을 지원하는 일부 도구에만 적용되며, 기본 대기 시간도 긴 경우가 많습니다(예: Gradle 데몬 기본값 3시간). Kotlin, IDE가 띄운 워커, Node, Python, MCP 서버에는 통합된 타임아웃 제어가 없거나 일관되지 않습니다. 무엇보다 메모리 압박은 몇 시간 뒤가 아니라 **지금** 프로젝트를 전환하는 순간 발생합니다.

---

## 문서

- [CHANGELOG.md](CHANGELOG.md) — 릴리스 기록 및 주요 변경 사항
- [docs/architecture.md](docs/architecture.md) — 구조 불변식, 모듈 경계, 판정 모델 및 정리 설계
- [docs/design-system.md](docs/design-system.md) — Calm Design 토큰, Liquid Glass 정책 및 접근성 식별자
- [docs/gate0-results.md](docs/gate0-results.md) — v0.1 규칙을 뒷받침하는 실기기 측정 기록
- [SECURITY.md](SECURITY.md) — 보안 취약점 제보 절차

---

## 오픈 소스이지만 외부 기여(PR)는 받지 않습니다

Unswap은 [MIT 라이선스](LICENSE)로 공개되어 누구나 코드를 감사하고 직접 빌드할 수 있습니다.

다만 [Stats](https://github.com/exelban/stats) 프로젝트와 마찬가지로 **외부 Pull Request는 자동으로 닫힙니다.** 사용자 맥의 프로세스를 검사·종료하는 소프트웨어 특성상 모든 코드 변경은 내부에서 직접 작성하고 검증합니다.

버그 제보, 오탐(False Positive) 신고, 새 도구 지원 요청은 [GitHub Issues](https://github.com/dldnwls07/unswap/issues/new/choose)를 이용해 주세요.
