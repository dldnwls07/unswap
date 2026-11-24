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
| SIGTERM 종료 시간, registry 잔여 | 5주차로 이월 |
| 유휴 30분 기준선, 90초 조용한 구간 | 미측정 (잠정값 유지) |
| 잠자기, App Nap 간격, Hardened Runtime | 2주차 셸 앱 실험 (사람이 직접) |
| 미서명 빌드 설치 대화상자, 로그인 항목 | 2주차 셸 앱 실험 (사람이 직접) |
