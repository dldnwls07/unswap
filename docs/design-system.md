# 디자인 시스템 · Agentic UX 규격

> 코드 기준 단일 진실 공급원(Single Source of Truth): [`App/DesignTokens.swift`](../App/DesignTokens.swift) · [`App/DesignComponents.swift`](../App/DesignComponents.swift).
> 구조 불변식과 의존 규칙은 [`architecture.md`](architecture.md) 및 [`AGENTS.md`](../AGENTS.md)가 항상 우선한다.

## 1. 설계 철학 (Calm Design & Craft)

Unswap은 개발자가 작업 흐름을 방해받지 않고 메모리·캐시 상태를 **차분하게 이해하고 안전하게 결정**하도록 돕는 macOS 네이티브 유틸리티다.

- **Calm Design**: 강한 원색, 깜빡이는 경고, 과장된 애니메이션을 쓰지 않는다. 수치에는 `.monospacedDigit()`, 근거에는 "안전한 것 / 바뀌는 것 / 실행 결과" 구조를 유지한다.
- **Core judges, App displays**: UI는 `ProcessState`·`Evidence`·`CacheEntryStatus`를 해석해 보여 줄 뿐, 판정 로직이나 안전 규칙을 다시 계산하지 않는다.
- **의도적으로 채택하지 않는 것**:
  - Material 3 Expressive식 과한 스프링·변형 모션은 macOS 네이티브 정체성과 차분한 도구 성격에 맞지 않아 쓰지 않는다.
  - 런타임 LLM이 UI를 생성하는 Generative UI는 오프라인·단일 외부 통신·결정론적 안전 원칙과 충돌하므로 도입하지 않는다 (필요 시 상태 기반 적응형 UI만 v0.2에서 검토).

## 2. 단일 진실 공급원 규칙

1. `NSColor(srgbRed:)` 및 `NSColor(white:)` 직접 호출은 **`App/DesignTokens.swift` 안에서만** 허용한다.
2. `RoundedRectangle(cornerRadius:)` 직접 생성은 **`App/DesignTokens.swift`의 `UnswapTokens.Shape.card(_:)` 안에서만** 허용한다 (항상 `style: .continuous`).
3. `#available(macOS 26.0, *)` Liquid Glass API(`.glassEffect`, `.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)`)는 **`App/DesignComponents.swift` 안에서만** 허용한다.

## 3. 디자인 토큰 (`App/DesignTokens.swift`)

### 시맨틱 톤 (`UnswapTone`)

| 토큰 | 용도 | Dark (sRGB) | Light (sRGB) |
| --- | --- | --- | --- |
| `.safe` | 정리 가능(`safeToClean`), 안전 캐시, 정상 종료 | `(0.40, 0.85, 0.56)` | `(0.08, 0.45, 0.24)` |
| `.caution` | 유휴·관찰 중, 탐지 전용, 주의 캐시, 재생성, 시간 초과 | `(0.98, 0.72, 0.32)` | `(0.60, 0.34, 0.00)` |
| `.critical` | 실행 중(Active), 차단된 캐시, 실패 | `(1.00, 0.50, 0.48)` | `(0.68, 0.14, 0.16)` |
| `.protected` | 사용자 보호 목록 | `(0.52, 0.74, 1.00)` | `(0.14, 0.38, 0.72)` |
| `.neutral` | 보조 정보, 건너뜀(Skipped) | `.secondary` | `.secondary` |

파생 투명도: `calloutFill = color.opacity(0.08)`, `badgeFill = color.opacity(0.14)`, `borderTint = color.opacity(0.18)`.

### 메모리 팔레트 (`UnswapTokens.MemoryPalette`)

| 토큰 | Dark | Light |
| --- | --- | --- |
| `appMemory` | `(0.36, 0.80, 0.94)` | `(0.00, 0.48, 0.68)` |
| `wiredMemory` | `(0.98, 0.66, 0.28)` | `(0.72, 0.38, 0.00)` |
| `compressedMemory` | `(0.76, 0.54, 0.96)` | `(0.46, 0.22, 0.74)` |
| `availableMemory` | `white: 0.48` | `white: 0.50` |
| `pressureNSColor(.normal)` | `(0.47, 0.89, 0.65)` | `(0.09, 0.40, 0.24)` |
| `pressureNSColor(.warning)` | `(0.96, 0.84, 0.42)` | `(0.47, 0.33, 0.00)` |
| `pressureNSColor(.critical)` | `(1.00, 0.59, 0.58)` | `(0.62, 0.17, 0.20)` |

