# Unswap v0.6.2 Explainer Video — Master Storyboard & Direction Spec

- **Format**: `1920×1080` (`16:9`), `30 fps`, **`76.0s` (`2280 frames`)**
- **Style**: Pure faceless motion graphics (no talking-head PiP, centered expanded stage)
- **Visual Language**: Pitch-black `#000000` canvas with live-animated white halftone dot-matrix wave, alternating dark (`#0E0E10`/`#131315`) and light (`#FFFFFF`/`#F3F3F1`) rounded cards (`16–26px` radii), emerald/slate radial-glow showcase frames, Bezier spline flow diagrams, 3-beat cursor→ripple→`2px` focus highlights, centered single-line bold white bottom captions inside `rgba(0,0,0,0.78)` pill.
- **Calm Design Rule**: Damped ease-out (`0.4–0.6s`, `cubic-bezier(0.16, 1, 0.3, 1)`), zero bouncy cartoon springs, zero blinking alarms, zero invented metrics. Numbers use monospaced digits (`D2Coding` / `SF Mono`).
- **Fonts (verified installed)**:
  - Sans: `-apple-system, "SF Pro Display", "Apple SD Gothic Neo", sans-serif`
  - Mono: `"D2Coding", "SF Mono", "Menlo", monospace`
- **Source of Truth**:
  - Tokens: [`src/design/theme.ts`](src/design/theme.ts)
  - Timing, Captions & SFX: [`src/config/timeline.ts`](src/config/timeline.ts)

---

## Global Architecture & Transition Math

Uses Remotion `TransitionSeries` with `TRANSITION_FRAMES = 12` (`0.40s` calm cross-dissolve / subtle directional settle):

```text
sum(durationInFrames) - (5 × 12) = 2340 - 60 = 2280 frames (76.00s)
```

| # | Component | ID | Global Start | Seq Duration | Clean Window | Overlap Out | Primary Visual |
| --- | --- | --- | ---: | ---: | --- | --- | --- |
| `01` | `Scene01Hook` | `hook` | `0` | `342` | `0..330` (`11.0s`) | `330..342` | Stacked dark daemon cards + 3D perspective card fan |
| `02` | `Scene02MeetUnswap` | `meet-unswap` | `330` | `342` | `342..660` (`10.6s`) | `660..672` | Hero squircle icon + `dashboard-ko.png` emerald showcase |
| `03` | `Scene03ProcessGuardian` | `process-guardian` | `660` | `462` | `672..1110` (`14.6s`) | `1110..1122` | `processes-ko.png` zoom/callouts + `memory-ko.png` breakdown |
| `04` | `Scene04SafetyPipeline` | `safety-pipeline` | `1110` | `402` | `1122..1500` (`12.6s`) | `1500..1512` | Light/dark Bezier spline 5-step safety diagram |
| `05` | `Scene05CachesAndMemory` | `caches-and-memory` | `1500` | `402` | `1512..1890` (`12.6s`) | `1890..1902` | `caches-ko.png` callouts + 40-root allowlist & exclusions |
| `06` | `Scene06CliAndOutro` | `cli-and-outro` | `1890` | `390` | `1902..2280` (`12.6s`) | — | `unswap-cli` terminal + Claude plugin flow + Hero outro |

**Safe Area Reserve**:
- Horizontal margins: `96px` left/right (`1728px` active width).
- Top margin: `64px`.
- Bottom reserve: `126px` (centered caption pill sits at `bottom: 58px`, single-line `34px` bold white, max 21 chars).
- Screenshot sharpness rule: All UI screenshots are **1× `870×774` RGBA**. Display near `0.85×–1.05×` inside showcase frames and cap zoom at **`≤ 1.48×`**. Use crisp rebuilt vector callout cards/badges floating beside zoomed regions instead of heavy pixel upscaling.

---

## Verified Normalized Callout Bounding Boxes (`0..1` of `870×774`)

Measured directly from the PNG files in `docs/images/`. Multiply by rendered image `(w, h)` inside `MacWindowFrame`.

### `dashboard-ko.png` (`870×774`)

