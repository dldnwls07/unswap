# 아키텍처 · 개발 규격

> 원본: Notion "02. 아키텍처 · 환경 적응 설계" (2026-11-17 확정본). 결정이 바뀌면 Notion을 먼저 고치고 이 파일을 맞춘다.
> Gate 0 실측으로 바뀐 부분은 **[Gate 0]** 로 표시했다. 상세는 [gate0-results.md](gate0-results.md).

Unswap은 설치 경로 · 도구 · 버전을 하드코딩하지 않는다. 모든 정리 동작은 식별 → 판정 → 사용자 승인 → 재검증을 거친 뒤 단 하나의 실행 경로(CleanupExecutor)에서만 실행한다. 핵심 원칙: **Understand First, Clean Safely**.

## 구조 불변식 (리뷰 · `scripts/check.sh`에서 항상 지킨다)

1. **종료 경로는 하나** — `kill()`을 부르는 파일은 `SignalTerminator.swift` 하나. `SignalTerminator`는 `pid_t`가 아니라 `RevalidatedTarget`만 받는다. 외부 프로세스 실행(`Process`, `posix_spawn`)은 `PSFallback.swift`에서만. SwiftLint custom rule로 강제.
2. **Rule은 판단만** — 도구별 코드는 "무엇인지 / 쓰는 중인지 / 어떻게 끄는지"를 값으로 반환할 뿐, 직접 종료 · 삭제하지 않는다.
3. **안전 정책은 타입으로 강제** — `SafeCandidate`는 `SafetyValidator.swift`, `RevalidatedTarget`은 `CleanupExecutor.swift`에서만 생성 (`fileprivate init`). Unknown · Protected · Active는 정리 경로에 들어갈 방법이 없다.
4. **Core는 순수 로직** — 시스템 호출 · UI · 시계에 직접 의존하지 않는다 (포트 주입). `DispatchSource`도 System에 둔다.
5. **내 프로세스만** — 현재 uid 소유 프로세스만. root · 다른 사용자 프로세스는 표시도 종료도 하지 않는다.

## 핵심 흐름

```txt
Sample → Identify → Assess → Present → Approve → Revalidate → Act → Measure → Record
```

| 단계 | 담당 |
| --- | --- |
| Sample (기본 30초) | Engine · LibprocSource |
| Identify (도구 · 역할 · 버전) | RuleRegistry · ToolRule.identify |
| Assess (활동 이력 + 근거) | ActivityTracker · SafetyValidator |
| Present / Approve | AppStore → UI (Gradle·Kotlin은 opt-in 자동, 2026-12-03부터) |
| Revalidate (실행 직전) | CleanupExecutor |
| Act (SIGTERM, 종료 감시) | CleanupExecutor · SignalTerminator |
| Measure (10초 뒤 재측정) | CleanupExecutor |
| Record (History, 재생성 감지) | HistoryStore |

UI는 프로세스 식별자만 넘긴다. Engine이 자기 상태에서 `SafeCandidate`를 다시 찾는다. 외부 통신은 주 1회 GitHub Releases API 조회 하나뿐.

## 기술 스택

외부 의존성 0개, 서버 0대.

| 영역 | 선택 |
| --- | --- |
| UI | SwiftUI `MenuBarExtra`(window 스타일) + `Window` 씬 1개. 설정은 메인 창의 탭 (`Settings` 씬 안 씀) |
| 엔진 | 앱 프로세스 안의 Swift `actor` 1개 (helper · XPC 없음) |
| 시스템 접근 | `Darwin`의 libproc, sysctl 직접 호출. `ps` 파싱은 폴백 |
| 저장 | `UserDefaults` + `history.jsonl` + `cache-sizes.json` (캐시 ID·크기만, 12시간 간격 30일) |
| 테스트 | Swift Testing + JSON fixture |
| 품질 | SwiftLint custom rule |

## 개발 환경 · 버전 고정

| 항목 | 값 |
| --- | --- |
| Xcode | 27.3 (27C47), `.xcode-version` |
| Swift 컴파일러 / 언어 모드 | 6.4 / 6 |
| 배포 대상 | macOS 15.0, arm64 전용 |
| `Package.swift` | `swift-tools-version: 6.2`, `.macOS(.v15)`. Swift 6.3 · 6.4 전용 문법은 쓰지 않는다 |
| UnswapKit 동시성 | 기본 격리 지정 안 함 (`.defaultIsolation(MainActor.self)` 금지) |
| App 타깃 | Default Actor Isolation = MainActor, Approachable Concurrency 켬 |
| 경고 | `scripts/check.sh`와 릴리스 빌드에서 오류 (`-warnings-as-errors`) |
| SwiftLint | `.swiftlint-version` (0.65.1), `scripts/install-swiftlint.sh`로 SHA-256 확인 설치 |
| 러너 | release = `xcode-27` (`.xcode-version`의 Xcode 선택). 빌드 · 테스트 · lint는 로컬 `scripts/check.sh` |
| fixture 대상 도구 | JDK 21/17, Gradle 8.x 마지막 + 9.x, Kotlin 2.x, Node 24/22, Python 3.x |

