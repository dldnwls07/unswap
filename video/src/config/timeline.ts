/**
 * Unswap v0.6.2 Explainer Video — Master Timeline, Captions & SFX Manifest
 *
 * Total rendered output: 1920x1080 @ 30fps, 76.0 seconds (2280 frames).
 * Uses TransitionSeries overlap math:
 *   sum(SCENES.durationInFrames) - (SCENES.length - 1) * TRANSITION_FRAMES === TOTAL_FRAMES
 *   (342 + 342 + 462 + 402 + 402 + 390) - (5 * 12) = 2340 - 60 = 2280
 */

export const FPS = 30;
export const WIDTH = 1920;
export const HEIGHT = 1080;
export const TRANSITION_FRAMES = 12;

export type SceneId =
  | 'hook'
  | 'meet-unswap'
  | 'process-guardian'
  | 'safety-pipeline'
  | 'caches-and-memory'
  | 'cli-and-outro';

export type SceneComponentName =
  | 'Scene01Hook'
  | 'Scene02MeetUnswap'
  | 'Scene03ProcessGuardian'
  | 'Scene04SafetyPipeline'
  | 'Scene05CachesAndMemory'
  | 'Scene06CliAndOutro';

export interface SceneDefinition {
  readonly id: SceneId;
  readonly componentName: SceneComponentName;
  readonly chapterNumber: string;
  readonly title: string;
  readonly titleEn: string;
  /** Global start frame in the final rendered composition (accounting for overlap). */
  readonly startFrame: number;
  /** Sequence duration in frames passed to TransitionSeries.Sequence. */
  readonly durationInFrames: number;
}

export const SCENES: readonly SceneDefinition[] = [
  {
    id: 'hook',
    componentName: 'Scene01Hook',
    chapterNumber: '01',
    title: '사라진 여유 메모리',
    titleEn: 'The Hidden Daemon Problem',
    startFrame: 0,
    durationInFrames: 342, // clean window: 0..330 (11.0s), overlap: 330..342
  },
  {
    id: 'meet-unswap',
    componentName: 'Scene02MeetUnswap',
    chapterNumber: '02',
    title: 'Unswap v0.6.2',
    titleEn: 'Meet Unswap',
    startFrame: 330,
    durationInFrames: 342, // clean window: 342..660 (10.6s), overlap: 660..672
  },
  {
    id: 'process-guardian',
    componentName: 'Scene03ProcessGuardian',
    chapterNumber: '03',
    title: '근거부터 보여주는 프로세스 가디언',
    titleEn: 'Process Guardian & Evidence',
    startFrame: 660,
    durationInFrames: 462, // clean window: 672..1110 (14.6s), overlap: 1110..1122
  },
  {
    id: 'safety-pipeline',
    componentName: 'Scene04SafetyPipeline',
    chapterNumber: '04',
    title: '5단계 안전 파이프라인',
    titleEn: '5-Step Safety Pipeline',
    startFrame: 1110,
    durationInFrames: 402, // clean window: 1122..1500 (12.6s), overlap: 1500..1512
  },
  {
    id: 'caches-and-memory',
    componentName: 'Scene05CachesAndMemory',
    chapterNumber: '05',
    title: '허용 목록 캐시 정리',
    titleEn: 'Allowlisted Developer Caches',
    startFrame: 1500,
    durationInFrames: 402, // clean window: 1512..1890 (12.6s), overlap: 1890..1902
  },
  {
    id: 'cli-and-outro',
    componentName: 'Scene06CliAndOutro',
    chapterNumber: '06',
    title: 'CLI & Claude Code 워크플로우',
    titleEn: 'CLI, Plugin & Outro',
    startFrame: 1890,
    durationInFrames: 390, // clean window: 1902..2280 (12.6s), ends at 2280
  },
] as const;

export const TOTAL_FRAMES = 2280; // 76.0s exact @ 30fps