| Target Region | px `(x, y, w, h)` | Norm `(x, y, w, h)` | Center `(cx, cy)` | Tone |
| --- | --- | --- | --- | --- |
| Sidebar active (`대시보드`) | `(10, 52, 210, 32)` | `(0.011, 0.067, 0.241, 0.041)` | `(0.132, 0.088)` | `protected` |
| Hero MacBook header (`M5 Pro`) | `(340, 100, 390, 120)` | `(0.391, 0.129, 0.448, 0.155)` | `(0.615, 0.207)` | `neutral` |
| `Unswap 상태` full card | `(248, 257, 604, 189)` | `(0.285, 0.332, 0.694, 0.244)` | `(0.632, 0.454)` | `safe` |
| `메모리 여유 공간` row + 4-color bar | `(252, 260, 598, 56)` | `(0.290, 0.336, 0.687, 0.072)` | `(0.633, 0.372)` | `safe` |
| 4-color memory bar only | `(606, 286, 215, 10)` | `(0.697, 0.370, 0.247, 0.013)` | `(0.820, 0.376)` | `safe` |
| `SidebarFooterBar` glass capsule | `(12, 726, 206, 39)` | `(0.014, 0.938, 0.237, 0.050)` | `(0.132, 0.963)` | `neutral` |

### `processes-ko.png` (`870×774`)

| Target Region | px `(x, y, w, h)` | Norm `(x, y, w, h)` | Center `(cx, cy)` | Tone |
| --- | --- | --- | --- | --- |
| `Gradle 8.10` selected row | `(238, 62, 314, 42)` | `(0.274, 0.080, 0.361, 0.054)` | `(0.454, 0.107)` | `caution` |
| `Cursor가 남김` rows (`github-mcp` + `postgres-mcp`) | `(238, 257, 314, 77)` | `(0.274, 0.332, 0.361, 0.099)` | `(0.454, 0.382)` | `caution` |
| `browser-use` (`claude`) rows | `(238, 336, 314, 78)` | `(0.274, 0.434, 0.361, 0.101)` | `(0.454, 0.484)` | `neutral` |
| Amber `VerdictCallout` (`관찰 중`) | `(574, 100, 280, 54)` | `(0.660, 0.129, 0.322, 0.070)` | `(0.821, 0.164)` | `caution` |
| `판정 근거` (5 checkmarks) | `(570, 366, 284, 118)` | `(0.655, 0.473, 0.326, 0.152)` | `(0.818, 0.549)` | `safe` |
| `이 도구 보호` button | `(572, 683, 92, 27)` | `(0.657, 0.882, 0.106, 0.035)` | `(0.710, 0.900)` | `protected` |
| `자주 다시 실행됨` respawn warning | `(570, 715, 284, 47)` | `(0.655, 0.924, 0.326, 0.061)` | `(0.818, 0.954)` | `caution` |

### `caches-ko.png` (`870×774`)

| Target Region | px `(x, y, w, h)` | Norm `(x, y, w, h)` | Center `(cx, cy)` | Tone |
| --- | --- | --- | --- | --- |
| Header `안전 항목 정리 (4)` button | `(442, 16, 137, 36)` | `(0.508, 0.021, 0.157, 0.047)` | `(0.587, 0.044)` | `safe` |
| Summary `1.47GB 삭제 안전 · 1개 차단됨` | `(242, 62, 290, 44)` | `(0.278, 0.080, 0.333, 0.057)` | `(0.445, 0.109)` | `safe` |
| `Xcode DerivedData` selected row | `(238, 122, 314, 68)` | `(0.274, 0.158, 0.361, 0.088)` | `(0.454, 0.202)` | `safe` |
| `Gradle Wrapper 배포판` blocked row | `(238, 316, 314, 66)` | `(0.274, 0.408, 0.361, 0.085)` | `(0.454, 0.451)` | `critical` |
| Red `삭제 차단됨` badge | `(260, 344, 120, 16)` | `(0.299, 0.444, 0.138, 0.021)` | `(0.368, 0.455)` | `critical` |
| Green `VerdictCallout` + 24h warning | `(574, 122, 280, 104)` | `(0.660, 0.158, 0.322, 0.134)` | `(0.821, 0.225)` | `safe` |
| `휴지통 복구` inspector section | `(574, 412, 280, 52)` | `(0.660, 0.532, 0.322, 0.067)` | `(0.821, 0.566)` | `safe` |
| `안전 확인` (4 checkmarks) | `(574, 492, 280, 94)` | `(0.660, 0.636, 0.322, 0.121)` | `(0.821, 0.696)` | `safe` |
| `휴지통으로 이동` button | `(584, 730, 110, 30)` | `(0.671, 0.943, 0.126, 0.039)` | `(0.734, 0.963)` | `safe` |

