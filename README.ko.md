[English](README.md) · [한국어](README.ko.md)

# Unswap

**지금 쓰고 있는 맥의 메모리 여유 공간을 되찾으세요.**  
*(Get your headroom back on the Mac you actually have.)*

> **상태:** **v0.1.0** — Process Guardian, 허용 목록 기반 개발자 캐시 정리, 유휴 Gradle/Kotlin 데몬 수동 및 선택형(opt-in) 자동 정리, 미서명 ad-hoc 빌드

<!-- TODO: GIF -->

Unswap은 Apple Silicon 맥(`macOS 15+`, `arm64` 전용)을 위한 가벼운 메뉴 막대 앱 및 CLI(`unswap-cli`)입니다. 잊고 있던 개발용 백그라운드 프로세스와 비대해진 캐시/임시 파일을 감지하고, 안전하게 정리할 수 있도록 돕습니다.

---

## 하는 일 / 하지 않는 일

### 하는 일
- RAM과 스왑을 점유 중인 개발 프로세스를 감지합니다. (Gradle 8/9, Kotlin 2.x 데몬은 안전 수동 / 선택형 자동 정리 지원, Node/Python/MCP 프로세스는 감지 전용)
- 허용 목록에 등록된 개발자 캐시를 스캔하고, 승인한 항목만 macOS 휴지통으로 안전하게 이동해 언제든 복원할 수 있습니다.
- 프로세스 식별 정보, 메모리 점유량, 안전 판정 근거, 정리 기록(History), 하드웨어 대시보드와 단축키(`Cmd+1`–`5`, `Cmd+R`, `Cmd+,`)를 제공합니다.
- 가벼운 메뉴 막대 UI와 `unswap-cli` 명령(`scan`, `explain`, `clean`, `caches`, `watch`, `--help`, `--version`)을 제공합니다.

### 하지 않는 일
- **직접 켜지 않으면 자동으로 프로세스를 종료하지 않습니다** — 자동 정리는 기본적으로 꺼져 있습니다. 설정에서 켜면 유휴 Gradle·Kotlin 데몬만, 수동 버튼과 같은 종료 직전 안전 검사를 통과한 경우에 정리합니다. 보호한 도구는 건드리지 않습니다. Node·Python·MCP는 탐지 전용이고 디스크 캐시는 항상 승인이 필요합니다.
- **`SIGKILL`(`kill -9`)을 사용하지 않습니다** — 오직 `SIGTERM`만 사용합니다.
- **알 수 없는(Unknown) 프로세스를 종료하지 않습니다** — 식별되지 않거나 모호한 프로세스는 건드리지 않습니다.
- **root, 시스템, 다른 사용자의 프로세스를 건드리지 않습니다** — 현재 사용자 UID 소유 프로세스만 검사합니다.
- **다른 프로세스의 환경 변수나 `~/.npmrc` 등 인증 파일을 읽지 않습니다.**
- **원격 분석(텔레메트리)을 수집하거나 전송하지 않습니다.**

---

## 안전 모델 (Safety Model)

모든 정리 동작은 엄격한 5단계 파이프라인을 거칩니다:

```text
Identify (식별) ──▶ Assess (판단) ──▶ Approve (승인) ──▶ Revalidate (재검증) ──▶ SIGTERM only
```

1. **Identify (식별)**: 현재 UID 소유 프로세스의 `argv`만 확인합니다(환경 변수는 버립니다).
2. **Assess (판단)**: 순수 도메인 규칙이 안전한 정리 대상인지 판별합니다. **Unknown 프로세스는 절대 종료하지 않습니다.**
3. **Approve (승인)**: 사용자가 UI 또는 CLI에서 직접 승인한 대상만 진행합니다.
4. **Revalidate (재검증)**: 시그널 전송 직전에 `PID`와 프로세스 시작 시각(`startMicros`)을 다시 대조해 PID 재사용 사고를 방지합니다.
5. **SIGTERM only**: 격리된 단일 종료 경로(`SignalTerminator.swift`)를 통해서만 `SIGTERM`을 전송합니다.

---

## 개인정보 보호 (Privacy)

- **텔레메트리 없음**: 사용량 추적, 분석, 크래시 자동 업로드가 전혀 없습니다.
- **외부 요청 단 1건**: 주 1회 GitHub Releases에서 새 버전 여부를 확인하는 요청 외에는 어떠한 네트워크 통신도 하지 않습니다.
- **민감 정보 비접근**: 다른 프로세스의 환경 변수를 읽지 않으며, `~/.npmrc` 및 자격 증명 파일에 접근하지 않습니다.

---

## 지원 규칙 (v0.1)