export interface CaptionCue {
  readonly startFrame: number;
  readonly endFrame: number;
  readonly text: string;
}

/**
 * Single-line bold Korean captions (<= 22 chars, 3-6 words, no trailing period).
 * Rendered centered at bottom safe margin (58px) inside rgba(0,0,0,0.78) pill.
 */
export const CAPTIONS: readonly CaptionCue[] = [
  // Scene 01 — Hook (0..330)
  { startFrame: 12, endFrame: 96, text: '프로젝트 닫아도 남는 프로세스들' },
  { startFrame: 102, endFrame: 198, text: 'Gradle, MCP 백그라운드 데몬' },
  { startFrame: 204, endFrame: 318, text: '조용히 메모리를 점유하고 있습니다' },

  // Scene 02 — Meet Unswap (342..660)
  { startFrame: 350, endFrame: 438, text: 'Unswap v0.6.2을 소개합니다' },
  { startFrame: 446, endFrame: 548, text: '지금 맥의 여유 공간을 되찾으세요' },
  { startFrame: 556, endFrame: 650, text: 'Apple Silicon 메뉴바 앱' },

  // Scene 03 — Process Guardian (672..1110)
  { startFrame: 680, endFrame: 776, text: '정리 전 5가지 근거부터 보여줍니다' },
  { startFrame: 784, endFrame: 882, text: 'Cursor가 남긴 프로세스도 추적하죠' },
  { startFrame: 890, endFrame: 994, text: '자주 다시 뜨면 자동 정리를 멈춥니다' },
  { startFrame: 1002, endFrame: 1100, text: '메모리 내역도 한눈에 확인하세요' },

  // Scene 04 — Safety Pipeline (1122..1500)
  { startFrame: 1130, endFrame: 1228, text: '식별·판단·승인·재검증 5단계' },
  { startFrame: 1236, endFrame: 1328, text: '종료 직전 PID와 시작시각 재확인' },
  { startFrame: 1336, endFrame: 1414, text: 'SIGTERM만, 강제종료 없음' },
  { startFrame: 1422, endFrame: 1492, text: '내 계정만 · 텔레메트리 제로' },

  // Scene 05 — Caches & Memory (1512..1890)
  { startFrame: 1520, endFrame: 1612, text: '검증된 개발 캐시 40개만 허용' },
  { startFrame: 1620, endFrame: 1708, text: '실행 중인 도구의 캐시는 자동 차단' },
  { startFrame: 1716, endFrame: 1800, text: 'rm 대신 휴지통으로 안전 이동' },
  { startFrame: 1808, endFrame: 1882, text: '인증 파일과 ML 모델은 제외' },

  // Scene 06 — CLI & Outro (1902..2280)
  { startFrame: 1906, endFrame: 1992, text: 'CLI와 Claude Code 플러그인' },
  { startFrame: 2000, endFrame: 2092, text: '조회·dry-run 후 이름으로 승인' },
  { startFrame: 2100, endFrame: 2178, text: '대기 메모리 80MB 미만, MIT' },
  { startFrame: 2186, endFrame: 2266, text: 'GitHub에서 지금 만나보세요' },
] as const;

export type SfxType = 'whoosh' | 'click' | 'pop' | 'chime' | 'tick';

export interface SfxCue {
  readonly frame: number;
  readonly type: SfxType;
  /** Subtle normalized volume (0.0 - 1.0). */
  readonly volume: number;
}

/**
 * Sound-design cue sheet (synthesized cleanly via FFmpeg/WebAudio later).
 * Every cue aligns with a visual beat: chapter pops, cursor clicks, spline draws,
 * safety checks, and calm outro chime.
 */