### `memory-ko.png` (`870×774`)

| Target Region | px `(x, y, w, h)` | Norm `(x, y, w, h)` | Center `(cx, cy)` | Tone |
| --- | --- | --- | --- | --- |
| Top memory card + sparkline | `(248, 72, 604, 321)` | `(0.285, 0.093, 0.694, 0.415)` | `(0.632, 0.300)` | `safe` |
| `여유 · 압력 25%` badge | `(748, 84, 92, 22)` | `(0.860, 0.109, 0.106, 0.028)` | `(0.913, 0.123)` | `safe` |
| Sparkline `최근 15분` plot | `(258, 146, 584, 104)` | `(0.297, 0.189, 0.671, 0.134)` | `(0.632, 0.256)` | `safe` |
| 4-color legend + `스왑 사용량 0KB` | `(258, 286, 584, 98)` | `(0.297, 0.370, 0.671, 0.127)` | `(0.632, 0.433)` | `neutral` |
| `메모리를 쓰는 개발 프로세스` card | `(248, 451, 604, 145)` | `(0.285, 0.583, 0.694, 0.187)` | `(0.632, 0.676)` | `caution` |
| `앱이 남긴 프로세스` (`Cursor`) row | `(248, 678, 604, 36)` | `(0.285, 0.876, 0.694, 0.047)` | `(0.632, 0.899)` | `caution` |

---

## Scene-by-Scene Shot List

### Scene 01 — `Scene01Hook` (`0..342`, clean `0..330` / `0.0–11.0s`)
**Goal**: Immediate visceral developer problem hook using stacked dark monospace process cards + shallow depth blur (mirroring reference `01-intro-hook.jpg`) transitioning into a concave **3D perspective 3-card fan** (mirroring `tr-ch1-22_5.jpg`) previewing Unswap's three views.

- **Beat 1A (`0..186` local `0..186`) — Forgotten Daemons Stack**
  - `0..60`: `ChapterMarker` pops briefly (`01` / `사라진 여유 메모리`) left-of-center (`pop @8`, holds `44f`, fades out).
  - Background: live halftone dot-matrix wave with subtle vignette.
  - Center stage: 3 staggered dark `MotionCard` (`#0E0E10`, `1px` `rgba(255,255,255,0.12)` border) drifting softly into depth stack (`blur(3px)` on rear cards, sharp front card):
    - Card 1 (`f24`, `tick @24`): `GradleDaemon · 8.10` — `PID 18627` · `401.4MB` · amber dot `관찰 중` · snippet `java -Xmx2g org.gradle.launcher.daemon.bootstrap`
    - Card 2 (`f48`, `tick @48`): `KotlinCompileDaemon · 2.x` — `idle 47m` · amber pill `project closed` (no fabricated PID/MB beyond illustrative label — keep exact screenshot facts: `Gradle 8.10 · 401.4MB`, `MCP · 693.6MB`, `Python · 118.5MB` from `memory-ko.png`!)
      - **Corrected grounded cards**:
        - Card 1 (`f24`): `Gradle 8.10` · `PID 18627` · `401.4MB` · `sample-app`
        - Card 2 (`f48`): `MCP 서버 (12개 프로세스)` · `693.6MB` · `github-mcp · postgres-mcp` (`Cursor가 남김`)
        - Card 3 (`f72`): `Python (2개 프로세스)` · `118.5MB` · `browser-use · claude`
  - Top header kicker: `1.19GB` developer processes (from `memory-ko.png`: *"사용 중인 12.86GB 가운데 1.19GB를 차지합니다"* — real verified number!). Monospace muted subtitle: `프로젝트 창을 닫은 뒤에도 남아 있는 백그라운드 프로세스`.