### 간격 (`UnswapTokens.Spacing`) · 곡률 (`UnswapTokens.Radius`)

| Spacing 토큰 | 값 (pt) | Radius 토큰 | 값 (pt) |
| --- | ---: | --- | ---: |
| `tight` | 4 | `chart` | 6 |
| `small` | 6 | `card` | 8 |
| `medium` | 8 | `group` | 10 |
| `row` | 10 | | |
| `section` | 14 | | |
| `panel` | 16 | | |
| `sheet` | 24 | | |

### 가독성 · 조작 기준 (Apple HIG)

- **글자**: 읽어야 하는 정보에는 `.tertiary`를 쓰지 않는다 (대비 약 2:1). 경로·PID·캡션은 `.secondary` (팝오버와 함께 쓰는 뷰는 `UnswapTokens.secondaryText`), 판정 근거와 인스펙터 설명은 `.subheadline` + 기본색을 쓴다. `.tertiary`는 구분점·화살표 같은 장식에만 허용한다.
- **메뉴 막대 팝오버**: 뒤 화면이 비쳐 대비가 3:1 안팎까지 떨어지므로 바탕에 `windowBackgroundColor` 75%를 깔고, 팝오버에 나오는 회색 글자는 `.secondary` 대신 `UnswapTokens.secondaryText`를 쓴다. 이 토큰은 글자에만 직접 건다. 컨테이너에 걸면 버튼 · 링크 · 구분선 색까지 바뀐다. 대비는 캡처를 sRGB로 변환해 라이트 · 다크에서 잰다.
- **선택된 행**: 선택 가능한 목록 행 안의 톤 색은 `.rowTint(_:)`로 칠한다. 강조색으로 채워진 행에서는 시스템 선택 글자색으로 바뀐다.
- **상태**: 색만으로 구분하지 않는다. 메모리 압박은 `MemoryStats.Pressure.symbolName`의 모양(원 · 삼각형 · 마름모)으로도 구분한다.
- **클릭 영역**: 커스텀 버튼은 최소 `UnswapTokens.Size.hitTarget`(24pt)이다. `IconControlButtonStyle`과 `PressScaleButtonStyle`이 적용한다.

### 모션 (`App/UnswapMotion.swift` · `App/MotionSkeletons.swift`)

모든 모션과 스켈레톤은 `accessibilityReduceMotion`을 존중한다.

| 헬퍼 | 기본 동작 | Reduce Motion 활성 시 |
| --- | --- | --- |
| `UnswapMotion.press` / `hover` | `.easeOut(duration: 0.12)` / `0.16` | `nil` (즉시 전환) |
| `UnswapMotion.state` / `.motionStateAnimation(value:)` | `.smooth(duration: 0.24)` | `.easeInOut(duration: 0.12)` |
| `UnswapMotion.spring` / `snappySpring` | `.spring(duration: 0.30, bounce: 0.14)` / `.snappy(duration: 0.24, extraBounce: 0.08)` | `.easeInOut(duration: 0.12)` |
| `UnswapMotion.bannerTransition` / `.motionBannerTransition()` | 상단 이동 + 투명도 비대칭 전환 | `.opacity` |
| `.morphSymbol()` / `.motionMatchedGeometry(...)` | SF Symbol 치환 · 선택 요소 이동 | `.identity` / 공간 이동 생략 |
| `SkeletonBlock` 및 화면별 스켈레톤 | Core Animation 투명도 맥동 (`0.30`↔`0.72`) | 정적 `0.45` |

자주 바뀌는 숫자는 `.monospacedDigit()`로 폭만 고정하고 전환 애니메이션을 붙이지 않는다. `contentTransition(.numericText)`의 중간 프레임은 CPU로 그려져 CoreGraphics 글리프 캐시에 쌓이고 해제되지 않는다 (2026-12-20 측정: 30분에 약 140MB).

## 4. 공통 컴포넌트 (`App/DesignComponents.swift`)