## 모듈 · 폴더

```txt
App/                         SwiftUI 앱 타깃 (6주차~)
Packages/UnswapKit/
  Sources/UnswapCore/        순수 로직, Darwin 호출 없음
    Models/ Ports/ Rules/ Tracking/ Fixtures/ Safety/ Engine.swift
  Sources/UnswapSystem/      부수효과
    Probe/  (LibprocSource, ProcArgs, SocketInspector, MachTime, MemoryReader, PSFallback)
    SignalTerminator.swift   kill()을 부르는 유일한 파일 (5주차)
    Storage/                 JSONLHistoryStore, SettingsStore
  Sources/unswap-cli/
  Tests/UnswapCoreTests/     Rule · Tracker · 불변식 테스트 + Fixtures/
  Tests/UnswapSystemTests/   프로브 테스트 + Captures/ (실측 캡처)
docs/                        이 문서들
```

의존 규칙:

- App → UnswapKit 한 방향. Kit은 SwiftUI/AppKit을 import하지 않는다.
- Core는 포트 프로토콜에만 의존. 실제 구현은 App과 CLI에서 주입.
- **앱과 CLI는 같은 설정을 읽는다**: `SettingsStore`는 항상 `UserDefaults(suiteName: 앱 번들 ID)`.
- **fixture는 개인 · 샘플 프로젝트로만** 만든다. `--raw` 캡처는 저장소에 넣기 전에 직접 읽는다.

## 데이터 모델 요점

- `ProcessIdentity` = pid + `startMicros`(정수 µs). PID 재사용 방지, 재검증 · History 키. `Date` 금지.
- `ProcessSnapshot`: 스캔 1회의 불변 값. argv는 후보에만 1회, 환경변수 제외. CPU 시간은 mach tick → ns 변환 완료.
- **[Gate 0]** `ProcessSnapshot.inboundConnections`: 자기 LISTEN 포트로 들어온 ESTABLISHED 수. 데몬의 클라이언트 연결 근거는 이 값이다. `establishedConnections` 총수는 활동 근거로 쓰지 않는다.
- `Evidence` = 코드 + `pointsToIdle` + 숫자. Core는 문장을 만들지 않는다 (앱은 String Catalog, CLI는 영어).

## 판정 모델

안전(지금 종료해도 되는가)과 가치(묵은 정도)는 다른 질문이다. 60분 기준은 배지 · 패널 원클릭 · 자동 정리에만 적용한다.

| 상태 | 조건 | 할 수 있는 것 |
| --- | --- | --- |
| Unknown | 어떤 Rule에도 안 걸림 | 표시만 |
| Protected | 보호 목록 | 없음 |
| Active | 활동 근거가 하나라도 있음 | 없음 |
| Observing | 조용해진 지 90초 미만 | 없음 |
| Idle | 90초 이상 조용, 유휴 기준 미만 | 상세 화면에서 수동 정리 (확인 1회) |
| Safe to Clean | 유휴 기준(기본 60분) 이상 | 패널 원클릭, 배지, opt-in 자동 정리(Gradle·Kotlin) |

- Safe to Clean · 자동 정리는 정리 지원 Rule(Gradle, Kotlin)에만. 탐지 전용 중 고아 MCP 서버와 실측한 고아 개발 서버는 수동 정리만 지원하며 그 외는 Idle까지만.
- 미지원 버전 · 버전 추출 실패 → 정리 비활성, Idle까지만.

## 샘플링 · 유휴 추적 값

