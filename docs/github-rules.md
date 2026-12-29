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
| main에 넣는 법 | main 보호 켬. 모든 변경은 워크트리 → pre-push 검사 → PR → squash merge |
| GitHub Actions | 릴리스(`release.yaml`)와 이슈 · PR 정리에만 쓴다. 빌드 · 테스트 · lint는 로컬 `scripts/check.sh` |

## 2. 단계별 운영

| 단계 | main에 들어가는 방법 | 검사 |
| --- | --- | --- |
| 비공개 1인 (~ 2026-12-22) | 직접 push 가능. 하루를 넘기는 작업은 브랜치에서 한다 | 로컬 pre-push 훅 (`swift test`, SwiftLint). CI build는 main push에만 |
| 공개 후 (2026-12-22 ~ 12-26) | 작업 브랜치 → PR → CI 통과 → squash merge | PR마다 GitHub Actions의 build · linter 필수 |
| 로컬 검사 (2026-12-27 ~ 지금) | 작업 브랜치 → pre-push 검사 → PR → squash merge | pre-push 훅이 `scripts/check.sh` 전체를 돌린다. 호스팅 CI는 없다 |

공개 전환 조건: 이름 상표 확인, 근로계약서 확인, Gate 0 통과. 공개하는 날 3번의 브랜치 보호를 켠다.

## 3. 브랜치

`종류/짧은-설명`, 소문자 kebab-case. 종류는 커밋 타입과 같다: `feat/` `fix/` `refactor/` `test/` `docs/` `ci/` `chore/`.
Issue와 연결되면 번호를 붙여도 된다: `fix/42-timeout-label`.

- 브랜치를 만들면 바로 원격에도 올린다. 작업은 저장소 안 `.worktrees/<이름>` 워크트리에서만 한다.
- 브랜치는 1~3일 산다. 일주일을 넘기면 쪼갠다.
- 오래된 브랜치는 main에 rebase한다. merge commit으로 main을 끌어오지 않는다.
- 머지된 원격 브랜치는 GitHub이 자동 삭제한다. 로컬 브랜치와 워크트리는 직접 지운다 (9번).

### main 보호 규칙 (공개 후, Ruleset)

| 규칙 | 값 |
| --- | --- |
| PR 필수 | 켬, 승인 0명 (1인이라 PR은 기록용) |
| 필수 status check | 없음 (2026-12-27 해제). pre-push 훅이 대신한다 |
| 브랜치 최신 상태 요구 | pre-push 훅과 `scripts/merge-pr.sh`가 최신 main 위에 있는지 확인한다. 머지는 이 스크립트로만 한다 |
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
| main Ruleset | 적용 (2026-12-22, 필수 체크 해제 2026-12-27). 정의는 `.github/rulesets/main.json` |
| Secret scanning · push protection, Private vulnerability reporting | 적용 (2026-12-22) |
| 외부 기여자 워크플로 실행 | 모든 외부 기여자는 승인 후에만 실행 (`all_external_contributors`) |

### 공개 전환일 절차

2026-12-22에 끝냈다. 저장소를 다시 만들 때만 쓴다.

1. 저장소를 공개로 바꾼다.
2. Ruleset을 적용한다:
   ```bash
   gh api -X POST repos/dldnwls07/unswap/rulesets --input .github/rulesets/main.json
   ```
3. 보안 설정을 켠다:
   ```bash
   gh api -X PATCH repos/dldnwls07/unswap \
     -f 'security_and_analysis[secret_scanning][status]=enabled' \
     -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled'
   gh api -X PUT repos/dldnwls07/unswap/private-vulnerability-reporting
   ```
4. 테스트 PR 하나로 squash merge만 되는지 확인한다.

### pre-push 훅이 막는 것

호스팅 CI가 없으므로 이 훅이 유일한 자동 관문이다. `--no-verify`로 건너뛰지 않는다. 훅 자체는 `scripts/test-pre-push.sh`가 검사한다.

| 조건 | 이유 |
| --- | --- |
| 브랜치 이름이 `종류/짧은-설명` | 3번 규칙 |
| `.worktrees/` 아래 워크트리에서 push | 작업끼리 섞이지 않게 |
| push하는 커밋 = HEAD, 커밋하지 않은 변경 없음 | 검사한 것과 올리는 것이 같아야 한다 |
| 최신 main 위에 있음 | 오래된 main에서 통과한 결과로 머지하지 않게 |
| 태그는 main에 있는 커밋에만, 전체 검사를 다시 통과한 뒤 | 검사하지 않은 코드를 릴리스하지 않게 |
| `scripts/check.sh` 통과 | 패키지 빌드 · 테스트, SwiftLint, 앱 빌드, 스크립트 테스트, 워크플로 허용 목록 |

### post-merge 훅이 하는 일