| 컴포넌트 / 모디파이어 | 역할 |
| --- | --- |
| `StatusPill` | 시맨틱 톤 캡슐 배지 (`compact: true`는 목록용 `.caption2`, `false`는 인스펙터 헤더용 `.caption`) |
| `VerdictCallout` | 인스펙터 판정 콜아웃 (`calloutFill` + 0.5pt `borderTint` + 선택적 `accessibilityID`) |
| `.calmSurface(tone:cornerRadius:)` | 팝오버·패널 내부 인라인 배너용 비(非)글래스 틴트 표면 (`calloutFill` + 0.5pt `borderTint`, glass-on-glass 방지) |
| `ToolbarOptionMenu` | 도구 막대의 필터 · 정렬 메뉴. 폭이 현재 선택한 글자에 맞는다. `Picker(.menu)`는 가장 긴 항목 폭으로 고정되어 글자가 왼쪽에 몰리므로 도구 막대에서 쓰지 않는다 |
| `InspectorItem` | 인스펙터 설명 행 (아이콘 + 굵은 제목 + 보조 본문, 한 요소로 읽힘) |
| `GlassControlGroup` | macOS 26+: `.glassEffect(.regular, in: Capsule())` / macOS 15: 평면 `HStack` |
| `SidebarFooterBar` | macOS 26+: 플로팅 `GlassControlGroup` / macOS 15: 상단 `Divider` + 패딩 `HStack` |
| `.unswapControlButtonStyle()` | macOS 26+: `.buttonStyle(.glass)` / macOS 15: `.buttonStyle(.bordered)` |
| `.unswapProminentButtonStyle()` | macOS 26+: `.buttonStyle(.glassProminent)` / macOS 15: `.buttonStyle(.borderedProminent)` |

## 5. macOS 26+ Liquid Glass 정책

성능 예산(**idle CPU < 1%, RAM < 80MB**)과 정보 가독성을 지키기 위해 **컨트롤·액션 레이어에만** 절제 적용한다. `MenuBarExtra(.window)`처럼 시스템이 이미 유리 질감 배경을 제공하는 팝오버 내부의 인라인 배너에는 `.calmSurface`를 써서 glass-on-glass 중첩을 피한다.

| DO (적용 대상) | DO NOT (적용 금지) |
| --- | --- |
| 메뉴 막대 헤더 컨트롤 묶음 (`GlassControlGroup`) | `MenuBarExtra` 내부 인라인 배너 (`.calmSurface` 사용) |
| 사이드바 하단 액션 바 (`SidebarFooterBar`) | 스크롤 목록 행, 테이블 셀, `Form` / 설정 본문 섹션 |
| 인스펙터·온보딩·`Clean ready` 액션 버튼 (`.unswapControlButtonStyle` / `.unswapProminentButtonStyle`) | 메모리 차트, 브레이크다운 바, 인스펙터 설명 카드 (`VerdictCallout`) |

- **API 버전 제약**: macOS 26.0 API(`.buttonStyle(.glass)`, `.buttonStyle(.glassProminent)`, `.glassEffect(_:in:)`)만 사용한다. macOS 26.1 전용 `GlassButtonStyle(_:)`는 쓰지 않는다.
- **macOS 15 폴백 필수**: 모든 Liquid Glass 헬퍼는 `#available(macOS 26.0, *)` 분기와 macOS 15 폴백을 함께 제공한다.

## 6. 마이크로카피 · 현지화 규칙

- **차분한 사실 진술**: 불안감을 자극하는 느낌표·공포 문구 대신 현재 상태와 영향을 사실대로 쓴다 (예: `"Room available"`, `"Under some pressure"`).
- **근거 우선**: 모든 정리·삭제 버튼 앞에는 반드시 Core의 판단 근거와 "실행 후 영향"을 표시한다.
- **현지화**: 사용자에게 보이는 모든 문구는 `App/Localizable.xcstrings`에 영문 키 + 한국어 번역을 함께 둔다. 기존 키를 바꾸면 번역이 끊어지므로 카피 톤 변경은 별도 PR에서 키와 번역을 동시에 갱신한다.

## 7. Agentic UX — `UnswapAccessibilityID` 목록

UI 자동화, 접근성 검증, AI 에이전트 조작 시 텍스트 대신 아래 안정 식별자(`App/DesignTokens.swift`)를 사용한다.

