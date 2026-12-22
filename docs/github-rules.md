# GitHub 관리 규칙

> 원본: Notion "10. GitHub 관리 규칙". 결정이 바뀌면 Notion을 먼저 고치고 이 파일을 같은 내용으로 맞춘다.
> 모듈 이름은 확정된 공개 이름(Unswap) 기준이다.

**GitHub Flow + Conventional Commits + SemVer.** main 하나를 항상 릴리스 가능한 상태로 두고, 작업은 짧은 브랜치에서 해서 PR로 합친다.

## 1. 한눈에 보기

| 항목 | 규칙 |
| --- | --- |
| 브랜치 전략 | GitHub Flow (main + 짧은 작업 브랜치). develop · release 브랜치는 쓰지 않는다 |
| 커밋 메시지 | Conventional Commits, 영어 |
| 머지 방식 | Squash merge만 허용. 머지 후 브랜치 자동 삭제 |
| 버전 | SemVer, 태그 `vX.Y.Z` |
| 변경 이력 | `CHANGELOG.md` (Keep a Changelog), 커밋에서 자동 생성 |
| 기여 정책 | Open source, not open contribution. 외부 PR은 받지 않는다 |
| 비공개 기간 | 기능 작업은 브랜치 + PR (5-1 작업 루프). main 직접 push는 사소한 수정만. 로컬 pre-push 훅이 검사 |
| 공개 후 | main 보호 켬. 모든 변경은 PR + CI 통과 후 머지 |

## 2. 단계별 운영

| 단계 | main에 들어가는 방법 | 검사 |
| --- | --- | --- |
| 비공개 1인 (~ 2026-12-22) | 직접 push 가능. 하루를 넘기는 작업은 브랜치에서 한다 | 로컬 pre-push 훅 (`swift test`, SwiftLint). CI build는 main push에만 |
| 공개 후 (2026-12-22 ~ 지금) | 작업 브랜치 → PR → CI 통과 → squash merge | PR마다 build · linter 필수. fork PR에서는 build가 돌지 않는다 |

공개 전환 조건: 이름 상표 확인, 근로계약서 확인, Gate 0 통과. 공개하는 날 3번의 브랜치 보호를 켠다.

## 3. 브랜치

`종류/짧은-설명`, 소문자 kebab-case. 종류는 커밋 타입과 같다: `feat/` `fix/` `refactor/` `test/` `docs/` `ci/` `chore/`.
Issue와 연결되면 번호를 붙여도 된다: `fix/42-timeout-label`.

- 브랜치는 1~3일 산다. 일주일을 넘기면 쪼갠다.
- 오래된 브랜치는 main에 rebase한다. merge commit으로 main을 끌어오지 않는다.
- 머지된 브랜치는 GitHub이 자동 삭제한다.

### main 보호 규칙 (공개 후, Ruleset)

| 규칙 | 값 |
| --- | --- |
| PR 필수 | 켬, 승인 0명 (1인이라 PR은 CI와 기록용) |
| 필수 status check | `build`, `linter` |
| 브랜치 최신 상태 요구 | 켬 |
| Linear history | 켬 |
| Force push · 삭제 | 금지 |
| 관리자 우회 | 끔. 치명 오탐 수정도 PR로 간다 |

### 현재 적용 상태 (2026-12-22, 공개 전환)

| 설정 | 상태 |
| --- | --- |
| Squash merge만 허용 (merge commit · rebase 끔) | 적용 |
| squash 커밋 제목 = PR 제목, 본문 = PR 본문 | 적용 |
| 머지 후 head 브랜치 자동 삭제 | 적용 |
| Dependabot alerts | 적용 |
| main Ruleset | 적용 (2026-12-22). 정의는 `.github/rulesets/main.json` |
| Secret scanning · push protection, Private vulnerability reporting | 적용 (2026-12-22) |
| 외부 기여자 워크플로 실행 | 모든 외부 기여자는 승인 후에만 실행 (`all_external_contributors`) |

### 공개 전환일 절차

순서를 지킨다. 2번보다 1번이 먼저다. 그렇지 않으면 PR에서 `build` 체크가 영원히 안 떠서 머지할 수 없다.

1. `.github/workflows/build.yaml`의 `on:`에 `pull_request:`를 추가한다 (비공개 기간에는 macOS 러너 분을 아끼려고 main push에만 돈다). 이 변경을 main에 넣는다.
2. 저장소를 공개로 바꾼다.
3. Ruleset을 적용한다:
   ```bash
   gh api -X POST repos/dldnwls07/unswap/rulesets --input .github/rulesets/main.json
   ```