| 항목 | 값 | 상태 |
| --- | --- | --- |
| 스캔 주기 | 30초, 패널이 보일 때 3초 | 확정 |
| 조용한 구간 | 90초 이상 + 샘플 3회 이상 | 잠정 |
| CPU 활동 기준선 | 평균 2%, 경과 시간으로 나눠 비교 | **[Gate 0] 확인** (유휴 0.2%, 빌드 28%+) |
| 디스크 I/O 기준선 | 분당 2MB | 잠정 |
| 유휴 기준 | 60분 (설정 15분~3시간) | 확정 |
| 깨어난 직후 보류 | 5분 | 확정 |
| 재검증 최소 측정 구간 | 3초. 직전 스캔 뒤 더 짧으면 기다렸다가 잰다 | 확정 (2026-12-19) |
| 종료 대기 · 재측정 | Gradle 10초 · Kotlin 및 고아 수동 정리 5초 · 10초 뒤 | 잠정 |

- 유휴 시간 = `now − idleSince`. `idleSince`는 첫 관측, 마지막 활동, 마지막 깨어남 중 가장 늦은 시각이다. 관측하지 못한 시간은 유휴로 치지 않는다. 잠자기에서 깨면 일시정지 재개처럼 유휴 시간이 0부터 다시 시작한다 (2026-12-19 변경).
- 잠자기 = `ContinuousClock`과 `SuspendingClock` 차이 5초 이상. 샘플 간격이 길어진 것만으로는 잠자기로 보지 않는다.
- 2분 넘게 벌어진 구간은 조용한 근거로 세지 않지만 활동 근거로는 쓴다 (App Nap 대비).
- 앱을 재시작하면 유휴 시간은 0부터 (baseline 저장은 v0.2).

## v0.1 Rule

| Rule | 지원 | 식별 | 고유 판단 |
| --- | --- | --- | --- |
| GradleRule | 정리 (8, 9) | argv `org.gradle.launcher.daemon.bootstrap.GradleDaemon`, 다음 토큰이 버전 | **[Gate 0]** inbound > 0 또는 worker 자식(Kotlin 데몬 제외)이면 Active. 자체 LISTEN과 outbound 연결은 기준선 |
| KotlinDaemonRule | 정리 (2.x) | argv `KotlinCompileDaemon`, 버전은 `kotlin-daemon-embeddable-<ver>.jar` | Gradle 데몬이 하나라도 Active면 Active. 자체 inbound · CPU도 본다. 정리 순서는 Gradle 다음 |
| MCPRule | 탐지 (고아는 수동 정리) | `npm exec` · `npx` · `uvx`로 뜬 패키지명 또는 직접 실행된 `node` 엔트리포인트에 `mcp` | 고아(PPID 1이고 launchd 서비스일 수 없음)면 표시. launchd가 직접 띄운 서비스도 PPID 1이라, 그룹 리더이면서 세션이 1 또는 자기 자신이면 서비스로 보고 제외한다. 고아이고 LISTEN 포트 · 들어오는 연결이 없으면 수동 정리 후보 (자동 정리는 안 함). SIGTERM이 자식에게도 전달되므로 띄운 프로세스도 모두 Rule에 맞고, 조용하고, 포트 · 들어오는 연결이 없고, 소켓을 읽을 수 있어야 한다 (64개 넘으면 거부). 목록에 올릴 때와 종료 직전 두 번 확인 |
| NodeRule | 탐지 (고아 개발 서버는 수동 정리) | `node` | LISTEN 포트가 있으면 서버, 들어오는 연결이 있으면 Active. 고아이고, 자신이 실측한 개발 서버(`DevServer`: Vite, `next dev`)이거나 그 서버를 띄운 패키지 매니저면 수동 정리 후보. 개발 서버와 그 소켓을 물려받은 자식만 LISTEN을 허용하고, Vite의 `esbuild` 자식은 예외로 둔다. 나머지 조건과 두 번 확인은 MCPRule과 같다 |
| PythonRule | 탐지 | `python`으로 시작 (대소문자 무시) | NodeRule과 같다. 실측한 개발 서버는 uvicorn, `http.server` |

- **누가 두고 갔나** (`LaunchMemory`, 2026-12-22): 실행한 앱이 살아 있을 때 이름을 메모리에만 기억하고, 그 앱이 사라진 뒤 launchd까지 래퍼(`npx`, `uv`, 셸 등)만 남으면 표시한다. 앱이 아직 실행 중이거나, 본 적이 없거나, 런타임 이름(`node`, `java` 등)뿐이면 표시하지 않는다. 표시 전용이며 판정 · 정리 후보에 쓰지 않는다.
- `java`라는 이름만 보고 종료하지 않는다.
- Built-in Rule은 Active / Idle / 빌드 중 fixture 필수. 지원 목록에는 fixture로 검증한 메이저 버전만 넣는다.
- Declarative Rule(v0.3, JSON)은 `.detectOnly` 고정, `cleanupPlan`은 항상 `nil`.

