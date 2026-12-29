# Gate 0 실측 결과 (2026-11-24)

Notion 08 "Gate 0 실험 절차"와 02 "Gate 0에서 측정으로 확정할 값"의 실측 기록이다.
측정은 개인 Mac에서 `/tmp`의 일회용 샘플 프로젝트로만 했다.

## 환경

| 항목 | 값 |
| --- | --- |
| Mac | Apple Silicon (arm64), macOS 27.2.1 |
| 빌드 | Xcode 27.2, Swift 6.4.2 |
| 샘플 | Gradle 9.9.0, Kotlin JVM plugin 2.3.21, Homebrew OpenJDK 21 |
| 측정 도구 | `unswap-cli scan --json --raw` (2샘플, 기본 3초 간격), `ps`, `lsof`로 교차 확인 |

## 결과

### CPU · 메모리 (30초 유휴 vs 빌드 중)

| 데몬 | 유휴 CPU | 유휴 footprint | 빌드 중 최고 CPU | 빌드 중 최고 I/O |
| --- | ---: | ---: | ---: | ---: |
| Gradle | 0.195% | 738 MB | 28.6% | 19.5 MB/min |
| Kotlin | 0.073% | 359 MB | 269.6% | 172.5 MB/min |

- 잠정 CPU 기준선 **2%** 로 유휴와 빌드가 깔끔하게 갈린다 (유휴 최대의 약 10배, 빌드 최소의 1/14).
- `proc_pid_rusage` CPU 시간을 `mach_timebase_info`로 변환한 값이 `ps`와 표시 정밀도까지 일치했다.

### 소켓 — 기획과 다른 결과

| 상황 | Gradle inbound / outbound | Kotlin inbound / outbound |
| --- | --- | --- |
| 60초 유휴 | 0 / 18 | 0 / 0 |
| `./gradlew build` 중 | 1–2 / 18–21 | 0–3 / 0–1 |
| `./gradlew help` (3회 각각) | 1–2 / 21 | 3 / 1 |
| `./gradlew build -t` 대기 | 1 / 18 | 0 / 0 |

- inbound = ESTABLISHED 소켓 중 로컬 포트가 그 프로세스의 LISTEN 포트인 것 (클라이언트가 붙은 연결).
- **유휴 Gradle 데몬은 ESTABLISHED 18개를 유지한다** (원격 포트 443). 기획 02의 "ESTABLISHED 연결 = 활동 근거"는 Gradle에서 성립하지 않는다.
- **결정:** Gradle · Kotlin의 클라이언트 연결 근거는 `ProcessSnapshot.inboundConnections > 0`으로 판단한다. ESTABLISHED 총수는 표시만 한다.
- inbound는 보수적인 보류 신호다. Kotlin 콜백 연결이 클라이언트 없이 잠깐 남거나, `-t` 연속 빌드가 wrapper를 붙여 둔 채 기다리면 계속 Active로 남는다 (미탐 방향, 안전함).

### 프로세스 트리

- 빌드 중 Gradle 데몬의 직계 자식은 **Kotlin 데몬뿐**이었다. 별도 Gradle worker JVM은 보이지 않았다.
- **결정:** GradleRule의 "worker 자식" 근거에서 Kotlin 데몬은 제외한다. 그대로 두면 Kotlin 데몬이 살아 있는 동안 Gradle이 영원히 Active가 된다.

### 버전 추출

| 도구 | 위치 |
| --- | --- |
| Gradle | argv에서 `org.gradle.launcher.daemon.bootstrap.GradleDaemon` 바로 다음 토큰 (`9.9.0`) |
| Kotlin | classpath의 `kotlin-daemon-embeddable-<ver>.jar` · `kotlin-compiler-embeddable-<ver>.jar` (`-cp`와 `--daemon-compilerClasspath` 뒤 둘 다) |

### 종료

- `./gradlew --stop` 뒤 Gradle과 Kotlin 데몬 PID가 모두 종료됐다. Gradle 로그에 JVM 종료 시 registry 정리 스택 트레이스가 찍혔지만 stop은 성공했다.
- SIGTERM 직접 전송 실험(시나리오 9 · 10)은 CleanupExecutor(5주차)와 함께 한다.

### SDK 메모

- Swift SDK가 `SOCKINFO_TCP`를 정수로 가져오고 `PROC_PIDPATHINFO_MAXSIZE` 매크로를 빼먹는다. 프로브는 SDK 정의대로 `4 * MAXPATHLEN`을 쓴다.
- `KERN_PROCARGS2`의 exec path는 포인터 정렬로 패딩된다. 이 덕분에 빈 첫 인자를 환경변수 영역과 섞지 않고 보존할 수 있다.

## Gate 0 체크리스트 상태