저장소 루트에서 main을 받으면 `graphify update .`로 지식 그래프(`graphify-out/`)를 갱신한다. 워크트리와 다른 브랜치에서는 돌지 않는다. git은 이 훅의 실패를 무시하고 다시 pull해도 훅이 돌지 않으므로, 갱신하지 못했다는 메시지가 나오면 원인을 고친 뒤 직접 실행한다. pull은 `--ff-only`로 한다. rebase가 일어나면 git이 이 훅을 부르지 않는다. 훅 자체는 `scripts/test-post-merge.sh`가 검사한다.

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
작업 브랜치 + .worktrees/ 워크트리 생성, 원격에도 push
  ┌─> 1. 기능 하나를 만든다
  │   2. 만든 코드를 리뷰한다
  │   3. 리뷰에서 나온 문제를 고친다
  │   4. 다시 테스트한다
  └── 문제가 남아 있으면 2번으로 돌아간다
문제가 없으면 → 그 기능 하나를 커밋하고 바로 push한다 (Conventional Commits)
다음 기능으로 → 다시 1번
브랜치 목표를 끝냈거나 브랜치가 3일이 되면 (먼저 오는 쪽) → 전체 리뷰 → PR 생성 → squash merge → 정리 (9번)
```

| 단계 | 하는 일 | 통과 기준 |
| --- | --- | --- |
| 1. 만든다 | 기능 하나. 판정 · 종료 로직이면 fixture 테스트도 함께 | 빌드가 된다 |
| 2. 리뷰한다 | 변경 전체를 한 번에 읽는다. 고친 뒤에는 고친 부분만 다시 본다. 5번 셀프 리뷰 체크리스트. AI 에이전트가 만든 코드는 다른 에이전트나 사람이 한 번 더 본다 | 지적 사항 목록이 나온다 (없으면 없음) |
| 3. 고친다 | 리뷰 지적과 작업 중 발견한 결함을 모두 근본 원인에서 고친다. 새 기능이 필요하면 만들지 말고 보고한다 | 지적 사항이 모두 처리됐다 |
| 4. 테스트한다 | `scripts/check.sh`, 해당하면 직접 실행 (`unswap-cli scan` 등) | 모두 통과, 경고 없음. 시간 · 속도나 재실행에 기대는 테스트는 통과로 치지 않는다 |
| 커밋 | 기능 하나 = 커밋 하나. 루프를 통과한 것만 커밋한다 | pre-push 훅 통과 |
| PR | 모인 커밋을 PR 하나로. 본문에 각 기능과 테스트 결과를 적는다 | 마지막 커밋이 pre-push 훅을 통과한 뒤 squash merge |

- 테스트가 실패한 상태, 리뷰를 건너뛴 상태로는 커밋하지 않는다.
- "커밋이 어느 정도 모이면"의 기준은 3번 브랜치 원칙(1~3일)이다. 3일을 넘기면 끝난 기능까지만 PR로 내고 나머지는 새 브랜치로 옮긴다.

## 6. 버전 · 태그 · 릴리스

- `MAJOR.MINOR.PATCH`. 0.x 동안 minor = 기능 묶음, patch = 수정.
- 테스트 빌드는 `v0.1.0-beta.1` pre-release 태그.
- `CFBundleShortVersionString` = 태그 버전, `CFBundleVersion` = CI 빌드 번호.

릴리스 절차:

1. `.xcode-version`이나 `release.yaml`이 바뀌었으면 태그 전에 `gh workflow run release.yaml -f dry_run=true`로 러너에서 빌드되는지 확인한다.
2. `CHANGELOG.md`의 Unreleased를 새 버전으로 바꾼다. 커밋 `chore(release): v0.1.0`.
3. `git tag -a v0.1.0 -m "v0.1.0"` → `git push origin v0.1.0` (최신 main에서. 훅이 전체 검사를 다시 돌린다).
4. `release.yaml`이 ad-hoc 서명 빌드 → DMG/zip → SHA-256 → GitHub Release.
5. Release 노트 = CHANGELOG의 해당 섹션.
6. 올라간 파일로 README 설치 절차를 처음부터 따라 해 본다.

- 앱이나 CLI 동작이 바뀐 PR을 머지하면 릴리스한다. 문서 · 도구 변경만으로는 하지 않는다. 가능하면 묶어서 낸다 (미서명 빌드는 업데이트마다 설치 허용을 다시 거친다).
- 치명 오탐 수정은 묶지 않고 바로 patch. hotfix 브랜치는 없다.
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

## 9. 작업 흐름

```bash
# 시작: 브랜치와 워크트리를 만들고 원격에도 올린다
git fetch origin
git worktree add -b fix/kotlin-daemon-false-positive .worktrees/kotlin-daemon origin/main
cd .worktrees/kotlin-daemon
git push -u origin fix/kotlin-daemon-false-positive

# 단계마다: 커밋하고 바로 push (pre-push 훅이 전체 검사를 돌린다)
git commit -m "fix(rules): ..." && git push

# 끝: PR → squash merge. main이 검사한 내용과 똑같아졌는지까지 확인한다
gh pr create --fill          # 제목을 Conventional Commits로 다듬는다
./scripts/merge-pr.sh

# 정리: 저장소 루트에서
git worktree remove .worktrees/kotlin-daemon
git branch -D fix/kotlin-daemon-false-positive
git switch main && git pull --ff-only && git fetch --prune   # post-merge 훅이 지식 그래프를 갱신한다
```

main이 앞서 나가면 `git rebase origin/main` 뒤 `git push --force-with-lease`로 올린다 (작업 브랜치만).

클론한 뒤 한 번만: `git config core.hooksPath .githooks`