## Cleanup 실행 설계 (5주차)

```txt
SafeCandidate → Approved → Revalidated (PID + 시작 시각 · uid 일치, 보호 목록, 직전 샘플 이후 새 활동 없음)
  → Watching (종료 감시 먼저) → Signaled (SIGTERM, kill() 호출은 여기 한 곳)
  → Exited / TimedOut (Gradle 10초, Kotlin · 고아 수동 정리 5초, 강제 종료 없음) → Measured → Recorded
```

- SIGTERM 단일 경로. SIGKILL과 `gradle --stop` 같은 도구 CLI는 쓰지 않는다.
- 재검증 실패 → 그 항목만 `skipped(reason)`.
- 그룹 정리: Gradle 종료 → 재스캔 → Kotlin이 남아 있고 여전히 정리 가능할 때만 종료.
- pid ≤ 1 · 자기 자신 · 다른 uid는 무조건 거부.

## 실패 모드

| 상황 | 처리 |
| --- | --- |
| 스캔 중 프로세스 종료 (ESRCH) | 정상 흐름, 항목 제거 |
| 권한 없음 | 대상에서 제외 |
| argv 파싱 실패 | Unknown. java 프로세스면 Gradle 캐시 오너를 Unknown으로 보고 캐시 정리를 거부하고, Kotlin 데몬의 관련 도구 근거도 Active로 둔다 |
| 소켓 목록 읽기 실패 | "연결 없음"으로 보지 않는다. Gradle · Kotlin의 클라이언트 연결 근거가 Active가 되어 정리 보류 |
| 재검증할 후보의 기준선 없음 · 경과 시간 0 | 조용했다는 근거가 없으므로 Active로 보고 건너뛴다. 기준선은 API에서 필수 |
| 정리 기록 저장 · 읽기 실패 | 정리는 그대로 진행. 앱 기록 화면에 "저장하지 못함"(기록을 지울 때까지 유지) 또는 "읽지 못함", CLI는 stderr 경고. 해석되는 줄이 없는 파일은 비우지 않는다 |
| 미지원 버전 · 버전 추출 실패 | Idle(설명만), 정리 비활성 |
| 재검증 실패 | 정리 중단, `skipped` 기록 |
| SIGTERM 후 유예 시간(Gradle 10초, 기타 5초) 미종료 | TimedOut, 강제 종료 없음 |
| 정리 후 같은 시그니처 재생성 | `respawned` 기록. 최근 14일 안의 최근 정리 5회(일괄 정리는 1회로 셈) 중 80% 이상, 최소 3회가 되살아나면 안내하고 자동 정리에서 뺀다 (`RespawnPattern`). 수동 정리는 그대로 |
| 잠자기에서 깨어남 | 5분 Safe 보류 |
| 스캔 루프 오류 | 그 주기만 건너뜀, 3주기 이상 늦으면 "스캔 지연" |

## 개인정보

- 다른 프로세스의 환경변수는 읽지 않는다 (`KERN_PROCARGS2`는 argc만큼만 파싱하고 나머지는 즉시 폐기).
- `~/.npmrc`처럼 토큰이 있을 수 있는 설정 파일은 읽지 않는다.
- History에는 경로와 명령줄 인자를 기록하지 않는다. 도구, PID와 시작 시각, 결과(건너뛰면 이유 코드), 정리 전 메모리, 10초 뒤 회수량과 재생성 여부만 남긴다. 버전과 근거 코드는 남기지 않는다: 정리된 항목의 근거는 정의상 모두 유휴라 새 정보가 없다. 로그는 `os.Logger`, 경로 · 인자는 private.

## 진단 · fixture 포맷 (schema 1)

| 모드 | 명령 | argv |
| --- | --- | --- |
| 공유용 (기본) | `unswap-cli scan --json` | 없음, 실행 파일 이름만 |
| 로컬 fixture | `unswap-cli scan --json --raw` | 포함, 홈은 `~` |

필드를 더할 때는 schema를 올리지 않는다. 뜻을 바꾸거나 지울 때만 올린다.

```txt
unswap-cli scan [--json [--raw] [--all]] [--interval <sec>]
unswap-cli explain <pid> [--interval <sec>]
unswap-cli watch [--interval <sec>] [--count <n>] [--json]
unswap-cli clean <pid> [--dry-run] [--interval <sec>]
unswap-cli caches [--json]
unswap-cli caches clean <id> [--dry-run]
unswap-cli --help | -h | help | --version | -v
```