| 항목 (02 · 08) | 상태 |
| --- | --- |
| 프로세스 조회 + PID/시작 시각 식별 | 완료 |
| Gradle/Kotlin 분류, argv 버전 추출 | 완료 |
| CPU · I/O · 소켓 측정, CPU 기준선 | 완료 (CPU 2% 확인, I/O 2MB/min 유지) |
| 리스닝 포트와 클라이언트 연결 구분 | 완료 (inbound 분리) |
| 빌드 중 Safe 판정 없음 | fixture 불변식 테스트로 고정, 실데몬은 빌드 중 `active` 확인 |
| SIGTERM 종료 시간, registry 잔여 | 완료. 2026-12-22 실데몬: 확인 클릭부터 종료까지 0.76초, registry에서 자기 주소 제거 (아래 실측) |
| 유휴 30분 기준선, 90초 조용한 구간 | 미측정 (잠정값 유지, 사람 실사용 체감 검증 남음) |
| 1시간 App Nap 간격, 화면 켜짐·꺼짐 | 완료. 2026-12-22 메인 창을 닫고 1시간: 간격 중앙값 31초, p95 32초, 최대 33초 (60초 이내 100%), 타이머 변경 불필요 |
| Hardened Runtime의 libproc 조회, SIGTERM | 완료. 2026-12-22 `flags=adhoc,runtime` Release 빌드로 실제 Gradle · Kotlin 데몬 조회와 SIGTERM 정리 성공 |
| 미서명 빌드 설치 대화상자, 로그인 항목 | Safari 다운로드 차단과 터미널 다운로드 실행 확인. 로그인 항목 교체 검증 완료 (차단 직후 UI 문구는 사람 확인 남음) |

## 2주차 셸 앱 중간 실측

- Safari로 받은 빌드 1은 격리 속성이 붙었고 첫 실행에서 Gatekeeper가 차단했다. 대화상자의 정확한 문구와 차단 직후 '그래도 열기' 노출은 미확인이다.
- GitHub에서 같은 ZIP을 터미널로 내려받아 SHA-256과 앱 서명을 확인했다. 격리 속성이 없었고 경고 없이 실행됐다.
- 실제 빌드 1을 같은 임시 경로에서 빌드 2로 바꾼 뒤 로그인 항목은 하나였고 UUID와 활성 상태가 유지됐다. 별도의 ad-hoc Hardened Runtime 진단 번들로 `/Applications`에서도 등록, 교체 후 활성 상태 유지, 중복 없음, 제거 후 미등록을 확인했다.
- 패널 열림·닫힘과 실험 창 표시는 로그에서 확인했다. 다른 앱 앞에 창이 오는지는 미확인이다. 타이머는 시스템 잠자기를 포함한 시간과 제외한 시간을 함께 기록한다.
- 별도의 ad-hoc Hardened Runtime 진단 번들에서 동일 UID의 일회용 프로세스를 `libproc`으로 조회하고 SIGTERM 종료(상태 143)를 확인했다. 시작 시각이 1µs 다르면 종료가 거부됐다. Gradle/Kotlin 종료와 registry 검증은 CleanupExecutor 실험에서 한다.

## v0.1 실기기 점검 기록 (2026-11-25)

- **Unswap.app 실행 번들 확인**: Xcode 27.2 Debug 빌드(`arm64`, `flags=0x10002(adhoc,runtime)`, `Runtime Version=27.2.0`, `LSUIElement = 1`)를 실제 실행해 메뉴 막대/대시보드 창 동시 기동을 확인했다 (실측 RSS 약 84 MiB).
- **CLI 및 폴백 프로브 확인**: `unswap-cli watch --interval 0.2 --count 1 --json`, `unswap-cli caches --json`, `unswap-cli clean 1 --dry-run`(PID 1 안전 거부)과 `PSFallback`의 현재 UID 제한 실행을 확인했다.
- **남은 사람 확인 항목**: 장시간(30분 유휴/잠자기/App Nap) 실사용 체감 검증과 브라우저 다운로드 직후 Gatekeeper '확인 없이 열기' UI 문구 확인만 사람 검증으로 남아 있다.

## v0.1 실데몬 정리 흐름 (2026-12-22)

`/tmp`의 합성 프로젝트(`settings.gradle.kts`만 있음)에서 Gradle 9.9.0 데몬(JDK 21)을 띄우고, 설치된 Release 빌드로 탐지부터 기록까지 한 번에 돌렸다. 유휴 기준은 측정 동안만 15분으로 낮췄다.