| 영역 | 상수 | 식별자 |
| --- | --- | --- |
| Menu bar | `menuBarLabel` | `unswap.menuBar.label` |
| Menu bar | `menuBarBackgroundMode` | `unswap.menuBar.backgroundMode` |
| Menu bar | `menuBarOpenMain` | `unswap.menuBar.openMain` |
| Menu bar | `menuBarQuit` | `unswap.menuBar.quit` |
| Menu bar | `menuBarPausedBanner` | `unswap.menuBar.pausedBanner` |
| Menu bar | `menuBarResume` | `unswap.menuBar.resume` |
| Menu bar | `menuBarCleanReady` | `unswap.menuBar.cleanReady` |
| Menu bar | `menuBarCleanReadyConfirm` | `unswap.menuBar.cleanReady.confirm` |
| Menu bar | `menuBarCleanReadyCancel` | `unswap.menuBar.cleanReady.cancel` |
| Menu bar | `menuBarCleanupDismiss` | `unswap.menuBar.cleanupBanner.dismiss` |
| Menu bar | `menuBarViewAllProcesses` | `unswap.menuBar.viewAllProcesses` |
| Menu bar | `menuBarOpenCaches` | `unswap.menuBar.openCaches` |
| Sidebar | `sidebarDashboard` | `unswap.sidebar.dashboard` |
| Sidebar | `sidebarProcesses` | `unswap.sidebar.processes` |
| Sidebar | `sidebarCaches` | `unswap.sidebar.caches` |
| Sidebar | `sidebarHistory` | `unswap.sidebar.history` |
| Sidebar | `sidebarMemory` | `unswap.sidebar.memory` |
| Sidebar | `sidebarSettings` | `unswap.sidebar.settings` |
| Sidebar | `sidebarFooterSettings` | `unswap.sidebar.footer.settings` |
| Sidebar | `sidebarFooterBugReport` | `unswap.sidebar.footer.bugReport` |
| Sidebar | `sidebarFooterPauseToggle` | `unswap.sidebar.footer.pauseToggle` |
| Sidebar | `sidebarFooterQuit` | `unswap.sidebar.footer.quit` |
| Dashboard | `dashboardViewProcesses` | `unswap.dashboard.viewProcesses` |
| Dashboard | `dashboardViewCaches` | `unswap.dashboard.viewCaches` |
| Dashboard | `dashboardViewHistory` | `unswap.dashboard.viewHistory` |
| Dashboard | `dashboardViewMemory` | `unswap.dashboard.viewMemory` |
| Processes | `processesCleanReady` | `unswap.processes.cleanReady` |
| Processes | `processesCleanReadyConfirm` | `unswap.processes.cleanReady.confirm` |
| Processes | `processesCleanReadyCancel` | `unswap.processes.cleanReady.cancel` |
| Processes | `processesCleanupDismiss` | `unswap.processes.cleanupBanner.dismiss` |
| Processes | `processesFilter` | `unswap.processes.filter` |
| Processes | `processesSort` | `unswap.processes.sort` |
| Processes | `processesToggleInspector` | `unswap.processes.toggleInspector` |
| Processes | `processInspectorVerdict` | `unswap.processInspector.verdict` |
| Processes | `processInspectorProtectToggle` | `unswap.processInspector.protectToggle` |
| Processes | `processInspectorRevealFolder` | `unswap.processInspector.revealFolder` |
| Processes | `processInspectorClean` | `unswap.processInspector.clean` |
| Processes | `processInspectorConfirmStop` | `unswap.processInspector.confirmStop` |
| Processes | `processInspectorCancelStop` | `unswap.processInspector.cancelStop` |
| Caches | `cachesFilter` | `unswap.caches.filter` |
| Caches | `cachesSort` | `unswap.caches.sort` |
| Caches | `cachesCleanSafe` | `unswap.caches.cleanSafe` |
| Caches | `cachesCleanSafeConfirm` | `unswap.caches.cleanSafe.confirm` |
| Caches | `cachesCleanSafeCancel` | `unswap.caches.cleanSafe.cancel` |
| Caches | `cachesRefresh` | `unswap.caches.refresh` |
| Caches | `cachesEmptyRefresh` | `unswap.caches.emptyRefresh` |
| Caches | `cachesToggleInspector` | `unswap.caches.toggleInspector` |
| Caches | `cachesOutcomeDismiss` | `unswap.caches.outcomeBanner.dismiss` |
| Caches | `cachesOpenTrash` | `unswap.caches.outcomeBanner.openTrash` |
| Caches | `cacheInspectorVerdict` | `unswap.cacheInspector.verdict` |
| Caches | `cacheInspectorShowInFinder` | `unswap.cacheInspector.showInFinder` |
| Caches | `cacheInspectorMoveToTrash` | `unswap.cacheInspector.moveToTrash` |
| Caches | `cacheInspectorConfirmTrash` | `unswap.cacheInspector.confirmTrash` |
| Caches | `cacheInspectorCancelTrash` | `unswap.cacheInspector.cancelTrash` |
| Caches | `cacheInspectorOpenProcesses` | `unswap.cacheInspector.openProcesses` |
| History | `historyOpenSettings` | `unswap.history.openSettings` |
| History | `historyFilter` | `unswap.history.filter` |
| History | `historyExport` | `unswap.history.export` |
| Settings | `settingsCheckForUpdates` | `unswap.settings.checkForUpdates` |
| Settings | `settingsUpdateCadence` | `unswap.settings.updateCadence` |
| Settings | `settingsLaunchAtLogin` | `unswap.settings.launchAtLogin` |
| Settings | `settingsIdleThreshold` | `unswap.settings.idleThreshold` |
| Settings | `settingsAutoCleanToggle` | `unswap.settings.autoCleanToggle` |
| Settings | `settingsExportDiagnostics` | `unswap.settings.exportDiagnostics` |
| Settings | `settingsClearHistory` | `unswap.settings.clearHistory` |
| Settings | `settingsResetSettings` | `unswap.settings.resetSettings` |
| Settings | `settingsMemoryAlertsToggle` | `unswap.settings.memoryAlertsToggle` |
| Settings | `settingsMenuBarStyle` | `unswap.settings.menuBarStyle` |
| Settings | `settingsProtect(for:)` | `unswap.settings.protect.<tool>` |
| Settings | `settingsDetect(for:)` | `unswap.settings.detect.<tool>` |
| Onboarding | `onboardingSkip` | `unswap.onboarding.skip` |
| Onboarding | `onboardingGetStarted` | `unswap.onboarding.getStarted` |
| Onboarding | `onboardingIdleThreshold` | `unswap.onboarding.idleThreshold` |
| Onboarding | `onboardingLaunchAtLogin` | `unswap.onboarding.launchAtLogin` |