- **Beat 1B (`186..330`) — 3D Perspective Card Fan Preview**
  - `whoosh @188`: Daemon stack softens/scales out; 3 crisp rounded preview cards glide into a concave Y-axis fan (`rotateY(+16deg)`, `0deg`, `rotateY(-16deg)`, `perspective(1400px)`) with gentle horizontal drift:
    - Left: `processes-ko.png` (`개발 프로세스`)
    - Center (front, largest, subtle emerald rim): `dashboard-ko.png` (`대시보드`)
    - Right: `caches-ko.png` (`캐시`)
- **Captions**:
  - `12..96`: `프로젝트 닫아도 남는 프로세스들`
  - `102..198`: `Gradle, MCP 백그라운드 데몬`
  - `204..318`: `조용히 메모리를 점유하고 있습니다`

---

### Scene 02 — `Scene02MeetUnswap` (`330..672`, local `0..342`, clean `342..660`)
**Goal**: Iconic brand reveal using `unswap-icon.png` (`1024×1024`, squircle `borderRadius: 22.37%`) flowing into a deep emerald radial-glow `ShowcaseCard` displaying `dashboard-ko.png` (mirroring reference `05-ch2-setup-ui.jpg`).

- **Beat 2A (`local 0..142`, global `330..472`) — Hero Icon & Tagline**
  - `ChapterMarker` (`02` / `Unswap v0.6.2`, `pop @344`).
  - Centered `240×240px` `unswap-icon.png` squircle with subtle emerald halo (`rgba(102,217,143,0.22)`), scale `0.90 → 1.00`, `chime @368`.
  - `KineticText` headline: `Unswap` + mono badge `v0.6.2` (`#66D98F` pill).
  - Subtitle: `지금 쓰고 있는 맥의 메모리 여유 공간을 되찾으세요`
  - Subtle chip row: `macOS 15+` · `Apple Silicon` · `Menu Bar App`
- **Beat 2B (`local 142..330`, global `472..660`) — Dashboard Emerald Showcase**
  - `whoosh @472`: Hero icon shrinks smoothly into top-left header chip inside `ShowcaseCard` (`variant="emerald"`, breadcrumb pill `Unswap v0.6.2 > 대시보드`).
  - `dashboard-ko.png` sits sharp inside `MacWindowFrame` (`~820px` wide, `~0.94×` native scale — crisp 1:1 legibility!).
  - `click @552`: `CalloutOverlay` runs 3-beat choreography targeting **`메모리 여유 공간` row + 4-color bar** (`norm: 0.290, 0.336, 0.687, 0.072`, tone `safe` `#66D98F`) + floating label pill `여유 10.9GB / 24GB · 스왑 0KB`.
  - Secondary subtle highlight pulse on `SidebarFooterBar` glass capsule (`0.014, 0.938, 0.237, 0.050`) labeled `Liquid Glass 제어 바`.
- **Captions**:
  - `350..438`: `Unswap v0.6.2을 소개합니다`
  - `446..548`: `지금 맥의 여유 공간을 되찾으세요`
  - `556..650`: `Apple Silicon 메뉴바 앱`

---

### Scene 03 — `Scene03ProcessGuardian` (`660..1122`, local `0..462`, clean `672..1110`)
**Goal**: Prove "Reason-first" Process Guardian using `processes-ko.png` (3 distinct spotlight beats) followed by `memory-ko.png` breakdown. Keep zoom `≤1.38×` and pair zoomed focus with crisp side vector callout cards so text stays razor-sharp!

- **Layout**: Asymmetric two-column inside `#000000` dot-matrix stage:
  - Left/Center (`~64%`): `ShowcaseCard` (`emerald` → `slate`) housing `MacWindowFrame` (`processes-ko.png` then `memory-ko.png`).
  - Right (`~34%`): Crisp alternating dark/light vector inspector summary card updating cleanly per beat!