| 대상 | 모드 | 범위 |
| --- | --- | --- |
| Gradle 8 / 9 데몬 | 감지 + 수동 / 선택형 자동 정리 | 재검증 후 안전한 `SIGTERM` 정리 |
| Kotlin 2.x 컴파일러 데몬 | 감지 + 수동 / 선택형 자동 정리 | 재검증 후 안전한 `SIGTERM` 정리 |
| Node.js 개발 프로세스 | 감지 전용 (Detect-only) | 가시성 및 메모리 점유 표시 |
| Python 개발 프로세스 | 감지 전용 (Detect-only) | 가시성 및 메모리 점유 표시 |
| MCP 서버 | 감지 전용 (Detect-only) | 가시성 및 메모리 점유 표시 |

---

## 소스에서 빌드하기

요구 사항:
- Apple Silicon Mac (`arm64`), **macOS 15+**
- **Xcode `27.2`** ([`.xcode-version`](.xcode-version) 참고)

```sh
git clone https://github.com/dldnwls07/unswap.git
cd unswap/Packages/UnswapKit
swift build
swift test
```

저장소 루트에서 SwiftLint 실행하기:

```sh
./scripts/install-swiftlint.sh
./.tools/bin/swiftlint lint --config .swiftlint.yml
```

---

## 미서명 빌드 설치 방법 (v0.1)

v0.1은 **미서명(ad-hoc 서명)** 빌드로 배포됩니다. 아래 세 가지 방법 중 하나를 선택하세요.

### 방법 1: 소스에서 직접 빌드
위의 [소스에서 빌드하기](#소스에서-빌드하기) 절차를 따라 로컬에서 직접 빌드합니다.

### 방법 2: `curl` + SHA-256 검증
릴리스 아카이브와 체크섬 파일을 내려받아 검증한 뒤 실행합니다:

```sh
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.1.0/Unswap-v0.1.0-macos-arm64.zip
curl -fLO https://github.com/dldnwls07/unswap/releases/download/v0.1.0/Unswap-v0.1.0-macos-arm64.zip.sha256
shasum -a 256 -c Unswap-v0.1.0-macos-arm64.zip.sha256
unzip Unswap-v0.1.0-macos-arm64.zip
```

CLI 아카이브를 내려받으려면 `Unswap-v0.1.0-macos-arm64.zip`을 `unswap-cli-v0.1.0-macos-arm64.zip`으로 바꾸세요.

### 방법 3: 브라우저 다운로드 + "확인 없이 열기 (Open Anyway)"
v0.1 빌드는 Apple 공증(Notarization)이 적용되지 않아 브라우저로 내려받으면 macOS Gatekeeper 경고가 표시됩니다:
1. `Unswap.app`을 `/Applications`로 옮긴 뒤 한 번 실행을 시도합니다.
2. **시스템 설정 → 개인정보 보호 및 보안**을 엽니다.
3. Unswap 관련 차단 안내 옆의 **확인 없이 열기(Open Anyway)**를 클릭합니다.

---

## 제거 방법 (Uninstall)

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

---

## 자주 묻는 질문 (FAQ)

### 그냥 `rm -rf ~/Library/Caches` 하면 안 되나요?
`~/Library/Caches`를 통째로 지워도 이미 메모리와 스왑을 기가바이트 단위로 점유하고 있는 Gradle/Kotlin 데몬 프로세스는 사라지지 않습니다. 반대로 실행 중인 앱이나 빌드의 캐시를 무작정 지우면 작업 상태가 깨지거나 불필요한 전체 재빌드가 발생합니다. Unswap은 상주 프로세스 감지와 검증된 규칙 기반 정리를 구분해 안전하게 처리합니다.

### 그냥 `idletimeout`을 설정하면 되지 않나요?
도구별 `idletimeout`은 해당 옵션을 지원하는 일부 도구에만 적용되며, 기본 대기 시간도 긴 경우가 많습니다(예: Gradle 데몬 기본값 3시간). Kotlin, IDE가 띄운 워커, Node, Python, MCP 서버에는 통합된 타임아웃 제어가 없거나 일관되지 않습니다. 무엇보다 메모리 압박은 몇 시간 뒤가 아니라 **지금** 프로젝트를 전환하는 순간 발생합니다.

---

## 오픈 소스이지만 외부 기여(PR)는 받지 않습니다

Unswap은 [MIT 라이선스](LICENSE)로 공개되어 누구나 코드를 감사하고 직접 빌드할 수 있습니다.

다만 [Stats](https://github.com/exelban/stats) 프로젝트와 마찬가지로 **외부 Pull Request는 자동으로 닫힙니다.** 사용자 맥의 프로세스를 검사·종료하는 소프트웨어 특성상 모든 코드 변경은 내부에서 직접 작성하고 검증합니다.

버그 제보, 오탐(False Positive) 신고, 새 도구 지원 요청은 [GitHub Issues](https://github.com/dldnwls07/unswap/issues/new/choose)를 이용해 주세요.