### AI 에이전트 UI 변경 체크리스트

- [ ] 새 색·곡률·간격은 `UnswapTokens` / `UnswapTone`을 재사용했는가?
- [ ] 새 상태 배지·판정 콜아웃은 `StatusPill` / `VerdictCallout`을 썼는가?
- [ ] Liquid Glass는 `App/DesignComponents.swift` 헬퍼만 경유하며 본문 콘텐츠에 쓰지 않았는가?
- [ ] 상태 전환 애니메이션에 `motionStateAnimation` / `motionBannerTransition`을 써서 Reduce Motion을 존중하는가?
- [ ] 새 인터랙티브 컨트롤에 `UnswapAccessibilityID`를 부여하고 이 문서의 표를 갱신했는가?
- [ ] 새 사용자 노출 문구를 `App/Localizable.xcstrings`에 추가했는가?

## 8. 앱 아이콘 (`App/AppIcon.icon`)

- **모티프 (Headroom / Unstack)**: 겹쳐 있던 어두운 슬레이트-에메랄드 메모리 층 위에서 세이지-에메랄드(`UnswapTone.safe` Dark, `#66D98F`) 유리 층이 부드럽게 떠오르며 여유 공간(headroom)이 열리는 아이소메트릭 기하 심볼.
- **트렌드 원칙**: 텍스트·버전 표기·복잡한 장식을 배제한 단일 심볼(Confident Minimalism), 절제된 Liquid Glass 물성, 20% 안팎의 광학 여백.
- **패키징**: 네이티브 Apple Icon Composer 번들 [`App/AppIcon.icon`](../App/AppIcon.icon) (`folder.iconcomposer.icon`, `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`). Xcode `actool`이 macOS 26+ Liquid Glass용 `Assets.car`(Light / Dark / Tinted 외관 포함)와 macOS 15용 `AppIcon.icns`를 동시에 생성한다.
- **원본 리소스 규칙**: `App/AppIcon.icon/Assets/unswap-icon.png`는 둥근 모서리·외곽선·여백이 없는 **1024×1024 full-bleed 정사각형 sRGB PNG**로 유지하고, 연속 곡률 스쿼클 마스킹과 외곽 광택은 OS/`actool`에 맡긴다.