- **Beat 3A (`local 0..146`, global `660..806`) — `Gradle 8.10` + 5-check `판정 근거`**
  - `ChapterMarker` (`03` / `근거부터 보여주는 프로세스 가디언`, `pop @674`).
  - `click @722`: Focus ring (`caution #FAB852`) on `Gradle 8.10` row (`0.274, 0.080, 0.361, 0.054`) + secondary `safe #66D98F` ring on `판정 근거` 5 checkmarks (`0.655, 0.473, 0.326, 0.152`). Gentle pan/zoom `1.22×` toward `(0.63, 0.36)`.
  - Side vector card (**5가지 판정 근거**):
    1. `✓ CPU 활동이 기준보다 낮음`
    2. `✓ 디스크 활동이 기준보다 낮음`
    3. `✓ 연결된 클라이언트 없음`
    4. `✓ 활성 빌드 작업 없음`
    5. `✓ 수신 대기 포트 없음`
    - Note: `90초 안정 관찰 · 기본 대기 임계 60분`
- **Beat 3B (`local 146..248`, global `806..908`) — Left-Behind Tracking (`Cursor가 남김`)**
  - `click @816`: Focus ring (`caution #FAB852`) glides to `Cursor가 남김` rows (`0.274, 0.332, 0.361, 0.099` — `github-mcp` & `postgres-mcp`, `69.5MB` each). Pan `1.26×` toward `(0.45, 0.38)`.
  - Side vector card (**실행 앱 추적 · v0.6.0+**): `Cursor가 남김` · `github-mcp 69.5MB` · `postgres-mcp 69.5MB` · `메모리 내 표시 전용 · 탐지 전용` (orphaned MCP manual confirm-only).
- **Beat 3C (`local 248..336`, global `908..996`) — Respawn Pattern Warning**
  - `tick @916`: Focus ring (`caution #FAB852`) glides to `자주 다시 실행됨` (`0.655, 0.924, 0.326, 0.061`). Pan `1.34×` toward `(0.80, 0.85)`.
  - Side vector card (**자주 다시 실행됨**): `최근 정리 5번 중 4번 10초 내 재실행` · `기준: ≥80% (14일, 5회 중 3회 이상)` → `자동 정리 건너뜀 · 수동 유지`.
- **Beat 3D (`local 336..450`, global `996..1110`) — `memory-ko.png` Breakdown**
  - `whoosh @1004`: Smooth cross-fade to `memory-ko.png` (`1.0×` framing with gentle `1.12×` push toward `(0.62, 0.62)`).
  - Highlights on `메모리를 쓰는 개발 프로세스` (`0.285, 0.583, 0.694, 0.187`) & `앱이 남긴 프로세스` (`0.285, 0.876, 0.694, 0.047`).
  - Side card renders the exact 4-color `MemoryPalette` stacked legend (`앱 7.17GB` `#5CCCF0`, `와이어드 3.28GB` `#FAA847`, `압축 2.4GB` `#C28AF5`, `여유 11.14GB` `#7A7A7A`, `스왑 0KB`) + `압력 25%` circle glyph (`#78E3A6`).
- **Captions**:
  - `680..776`: `정리 전 5가지 근거부터 보여줍니다`
  - `784..882`: `Cursor가 남긴 프로세스도 추적하죠`
  - `890..994`: `자주 다시 뜨면 자동 정리를 멈춥니다`
  - `1002..1100`: `메모리 내역도 한눈에 확인하세요`

---

### Scene 04 — `Scene04SafetyPipeline` (`1110..1512`, local `0..402`, clean `1122..1500`)
**Goal**: Signature architectural contrast beat — bright **light-surface (`#FFFFFF`) diagram card** floating over `#000000` dot matrix (mirroring reference `08-ch5-swarm-diagram.jpg` & `04-ch1-compare.jpg`), drawing animated cubic **Bezier `SplineConnector` curves** through the 5-step safety pipeline plus a **detached dashed exception branch** showing `SIGKILL` / `Unknown` rejected!