- **탐지 · 판정**: `gradle (daemon)`, 버전 9.9.0 정리 지원. 근거 5개 모두 조용함. 관찰 중 → 유휴 → 시작 16분 37초 뒤 정리 가능 (기준 15분 + 첫 관측 지연과 90초 조용한 구간).
- **정리**: 인스펙터 2단계 확인 → SIGTERM. 확인 클릭부터 프로세스 종료까지 0.76초 (클릭 왕복 포함), 강제 종료 없음. 데몬 로그는 "terminated in response to a user interrupt".
- **registry**: 데몬이 종료하면서 자기 주소를 지웠다 (`~/.gradle/daemon/9.9.0/registry.bin` 421 → 9바이트). 다음 `gradle help`는 새 데몬으로 2초에 정상 실행됐다.
- **기록**: `exited`, 10초 뒤 재측정, `respawned: false`, 회수 525.6MB.
- **Kotlin 데몬 (Kotlin Gradle Plugin 2.2.21)**: `kotlin-daemon` 2.2.21로 인식, 정리 지원. 실제 `compileKotlin` 빌드가 시작된 같은 샘플에서 Gradle과 Kotlin 데몬이 함께 `active`로 바뀌었다 (Gradle이 활동하면 Kotlin도 Active 규칙). Gradle 데몬을 앱에서 정리하면(0.69초) Kotlin 데몬은 약 20초 안에 스스로 종료했다.
- **가장 작은 빌드 (`gradle help`)**: 데워진 데몬에서 약 32ms (데몬 로그 기준). CPU 증가분이 기준선(2%)에 못 미치고 클라이언트 연결도 샘플 사이에 열렸다 닫혀 Active로 잡히지 않았다. 유휴 시간이 리셋되지 않지만 안전 문제는 아니다: 빌드 사이 정리는 다음 빌드만 늦추고(새 데몬 2초), 실제 컴파일 빌드는 같은 샘플에서 Active로 잡혔다.
- **App Nap (메인 창 닫음, 1시간)**: 앱의 누적 CPU 시간을 1초마다 `ps`로 읽고, 증가 시점 사이 간격을 스캔 간격으로 봤다 (앱 코드 수정 없음). 121개 간격 중앙값 31초, p95 32초, 최대 33초. 60초 이내 100%라 02 페이지 규칙대로 타이머를 그대로 둔다. 같은 1시간 앱 CPU 사용 5.4초 (평균 0.15%).
- **누수 측정 주의**: 접근성 클라이언트(VoiceOver, UI 자동화 도구)가 툴바를 읽으면 AppKit 내부(`NSToolbarItemViewer accessibilityCustomActions`)에서 `NSAccessibilityCustomAction`이 해제되지 않는다. 툴바 화면에서 트리를 5회 읽으면 약 50개 늘고, 읽지 않으면 늘지 않는다. 앱 코드가 아니며 `allowsUserCustomization = false`로도 사라지지 않았다. 누수 예산은 접근성 클라이언트가 없는 상태에서 잰다 (0건).

## 고아 개발 서버 실측 (2026-12-29)

macOS 27.3, Node 26.8.2, Python 3.14.7. 일회용 샘플 프로젝트를 `npm run dev`로 띄우고 띄운 셸을 끝내 PPID 1로 만든 뒤, 45초 창으로 쟀다.

| 서버 | 프로세스 트리 | 유휴 CPU 최대 | 디스크 | 트리 메모리 |
| --- | --- | ---: | ---: | ---: |
| Vite 8.4.6 | npm → vite | 0.38% | 0 | 84 MB |
| Vite 6.4.6 | npm → vite → esbuild | 0.38% | 0 | 82 MB |
| Next.js 16.5.3 | npm → next dev → next-server | 0.27% | 0 | 424 MB |
| uvicorn | python | 0.12% | 0 | 22 MB |
| uvicorn `--reload` | python → resource_tracker, 워커(같은 포트를 물려받음) | 0.13% | 0 | 55 MB |
| `http.server` | python | 0.01% | 0 | 16 MB |

- 기존 CPU 2% · 디스크 2MB/min 기준을 그대로 쓴다.
- 루트에 SIGTERM을 한 번 보내면 여섯 경우 모두 3초 안에 트리 전체가 끝났다.
- **PPID 1은 고아의 증거가 아니다.** LaunchAgent로 띄운 서버도 PPID 1이다. 이 Mac에서 launchd가 띄운 721개는 모두 프로세스 그룹 리더이면서 세션 ID가 1(329개) 또는 자기 PID(392개)였다. 비대화형 셸에서 고아가 된 서버는 리더가 아니고, 터미널 작업(`&` 뒤 `disown`)은 리더지만 세션이 셸의 PID다. 새 세션으로 분리한 서버(`setsid`)와, launchd 세션의 GUI 앱이 별도 그룹으로 띄운 서버는 서비스와 구분되지 않아 후보에서 뺀다 (미탐 방향, 안전함).
- `next start`도 자식 이름이 `next-server`라, 부모가 `next dev`일 때만 개발 서버로 본다. uvicorn은 개발용과 상시용을 argv로 구분할 수 없어 확인 버튼에 맡긴다.