4. 보안 설정을 켠다:
   ```bash
   gh api -X PATCH repos/dldnwls07/unswap \
     -f 'security_and_analysis[secret_scanning][status]=enabled' \
     -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled'
   gh api -X PUT repos/dldnwls07/unswap/private-vulnerability-reporting
   ```
5. 테스트 PR 하나로 `build`, `linter` 체크가 뜨고 squash merge만 되는지 확인한다.

필수 체크 이름은 워크플로의 job id다 (`build.yaml`의 `build`, `linter.yaml`의 `linter`). job id를 바꾸면 `main.json`도 같이 바꾼다.

## 4. 커밋 메시지 — Conventional Commits

```txt
<type>(<scope>): <subject>

<body: 무엇을, 왜. 어떻게는 코드가 말한다>

<footer: Closes #12 / BREAKING CHANGE: ...>
```

| type | 뜻 | CHANGELOG 섹션 |
| --- | --- | --- |
| `feat` | 새 기능 | Added |
| `fix` | 버그 · 오탐 수정 | Fixed |
| `perf` | 성능 개선 | Changed |
| `refactor` · `test` · `docs` · `ci` · `chore` | 동작 변화 없음 | 표시 안 함 |

호환이 깨지는 변경은 `feat(core)!:`처럼 `!`를 붙이고 footer에 `BREAKING CHANGE:`를 쓴다. 0.x 동안은 minor를 올린다.

| scope | 범위 |
| --- | --- |
| `core` | UnswapCore: 모델, 판정, Engine |
| `system` | UnswapSystem: libproc, sysctl 프로브 |
| `rules` | ToolRule · SignatureRule (Gradle, Kotlin, Node 등) |
| `cleanup` | CleanupExecutor, 재검증 |
| `app` | 메뉴바 패널, 메인 창, 온보딩 |
| `cli` | unswap-cli |
| `ci`, `docs` | type과 같을 때는 생략 가능 |

- 제목은 영어 명령형, 소문자로 시작, 마침표 없음, 72자 이내.
- 한 커밋에는 한 가지 변경만.
- 판정 · 종료 로직을 바꿨으면 body에 왜 안전한지 한 줄을 남긴다.
- 초대한 협업자는 `git commit -s` (DCO).

```txt
feat(rules): detect Kotlin daemon owned by Gradle daemon
fix(cleanup): skip termination when process start time changed
test(rules): add fixture for continuous build (-t) scenario
docs: add terminal install path to README
```

## 5. Pull Request

- PR 제목은 Conventional Commits 형식. squash merge하면 PR 제목이 main의 커밋 메시지가 된다.
- 본문은 `.github/pull_request_template.md`를 쓴다 (What / Why, Safety impact, Test, Closes).

셀프 리뷰 체크리스트 (머지 전):

- [ ] diff를 처음부터 끝까지 한 번 읽었다
- [ ] Unknown 프로세스가 정리 대상이 되는 경로가 없다
- [ ] SIGKILL이나 도구 CLI 종료를 새로 넣지 않았다
- [ ] 사용자에게 보이는 문구는 String Catalog에 넣었다
- [ ] 필요하면 README · Rules 문서를 함께 고쳤다

외부 PR은 `close-external-prs.yaml`이 매시 17분 열린 PR을 훑어 안내 댓글을 달고 닫는다 (`author_association`이 OWNER · MEMBER · COLLABORATOR가 아닐 때). GitHub가 공개 저장소에서 `pull_request_target`을 기본으로 막아서(2026-12-22 공개 전환 뒤 시작 실패) 정기 실행으로 바꿨다. 정기 실행은 기본 브랜치의 워크플로만 쓰고 PR 코드를 받지 않는다. 좋은 아이디어는 Issue로 옮기고 코드는 직접 다시 쓴다.

## 5-1. 작업 루프 — 기능 단위 반복

사람이든 AI 에이전트든 모든 기능 작업은 이 루프를 따른다.

```txt
작업 브랜치 생성 (feat/…)
  ┌─> 1. 기능 하나를 만든다
  │   2. 만든 코드를 리뷰한다
  │   3. 리뷰에서 나온 문제를 고친다
  │   4. 다시 테스트한다
  └── 문제가 남아 있으면 2번으로 돌아간다
문제가 없으면 → 그 기능 하나를 커밋한다 (Conventional Commits)
다음 기능으로 → 다시 1번
브랜치 목표를 끝냈거나 브랜치가 3일이 되면 (먼저 오는 쪽) → push, PR 생성 → squash merge
```