- **Beat 4A (`local 0..248`, global `1110..1358`) — 5-Step Pipeline Node Graph**
  - `ChapterMarker` (`04` / `5단계 안전 파이프라인`, `pop @1124`).
  - Crisp white card (`#FFFFFF`, `borderRadius: 24px`, header bar `Unswap Safety Pipeline` + right `● Invariant Enforced` green pill in `#14733D`).
  - Horizontal curved Bezier flow across 5 rounded nodes (`SplineConnector` draw-in + traveling pulse dot):
    1. `01 Identify` (`식별`) — `tick @1152` — `getuid() 현재 계정만`
    2. `02 Assess` (`판단`) — `tick @1180` — `90s 관찰 · 60m 대기`
    3. `03 Approve` (`승인`) — `tick @1208` — `SafeCandidate 토큰`
    4. `04 Revalidate` (`재검증`) — `tick @1236` — `PID + startMicros + 경로`
    5. `05 SIGTERM` (`종료`) — `chime @1266` — `SignalTerminator.swift`
  - **Detached exception branch below** (mirroring `04-ch1-compare.jpg`'s detached Gemini icon):
    - Dashed muted line ending in subtle blocked `critical` `#AD2429` badges: `SIGKILL` (never used) & `Unknown` (never terminated).
  - Bottom compact code bar (`#F3F3F1`, `D2Coding` mono): `fileprivate init` → unverified callers cannot construct `SafeCandidate` or `RevalidatedTarget`.
- **Beat 4B (`local 248..390`, global `1358..1500`) — Structural Invariant Pills**
  - `pop @1368`: 4 crisp alternating dark/light mini cards slide up beneath the diagram:
    - `Single Kill Path` — `SignalTerminator.swift` (SwiftLint enforced)
    - `No SIGKILL` — `SIGTERM only · 10s grace`
    - `Current UID Only` — `getuid() · root/other excluded`
    - `Zero Telemetry` — `주 1회 GitHub 릴리즈 확인만` (explicitly transparent!)
- **Captions**:
  - `1130..1228`: `식별·판단·승인·재검증 5단계`
  - `1236..1328`: `종료 직전 PID와 시작시각 재확인`
  - `1336..1414`: `SIGTERM만, 강제종료 없음`
  - `1422..1492`: `내 계정만 · 텔레메트리 제로`

---

### Scene 05 — `Scene05CachesAndMemory` (`1500..1902`, local `0..402`, clean `1512..1890`)
**Goal**: Demonstrate cache cleanup safety using `caches-ko.png` inside a calm emerald/slate `ShowcaseCard`, highlighting the **40 allowlisted roots**, red **owner-active blocking**, **Trash recovery (never `rm`)**, **24h growth indicator**, and explicit **auth/ML exclusions**.

- **Beat 5A (`local 0..136`, global `1500..1636`) — `Xcode DerivedData` + 40-Root Allowlist**
  - `ChapterMarker` (`05` / `허용 목록 캐시 정리`, `pop @1514`).
  - `click @1564`: Focus ring (`safe #66D98F`) on `Xcode DerivedData` row (`0.274, 0.158, 0.361, 0.088`) + green `VerdictCallout` (`0.660, 0.158, 0.322, 0.134`).
  - Side vector card: giant calm monospaced numeral **`40`** (`허용 목록 개발 캐시 루트`), pills: `Xcode DerivedData`, `~/.cache/uv`, `~/.npm/_cacache`, `SwiftPM`, `*.tmp.<pid> (>1h)` + amber note `최근 24시간 안에 사용됨` (`cache-sizes.json` · `≥2 GB/day` 배지).
- **Beat 5B (`local 136..226`, global `1636..1726`) — Owner-Active Blocking**
  - `tick @1644`: Focus ring (`critical #FF807A`) snaps onto `Gradle Wrapper 배포판` row (`0.274, 0.408, 0.361, 0.085`) & red badge (`0.299, 0.444, 0.138, 0.021`).
  - Side card switches to `삭제 차단됨` (`캐시를 쓰는 도구 실행 중`): automatically blocked when `Gradle/Kotlin`, `Xcode/xcodebuild`, `npm/npx`, `Yarn`, or `Homebrew` is active.
- **Beat 5C (`local 226..308`, global `1726..1808`) — Trash Recovery + 4 Safety Checks**
  - `click @1732`: Focus ring (`safe #66D98F`) highlights `휴지통 복구` (`0.660, 0.532, 0.322, 0.067`) + `안전 확인` 4 checkmarks (`0.660, 0.636, 0.322, 0.121`) + `휴지통으로 이동` button (`0.671, 0.943, 0.126, 0.039`).
  - Side card: `rm` 영구 삭제 없음 → **macOS 휴지통으로 이동** (심볼릭 링크·샌드박스 별칭 거부).
- **Beat 5D (`local 308..390`, global `1808..1890`) — Excluded Paths Overlay Card**
  - `pop @1812`: Crisp light-surface contrast card slides over right half showing what Unswap **NEVER reads or deletes**:
    - **인증 / 비밀 파일**: `~/.ssh`, `~/.npmrc`, `~/.netrc`, `~/.pypirc`, `.gnupg`, `.aws`
    - **ML 모델 / 노트북**: `huggingface`, `torch`, `tensorflow`, `wandb`, `.jupyter/runtime`
    - **기타**: `KERN_PROCARGS2` 환경변수 블록 폐기 (`argv` 전용)
- **Captions**:
  - `1520..1612`: `검증된 개발 캐시 40개만 허용`
  - `1620..1708`: `실행 중인 도구의 캐시는 자동 차단`
  - `1716..1800`: `rm 대신 휴지통으로 안전 이동`
  - `1808..1882`: `인증 파일과 ML 모델은 제외`

---

### Scene 06 — `Scene06CliAndOutro` (`1890..2280`, local `0..390`, clean `1902..2280`)
**Goal**: Developer automation (`unswap-cli` + Claude Code plugin/skill), calm spec proof strip, and serene hero app-icon outro (mirroring reference `10-outro.jpg` centered rounded frame over live halftone dots).

- **Beat 6A (`local 0..198`, global `1890..2088`) — Terminal CLI + Claude Code Plugin Flow**
  - `ChapterMarker` (`06` / `CLI & Claude Code 워크플로우`, `pop @1904`).
  - Left card (dark monospace terminal `#0E0E10`, `D2Coding`, `tick @1940`):
    ```sh
    $ unswap-cli scan
    $ unswap-cli explain <pid>
    $ unswap-cli caches
    $ unswap-cli watch

    $ claude plugin marketplace add dldnwls07/unswap
    $ claude plugin install unswap@unswap
    ```
  - Right card (clean light `#FFFFFF` card connected by subtle `SplineConnector`, `tick @2020`): **`skills/unswap/SKILL.md` 안전 규칙**
    - `01 Read first` — 읽기 전용 요약 (SessionStart)
    - `02 Dry-run always` — 변경 전 미리보기 필수
    - `03 Approve by name` — 이름으로 명시 승인 (`kill`/`rm` 없음)
- **Beat 6B (`local 198..264`, global `2088..2154`) — Spec Pills Strip**
  - `pop @2108`: Cards glide softly up/fade slightly as 4 crisp rounded pills appear centered:
    - `macOS 15+`
    - `arm64`
    - `MIT License`
    - `< 80MB RAM` (subtitle note: 대기 시 실측 `50–65MB` · CPU `< 1%`)
- **Beat 6C (`local 264..390`, global `2154..2280`) — Hero Outro Card & CTA**
  - `chime @2168`: Clean centered dark rounded hero card (`rgba(14,14,16,0.92)` with calm emerald rim glow `rgba(102,217,143,0.28)`) framed by live halftone dot matrix around all four edges:
    - `168×168` `unswap-icon.png` squircle (slow gentle vertical settle, zero bounce)
    - Wordmark: `Unswap` + `v0.6.2`
    - Tagline: `지금 쓰고 있는 맥의 메모리 여유 공간을 되찾으세요`
    - CTA pill: `github.com/dldnwls07/unswap` (`D2Coding` mono, crisp `#66D98F` leading dot)
    - Quiet micro-footnote: `Zero telemetry · Unsigned ad-hoc builds · Open source (MIT)`
    - Smooth fade-to-calm settle by `f2280` (hold readable hero card through final frame).
- **Captions**:
  - `1906..1992`: `CLI와 Claude Code 플러그인`
  - `2000..2092`: `조회·dry-run 후 이름으로 승인`
  - `2100..2178`: `대기 메모리 80MB 미만, MIT`
  - `2186..2266`: `GitHub에서 지금 만나보세요`

---

## Audio Sync Summary (`SFX_CUES` — 36 cues total)

No harsh electronic alarms, no cartoon boings. Synthesize short, clean, warm-filtered acoustic/UI cues matching Calm Design:
- **`pop` (9 cues, vol `0.18–0.22`)**: Chapter numerals `01`–`06` (`f8, 344, 674, 1124, 1514, 1904`) + key card pops (`f1368, 1812, 2108`). Short damped wooden/sine blip (`~90ms`).
- **`whoosh` (8 cues, vol `0.20–0.24`)**: 5 chapter transitions (`f330, 660, 1110, 1500, 1890`) + 3 major view morphs (`f188` 3D fan, `f472` dashboard showcase, `f1004` memory view). Soft band-passed pink-noise sweep (`~320ms`).
- **`click` (5 cues, vol `0.26–0.30`)**: Cursor ripple landings (`f552, 722, 816, 1564, 1732`). Crisp macOS trackpad-like tactile tap (`~45ms`).
- **`tick` (11 cues, vol `0.14–0.24`)**: Sequential daemon cards (`f24, 48, 72`), respawn alert (`f916`), pipeline steps `1–4` (`f1152, 1180, 1208, 1236`), blocked cache (`f1644`), CLI/skill steps (`f1940, 2020`) — subtle matte mechanical tick (`~30ms`).
- **`chime` (3 cues, vol `0.24–0.32`)**: Hero icon reveal (`f368`), `SIGTERM` safety completion (`f1266`), final outro lock (`f2168`). Warm glass fifth harmonic chord fading gently (`~900ms`).

*(Verify exact total from `SFX_CUES` array in `src/config/timeline.ts`: `36` cues: 9 `pop` + 8 `whoosh` + 5 `click` + 11 `tick` + 3 `chime` = `36`.)*

---

## Factual Guardrails (Review Checklist for Scene Authors)

- Use ONLY verified numbers from `App/DesignTokens.swift`, `CacheCatalog.swift`, `docs/`, and the 4 screenshots:
  - `v0.6.2`, `macOS 15+`, `arm64`, `MIT`, `<80MB RAM` (measured `50–65MB`), `<1% CPU`
  - `40` allowlist developer cache roots
  - `Gradle 8.10` (`PID 18627`, `401.4MB`), `MCP 693.6MB` (12 procs), `Python 118.5MB` (2 procs), `Cursor가 남김` (`github-mcp` & `postgres-mcp`, `69.5MB` each, total `139MB`)
  - `12.86GB / 24GB`, `여유 · 압력 25%`, `스왑 0KB`, `10.9GB 사용 가능 / 전체 24GB` (dashboard), `1.19GB` dev procs in memory view
  - `1.47GB 삭제 안전 · 1개 차단됨`, `Xcode DerivedData 674.2MB`, `Gradle Wrapper 배포판 199.2MB`
  - `5번 중 4번 10초 내 재실행` (threshold: `≥80%`, min 3 of last 5 cleanups in 14d)
  - `90s` quiet window, `60m` default idle threshold (`15m–3h`), `5m` sleep-wake hold, `10s` SIGTERM grace (`5s` Kotlin)
- **Zero telemetry nuance**: Always be accurate — zero analytics/tracking; the sole external network request is a weekly GitHub Releases update check.
- **No `rm` / `SIGKILL`**: Always depict Trash recovery and `SIGTERM` only.
- **No `.numericText` bounce**: Keep numbers clean, calm, and monospaced.
- **No external PRs / unsigned note**: Fine to include `Unsigned ad-hoc builds · MIT` in outro footnote; no marketing exaggeration or fabricated benchmarks.