export const SFX_CUES: readonly SfxCue[] = [
  // Scene 01 — Hook
  { frame: 8, type: 'pop', volume: 0.22 },       // Chapter 01 marker
  { frame: 24, type: 'tick', volume: 0.14 },     // Daemon card 1 arrives
  { frame: 48, type: 'tick', volume: 0.14 },     // Daemon card 2 arrives
  { frame: 72, type: 'tick', volume: 0.14 },     // Daemon card 3 arrives
  { frame: 188, type: 'whoosh', volume: 0.22 },  // 3D perspective card fan opens

  // Transition 01 -> 02
  { frame: 330, type: 'whoosh', volume: 0.24 },

  // Scene 02 — Meet Unswap
  { frame: 344, type: 'pop', volume: 0.22 },     // Chapter 02 marker
  { frame: 368, type: 'chime', volume: 0.28 },   // Hero icon squircle reveal
  { frame: 472, type: 'whoosh', volume: 0.20 },  // Dashboard showcase enters
  { frame: 552, type: 'click', volume: 0.30 },   // Cursor click ripple on status memory bar

  // Transition 02 -> 03
  { frame: 660, type: 'whoosh', volume: 0.24 },

  // Scene 03 — Process Guardian
  { frame: 674, type: 'pop', volume: 0.22 },     // Chapter 03 marker
  { frame: 722, type: 'click', volume: 0.28 },   // Focus on Gradle 8.10 + 5-check 근거
  { frame: 816, type: 'click', volume: 0.26 },   // Focus on Cursor가 남김 rows
  { frame: 916, type: 'tick', volume: 0.22 },    // Respawn warning callout highlight
  { frame: 1004, type: 'whoosh', volume: 0.20 }, // Swap to memory-ko breakdown

  // Transition 03 -> 04
  { frame: 1110, type: 'whoosh', volume: 0.24 },

  // Scene 04 — Safety Pipeline
  { frame: 1124, type: 'pop', volume: 0.22 },    // Chapter 04 marker
  { frame: 1152, type: 'tick', volume: 0.18 },   // Node 1: Identify
  { frame: 1180, type: 'tick', volume: 0.18 },   // Node 2: Assess
  { frame: 1208, type: 'tick', volume: 0.18 },   // Node 3: Approve
  { frame: 1236, type: 'tick', volume: 0.20 },   // Node 4: Revalidate
  { frame: 1266, type: 'chime', volume: 0.24 },  // Node 5: SIGTERM only
  { frame: 1368, type: 'pop', volume: 0.18 },    // Invariant pills reveal

  // Transition 04 -> 05
  { frame: 1500, type: 'whoosh', volume: 0.24 },

  // Scene 05 — Caches & Memory
  { frame: 1514, type: 'pop', volume: 0.22 },    // Chapter 05 marker
  { frame: 1564, type: 'click', volume: 0.28 },  // Click Xcode DerivedData green callout
  { frame: 1644, type: 'tick', volume: 0.24 },   // Highlight red Gradle Wrapper blocked row
  { frame: 1732, type: 'click', volume: 0.26 },  // Highlight Trash recovery & 4 safety checks
  { frame: 1812, type: 'pop', volume: 0.20 },    // Excluded paths (.ssh/.npmrc/huggingface) card

  // Transition 05 -> 06
  { frame: 1890, type: 'whoosh', volume: 0.24 },

  // Scene 06 — CLI & Outro
  { frame: 1904, type: 'pop', volume: 0.22 },    // Chapter 06 marker
  { frame: 1940, type: 'tick', volume: 0.16 },   // Terminal command typed / revealed
  { frame: 2020, type: 'tick', volume: 0.18 },   // Skill step: read -> dry-run -> approve
  { frame: 2108, type: 'pop', volume: 0.20 },    // Spec pills arrive
  { frame: 2168, type: 'chime', volume: 0.32 },  // Hero outro icon & GitHub CTA settle
] as const;

/** Convenience helper returning the scene active at a given global frame. */
export function getSceneAtFrame(frame: number): SceneDefinition {
  for (let i = SCENES.length - 1; i >= 0; i -= 1) {
    if (frame >= SCENES[i].startFrame) {
      return SCENES[i];
    }
  }
  return SCENES[0];
}