| 단계 | 하는 일 | 통과 기준 |
| --- | --- | --- |
| 1. 만든다 | 기능 하나. 판정 · 종료 로직이면 fixture 테스트도 함께 | 빌드가 된다 |
| 2. 리뷰한다 | diff 전체를 읽는다. 5번 셀프 리뷰 체크리스트. AI 에이전트가 만든 코드는 다른 에이전트나 사람이 한 번 더 본다 | 지적 사항 목록이 나온다 (없으면 없음) |
| 3. 고친다 | 리뷰 지적을 고친다. 고치지 않을 것은 이유를 남긴다 | 지적 사항이 모두 처리됐다 |
| 4. 테스트한다 | `swift test`, SwiftLint, 해당하면 직접 실행 (`unswap-cli scan` 등) | 모두 통과, 경고 없음 |
| 커밋 | 기능 하나 = 커밋 하나. 루프를 통과한 것만 커밋한다 | pre-push 훅 통과 |
| PR | 모인 커밋을 PR 하나로. 본문에 각 기능과 테스트 결과를 적는다 | CI 통과 후 squash merge |

- 테스트가 실패한 상태, 리뷰를 건너뛴 상태로는 커밋하지 않는다.
- "커밋이 어느 정도 모이면"의 기준은 3번 브랜치 원칙(1~3일)이다. 3일을 넘기면 끝난 기능까지만 PR로 내고 나머지는 새 브랜치로 옮긴다.
- 비공개 기간에도 기능 작업은 이 루프와 PR로 한다. main 직접 push는 오타, 문서 한 줄 같은 사소한 수정에만 쓴다.

## 6. 버전 · 태그 · 릴리스

- `MAJOR.MINOR.PATCH`. 0.x 동안 minor = 기능 묶음, patch = 수정.
- 테스트 빌드는 `v0.1.0-beta.1` pre-release 태그.
- `CFBundleShortVersionString` = 태그 버전, `CFBundleVersion` = CI 빌드 번호.

릴리스 절차:

1. main이 초록색인지 확인한다.
2. `CHANGELOG.md`의 Unreleased를 새 버전으로 바꾼다. 커밋 `chore(release): v0.1.0`.
3. `git tag -a v0.1.0 -m "v0.1.0"` → `git push origin v0.1.0`.
4. `release.yaml`이 ad-hoc 서명 빌드 → DMG/zip → SHA-256 → GitHub Release.
5. Release 노트 = CHANGELOG의 해당 섹션.
6. 올라간 파일로 README 설치 절차를 처음부터 따라 해 본다.

- 정기 릴리스는 월 1회 이하 (미서명 빌드는 업데이트마다 설치 허용을 다시 거친다).
- 치명 오탐 수정만 바로 patch. hotfix 브랜치는 없다.
- 태그는 지우거나 옮기지 않는다.

## 7. Issue · 라벨 · 마일스톤

- 템플릿 5종: Bug, False Positive, New Tool Support, Cleanup Rule, Feature Request. blank issue 끔.
- 라벨: `bug`, `false-positive`, `new-tool`, `rule`, `needs-diagnostics`, `needs-repro` + 기본 `duplicate`, `wontfix`, `question`. `good first issue`, `help wanted`는 쓰지 않는다.
- 마일스톤은 버전 단위 (`v0.1.0`, `v0.2.0`). 로드맵은 GitHub Projects 보드 하나.

## 8. 보안 설정

| 설정 | 값 |
| --- | --- |
| Secret scanning · push protection | 켬 |
| Private vulnerability reporting | 켬, `SECURITY.md`에 신고 방법 |
| Dependabot alerts | 켬 |
| Dependabot version updates | `github-actions`만, 월 1회 |
| Artifact Attestations | 공개 전환 뒤 `release.yaml`에 추가 |
| `GITHUB_TOKEN` 기본 권한 | read. 필요한 워크플로에서만 `contents: write` |
| 서드파티 Action | full commit SHA로 고정 |
| 서명 인증서 (공증 전환 후) | GitHub Secrets에만 |

## 9. 하루 작업 흐름

비공개 기간:

```bash
git switch main && git pull --rebase
# 작업
git commit -m "feat(system): read process start time from proc_bsdinfo"
git push                      # pre-push 훅이 테스트와 SwiftLint를 돌린다
```

하루를 넘기는 작업은 브랜치를 만들고, 끝나면 PR로 squash해서 main에 넣는다.

공개 후:

```bash
git switch main && git pull --rebase
git switch -c fix/kotlin-daemon-false-positive
git push -u origin fix/kotlin-daemon-false-positive
gh pr create --fill          # 제목을 Conventional Commits로 다듬는다
# CI 통과 → Squash and merge
```

클론한 뒤 한 번만: `git config core.hooksPath .githooks`
