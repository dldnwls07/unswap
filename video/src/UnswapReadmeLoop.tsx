import React from 'react';
import {
  CheckCircle2,
  Cpu,
  Eye,
  FolderLock,
  Lock,
  ScanSearch,
  ShieldAlert,
  ShieldCheck,
  Terminal,
  Trash2,
  UserCheck,
  X,
} from 'lucide-react';
import {
  AbsoluteFill,
  Easing,
  Img,
  interpolate,
  Sequence,
  staticFile,
  useCurrentFrame,
} from 'remotion';
import {
  BackgroundStage,
  CalloutOverlay,
  MacWindowFrame,
  ShowcaseCard,
  SplineConnector,
} from './components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  MOTION,
  PRODUCT,
  RADII,
  STAGE,
  UNSWAP_TONE,
  UNSWAP_TONE_LIGHT,
} from './design/theme';

export const README_LOOP_WIDTH = 1280;
export const README_LOOP_HEIGHT = 720;
export const README_LOOP_FPS = 30;
export const README_LOOP_FRAMES = 360;

export type ReadmeLoopLocale = 'ko' | 'en';

export interface UnswapReadmeLoopProps {
  readonly locale?: ReadmeLoopLocale;
}

interface LoopCopy {
  readonly heroHeadlineTop: string;
  readonly heroHeadlineBottom: string;
  readonly heroSubtitle: string;
  readonly heroPills: readonly [string, string, string];
  readonly processEyebrow: string;
  readonly processHeader: string;
  readonly processBreadcrumb: string;
  readonly processTitleTop: string;
  readonly processTitleBottom: string;
  readonly processChip: string;
  readonly processChipMetric: string;
  readonly processCalloutCursor: string;
  readonly processCalloutEvidence: string;
  readonly processEvidenceTarget: { readonly x: number; readonly y: number; readonly w: number; readonly h: number };
  readonly processItems: readonly {
    readonly title: string;
    readonly detail: string;
    readonly tone: 'safe' | 'caution' | 'protected';
  }[];
  readonly processFooter: string;
  readonly processImg: string;
  readonly processAlt: string;
  readonly pipelineEyebrow: string;
  readonly pipelineTitle: string;
  readonly pipelineNodes: readonly {
    readonly step: string;
    readonly title: string;
    readonly sub: string;
    readonly accent: 'blue' | 'amber' | 'green';
  }[];
  readonly blockedUnknownTitle: string;
  readonly blockedUnknownSub: string;
  readonly blockedSigkillTitle: string;
  readonly blockedSigkillSub: string;
  readonly uidGuardTitle: string;
  readonly uidGuardSub: string;
  readonly pipelineFooter: string;
  readonly cacheEyebrow: string;
  readonly cacheHeader: string;
  readonly cacheBreadcrumb: string;
  readonly cacheTitleTop: string;
  readonly cacheTitleBottom: string;
  readonly cacheChip: string;
  readonly cacheChipMetric: string;
  readonly cacheCalloutBlocked: string;
  readonly cacheCalloutTrash: string;
  readonly cacheTrashTarget: { readonly x: number; readonly y: number; readonly w: number; readonly h: number };
  readonly cacheButtonTarget: { readonly x: number; readonly y: number; readonly w: number; readonly h: number };
  readonly cacheItems: readonly {
    readonly title: string;
    readonly detail: string;
    readonly tone: 'safe' | 'critical' | 'protected';
  }[];
  readonly cacheFooter: string;
  readonly cacheImg: string;
  readonly cacheAlt: string;
}

const COPY: Record<ReadmeLoopLocale, LoopCopy> = {
  ko: {
    heroHeadlineTop: '지금 쓰고 있는 맥의 메모리',
    heroHeadlineBottom: '여유 공간을 되찾으세요',
    heroSubtitle: '방치된 개발 프로세스와 캐시를 판정 근거와 함께 보여주고 안전하게 정리합니다',
    heroPills: ['macOS 15+ · arm64', 'Zero Telemetry', 'MIT'],
    processEyebrow: '01 · PROCESS GUARDIAN',
    processHeader: '개발 프로세스',
    processBreadcrumb: 'macOS · v0.6.2',
    processTitleTop: '근거 5가지를 확인하고',
    processTitleBottom: '안전하게 정리합니다',
    processChip: 'Cursor가 남김',
    processChipMetric: '2개 · 139 MB',
    processCalloutCursor: 'Cursor가 남김',
    processCalloutEvidence: '판정 근거 5가지',
    processEvidenceTarget: { x: 0.654, y: 0.464, w: 0.326, h: 0.168 },
    processItems: [
      {
        title: '5가지 판정 근거',
        detail: 'CPU · 디스크 · 클라이언트 · 빌드 · 포트 확인',
        tone: 'safe',
      },
      {
        title: 'Cursor가 남김',
        detail: '남긴 앱을 실행 중 메모리에서 추적 (표시 전용)',
        tone: 'caution',
      },
      {
        title: 'Gradle 8/9 · Kotlin 2.x · 고아 MCP',
        detail: 'Node · Python은 탐지 전용으로 안전하게 보호',
        tone: 'protected',
      },
    ],
    processFooter: '90s quiet window · getuid() only',
    processImg: ASSETS.processesKo,
    processAlt: 'Unswap 개발 프로세스 화면',
    pipelineEyebrow: '02 · SAFETY PIPELINE',
    pipelineTitle: '5단계 안전 파이프라인 — 확인 없이 멈추지 않습니다',
    pipelineNodes: [
      { step: '01', title: 'Identify', sub: '식별 · PID / argv', accent: 'blue' },
      { step: '02', title: 'Assess', sub: '판단 · 90s 대기', accent: 'amber' },
      { step: '03', title: 'Approve', sub: '승인 · 근거 먼저', accent: 'blue' },
      { step: '04', title: 'Revalidate', sub: '재검증 · startMicros', accent: 'amber' },
      { step: '05', title: 'SIGTERM only', sub: '10s 유예 종료', accent: 'green' },
    ],
    blockedUnknownTitle: 'Unknown 차단',
    blockedUnknownSub: '미분류 프로세스 종료 불가',
    blockedSigkillTitle: 'SIGKILL 없음',
    blockedSigkillSub: 'SIGTERM 외 강제 종료 금지',
    uidGuardTitle: '현재 사용자(UID)만',
    uidGuardSub: '환경 변수 · 인증 파일 미열람',
    pipelineFooter: 'fileprivate safety tokens · single kill path · SwiftLint enforced',
    cacheEyebrow: '03 · DEVELOPER CACHES',
    cacheHeader: '캐시',
    cacheBreadcrumb: '40 Roots · Trash Only',
    cacheTitleTop: '허용된 캐시만 골라',
    cacheTitleBottom: '휴지통으로 이동합니다',
    cacheChip: 'Xcode DerivedData',
    cacheChipMetric: '674.2 MB 안전',
    cacheCalloutBlocked: '삭제 차단됨',
    cacheCalloutTrash: '휴지통 복구',
    cacheTrashTarget: { x: 0.656, y: 0.526, w: 0.326, h: 0.072 },
    cacheButtonTarget: { x: 0.668, y: 0.941, w: 0.132, h: 0.042 },
    cacheItems: [
      {
        title: '40개 허용 목록',
        detail: 'ML 모델 · 자격 증명 경로는 기본 제외',
        tone: 'safe',
      },
      {
        title: '실행 중 도구 차단',
        detail: 'Gradle · Xcode 실행 중이면 자동 차단',
        tone: 'critical',
      },
      {
        title: '휴지통 이동 (복원 가능)',
        detail: '영구 삭제(rm) 대신 macOS 휴지통으로',
        tone: 'protected',
      },
    ],
    cacheFooter: 'No symlinks · Trash only · Manual cleanup',
    cacheImg: ASSETS.cachesKo,
    cacheAlt: 'Unswap 개발자 캐시 화면',
  },
  en: {
    heroHeadlineTop: 'Get your headroom back',
    heroHeadlineBottom: 'on the Mac you actually have',
    heroSubtitle: 'Spot idle dev daemons and runaway caches with verified evidence before cleanup',
    heroPills: ['macOS 15+ · arm64', 'Zero Telemetry', 'MIT'],
    processEyebrow: '01 · PROCESS GUARDIAN',
    processHeader: 'Development processes',
    processBreadcrumb: 'macOS · v0.6.2',
    processTitleTop: '5 verified checks',
    processTitleBottom: 'before any cleanup',
    processChip: 'Left by Cursor',
    processChipMetric: '2 procs · 139 MB',
    processCalloutCursor: 'Left by Cursor',
    processCalloutEvidence: '5 Verified Checks',
    processEvidenceTarget: { x: 0.654, y: 0.486, w: 0.326, h: 0.162 },
    processItems: [
      {
        title: '5 Verified Checks',
        detail: 'CPU · disk · clients · builds · listening ports',
        tone: 'safe',
      },
      {
        title: 'Left by Cursor',
        detail: 'In-memory app attribution while Unswap runs',
        tone: 'caution',
      },
      {
        title: 'Gradle 8/9 · Kotlin 2.x · Orphan MCP',
        detail: 'Node.js & Python stay detect-only and untouched',
        tone: 'protected',
      },
    ],
    processFooter: '90s quiet window · getuid() only',
    processImg: 'assets/processes-en.png',
    processAlt: 'Unswap development processes view',
    pipelineEyebrow: '02 · SAFETY PIPELINE',
    pipelineTitle: '5-step safety pipeline — never stops blindly',
    pipelineNodes: [
      { step: '01', title: 'Identify', sub: 'PID + argv only', accent: 'blue' },
      { step: '02', title: 'Assess', sub: '90s quiet window', accent: 'amber' },
      { step: '03', title: 'Approve', sub: 'Reason shown first', accent: 'blue' },
      { step: '04', title: 'Revalidate', sub: 'PID + startMicros', accent: 'amber' },
      { step: '05', title: 'SIGTERM only', sub: '10s graceful stop', accent: 'green' },
    ],
    blockedUnknownTitle: 'Unknown Blocked',
    blockedUnknownSub: 'Unclassified never stopped',
    blockedSigkillTitle: 'No SIGKILL',
    blockedSigkillSub: 'Graceful SIGTERM only',
    uidGuardTitle: 'Current UID Only',
    uidGuardSub: 'No env vars or auth reads',
    pipelineFooter: 'fileprivate safety tokens · single kill path · SwiftLint enforced',
    cacheEyebrow: '03 · DEVELOPER CACHES',
    cacheHeader: 'Caches',
    cacheBreadcrumb: '40 Roots · Trash Only',
    cacheTitleTop: 'Allowlisted caches,',
    cacheTitleBottom: 'restorable from Trash',
    cacheChip: 'Xcode DerivedData',
    cacheChipMetric: '674.2 MB safe',
    cacheCalloutBlocked: 'Blocked',
    cacheCalloutTrash: 'Trash Recovery',
    cacheTrashTarget: { x: 0.656, y: 0.556, w: 0.326, h: 0.074 },
    cacheButtonTarget: { x: 0.668, y: 0.941, w: 0.144, h: 0.042 },
    cacheItems: [
      {
        title: '40 Allowlist Caches',
        detail: 'ML models & credentials excluded by default',
        tone: 'safe',
      },
      {
        title: 'Owner-Active Guard',
        detail: 'Blocked while Gradle or Xcode is running',
        tone: 'critical',
      },
      {
        title: 'Trash Recovery (No rm)',
        detail: 'Moves to macOS Trash instead of deletion',
        tone: 'protected',
      },
    ],
    cacheFooter: 'No symlinks · Trash only · Manual cleanup',
    cacheImg: 'assets/caches-en.png',
    cacheAlt: 'Unswap developer caches view',
  },
};

function useBeatEnvelope(duration: number, fadeIn = 14, fadeOut = 14): {
  opacity: number;
  translateY: number;
} {
  const frame = useCurrentFrame();
  const enter = interpolate(frame, [0, fadeIn], [0, 1], {
    easing: Easing.bezier(...MOTION.easeOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const exit = interpolate(frame, [duration - fadeOut, duration], [1, 0], {
    easing: Easing.bezier(...MOTION.easeInOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  return {
    opacity: enter * exit,
    translateY: (1 - enter) * 16 - (1 - exit) * 10,
  };
}

/**
 * Beat 1: Centered hero card.
 * Guaranteed exact rest state (opacity=1, scale=1, translateY=0) on f0..58 AND f354..359
 * so the 12.0s loop wraps cleanly with zero jump.
 */
const HeroBeat: React.FC<{ readonly copy: LoopCopy }> = ({ copy }) => {
  const frame = useCurrentFrame();

  let opacity = 1;
  let scale = 1;
  let translateY = 0;

  if (frame >= 58 && frame < 74) {
    const t = interpolate(frame, [58, 74], [0, 1], {
      easing: Easing.bezier(...MOTION.easeInOut),
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });
    opacity = 1 - t;
    scale = 1 - 0.025 * t;
    translateY = -12 * t;
  } else if (frame >= 74 && frame < 336) {
    return null;
  } else if (frame >= 336 && frame < 354) {
    const t = interpolate(frame, [336, 354], [0, 1], {
      easing: Easing.bezier(...MOTION.easeOut),
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });
    opacity = t;
    scale = 0.975 + 0.025 * t;
    translateY = 14 * (1 - t);
  }

  return (
    <AbsoluteFill
      style={{
        alignItems: 'center',
        justifyContent: 'center',
        padding: '44px 72px',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0) scale(${scale})`,
        transformOrigin: 'center center',
      }}
    >
      {/* Subtle emerald halo + soft dark text shield behind hero block */}
      <div
        style={{
          position: 'absolute',
          width: 460,
          height: 460,
          top: '50%',
          left: '50%',
          transform: 'translate(-50%, -62%)',
          background:
            'radial-gradient(circle, rgba(102, 217, 143, 0.22) 0%, rgba(12, 59, 40, 0.08) 46%, rgba(0, 0, 0, 0) 74%)',
          pointerEvents: 'none',
        }}
      />
      <div
        style={{
          position: 'absolute',
          width: 980,
          height: 360,
          top: '56%',
          left: '50%',
          transform: 'translate(-50%, -32%)',
          background:
            'radial-gradient(ellipse 68% 60% at 50% 50%, rgba(0, 0, 0, 0.72) 0%, rgba(0, 0, 0, 0.42) 52%, rgba(0, 0, 0, 0) 100%)',
          pointerEvents: 'none',
        }}
      />

      <div
        style={{
          position: 'relative',
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'center',
          textAlign: 'center',
          maxWidth: 1020,
        }}
      >
        {/* Product version badge */}
        <div
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 10,
            padding: '8px 18px',
            borderRadius: RADII.pill,
            backgroundColor: 'rgba(14, 14, 16, 0.86)',
            border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.36)}`,
            marginBottom: 28,
          }}
        >
          <span
            style={{
              width: 9,
              height: 9,
              borderRadius: '50%',
              backgroundColor: UNSWAP_TONE.safe,
              boxShadow: `0 0 12px ${hexAlpha(UNSWAP_TONE.safe, 0.85)}`,
            }}
          />
          <span
            style={{
              fontFamily: FONTS.mono,
              fontSize: 18,
              fontWeight: 700,
              color: STAGE.textPrimary,
              letterSpacing: '0.01em',
            }}
          >
            {PRODUCT.name} {PRODUCT.version}
          </span>
        </div>

        {/* High-res squircle icon */}
        <div
          style={{
            width: 148,
            height: 148,
            borderRadius: Math.round(148 * RADII.iconSquircleRatio),
            overflow: 'hidden',
            boxShadow:
              '0 24px 64px rgba(0, 0, 0, 0.72), 0 0 0 1px rgba(102, 217, 143, 0.30), 0 0 48px rgba(102, 217, 143, 0.16)',
            marginBottom: 34,
            flexShrink: 0,
          }}
        >
          <Img
            src={staticFile(ASSETS.heroIcon)}
            alt="Unswap app icon"
            style={{ width: '100%', height: '100%', display: 'block', objectFit: 'cover' }}
          />
        </div>

        {/* Bold headline */}
        <h1
          style={{
            margin: 0,
            fontFamily: FONTS.sans,
            fontSize: 54,
            lineHeight: 1.18,
            fontWeight: 800,
            letterSpacing: '-0.03em',
            color: STAGE.textPrimary,
            wordBreak: 'keep-all',
            textShadow: '0 6px 28px rgba(0, 0, 0, 0.65)',
          }}
        >
          {copy.heroHeadlineTop}
          <br />
          <span style={{ color: UNSWAP_TONE.safe }}>{copy.heroHeadlineBottom}</span>
        </h1>

        <p
          style={{
            margin: '20px 0 34px',
            fontFamily: FONTS.sans,
            fontSize: 22,
            lineHeight: 1.4,
            fontWeight: 500,
            letterSpacing: '-0.01em',
            color: STAGE.textSecondary,
            wordBreak: 'keep-all',
          }}
        >
          {copy.heroSubtitle}
        </p>

        {/* 3 calm pill tags */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 14, flexWrap: 'nowrap' }}>
          {copy.heroPills.map((pill, idx) => (
            <div
              key={pill}
              style={{
                padding: '11px 22px',
                borderRadius: RADII.pill,
                backgroundColor:
                  idx === 0 ? hexAlpha(UNSWAP_TONE.safe, 0.12) : 'rgba(20, 20, 24, 0.92)',
                border:
                  idx === 0
                    ? `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.42)}`
                    : '1px solid rgba(255, 255, 255, 0.18)',
                color: idx === 0 ? UNSWAP_TONE.safe : STAGE.textPrimary,
                fontFamily: FONTS.mono,
                fontSize: 17,
                fontWeight: 700,
                letterSpacing: '0.01em',
                whiteSpace: 'nowrap',
              }}
            >
              {pill}
            </div>
          ))}
        </div>
      </div>
    </AbsoluteFill>
  );
};

const SummaryPanel: React.FC<{
  readonly eyebrow: string;
  readonly eyebrowTone: string;
  readonly titleTop: string;
  readonly titleBottom: string;
  readonly chipLabel: string;
  readonly chipMetric: string;
  readonly chipTone: string;
  readonly items: readonly {
    readonly title: string;
    readonly detail: string;
    readonly tone: 'safe' | 'caution' | 'critical' | 'protected';
  }[];
  readonly footer: string;
  readonly mode: 'process' | 'cache';
}> = ({
  eyebrow,
  eyebrowTone,
  titleTop,
  titleBottom,
  chipLabel,
  chipMetric,
  chipTone,
  items,
  footer,
  mode,
}) => {
  const frame = useCurrentFrame();

  return (
    <div
      style={{
        width: 472,
        height: 636,
        borderRadius: RADII.showcase,
        backgroundColor: STAGE.darkSurface,
        border: '1px solid rgba(255, 255, 255, 0.14)',
        boxShadow: '0 28px 72px rgba(0, 0, 0, 0.72)',
        padding: '32px 30px',
        boxSizing: 'border-box',
        display: 'flex',
        flexDirection: 'column',
        justifyContent: 'space-between',
        position: 'relative',
        overflow: 'hidden',
      }}
    >
      {/* Top subtle highlight line */}
      <div
        style={{
          position: 'absolute',
          top: 0,
          left: '14%',
          right: '14%',
          height: 1,
          background: `linear-gradient(90deg, rgba(255,255,255,0) 0%, ${hexAlpha(eyebrowTone, 0.55)} 50%, rgba(255,255,255,0) 100%)`,
          pointerEvents: 'none',
        }}
      />

      <div>
        {/* Eyebrow pill */}
        <div
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 8,
            padding: '7px 14px',
            borderRadius: RADII.pill,
            backgroundColor: hexAlpha(eyebrowTone, 0.14),
            border: `1px solid ${hexAlpha(eyebrowTone, 0.36)}`,
            marginBottom: 20,
          }}
        >
          <span
            style={{
              width: 8,
              height: 8,
              borderRadius: '50%',
              backgroundColor: eyebrowTone,
            }}
          />
          <span
            style={{
              fontFamily: FONTS.mono,
              fontSize: 13,
              fontWeight: 700,
              color: eyebrowTone,
              letterSpacing: '0.04em',
              whiteSpace: 'nowrap',
            }}
          >
            {eyebrow}
          </span>
        </div>

        {/* Bold heading */}
        <h2
          style={{
            margin: 0,
            fontFamily: FONTS.sans,
            fontSize: 34,
            lineHeight: 1.22,
            fontWeight: 800,
            letterSpacing: '-0.025em',
            color: STAGE.textPrimary,
            wordBreak: 'keep-all',
          }}
        >
          {titleTop}
          <br />
          {titleBottom}
        </h2>

        {/* Highlight metric pill */}
        <div
          style={{
            marginTop: 22,
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            width: '100%',
            padding: '12px 16px',
            borderRadius: RADII.tile,
            backgroundColor: hexAlpha(chipTone, 0.12),
            border: `1px solid ${hexAlpha(chipTone, 0.38)}`,
            boxSizing: 'border-box',
          }}
        >
          <span
            style={{
              fontFamily: FONTS.sans,
              fontSize: 18,
              fontWeight: 700,
              color: chipTone,
              whiteSpace: 'nowrap',
            }}
          >
            {chipLabel}
          </span>
          <span
            style={{
              fontFamily: FONTS.mono,
              fontSize: 17,
              fontWeight: 700,
              color: STAGE.textPrimary,
              fontVariantNumeric: 'tabular-nums',
              whiteSpace: 'nowrap',
            }}
          >
            {chipMetric}
          </span>
        </div>

        {/* 3 crisp bullet rows */}
        <div style={{ marginTop: 26, display: 'flex', flexDirection: 'column', gap: 18 }}>
          {items.map((item, idx) => {
            const delay = 10 + idx * 8;
            const reveal = interpolate(frame, [delay, delay + 14], [0, 1], {
              easing: Easing.bezier(...MOTION.easeOut),
              extrapolateLeft: 'clamp',
              extrapolateRight: 'clamp',
            });
            const color =
              item.tone === 'safe'
                ? UNSWAP_TONE.safe
                : item.tone === 'caution'
                  ? UNSWAP_TONE.caution
                  : item.tone === 'critical'
                    ? UNSWAP_TONE.critical
                    : UNSWAP_TONE.protected;

            const Icon =
              mode === 'process'
                ? idx === 0
                  ? CheckCircle2
                  : idx === 1
                    ? Eye
                    : Cpu
                : idx === 0
                  ? FolderLock
                  : idx === 1
                    ? ShieldAlert
                    : Trash2;

            return (
              <div
                key={item.title}
                style={{
                  display: 'flex',
                  alignItems: 'flex-start',
                  gap: 14,
                  opacity: 0.25 + 0.75 * reveal,
                  transform: `translate3d(${(1 - reveal) * 10}px, 0, 0)`,
                }}
              >
                <div
                  style={{
                    width: 40,
                    height: 40,
                    borderRadius: 12,
                    backgroundColor: hexAlpha(color, 0.14),
                    border: `1px solid ${hexAlpha(color, 0.34)}`,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    flexShrink: 0,
                    marginTop: 2,
                  }}
                >
                  <Icon size={20} color={color} strokeWidth={2.2} />
                </div>
                <div style={{ minWidth: 0 }}>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 21,
                      lineHeight: 1.24,
                      fontWeight: 700,
                      color: STAGE.textPrimary,
                      letterSpacing: '-0.015em',
                      wordBreak: 'keep-all',
                    }}
                  >
                    {item.title}
                  </div>
                  <div
                    style={{
                      marginTop: 4,
                      fontFamily: FONTS.sans,
                      fontSize: 16,
                      lineHeight: 1.35,
                      fontWeight: 500,
                      color: STAGE.textSecondary,
                      wordBreak: 'keep-all',
                    }}
                  >
                    {item.detail}
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      </div>

      {/* Footer note */}
      <div
        style={{
          paddingTop: 16,
          borderTop: '1px solid rgba(255, 255, 255, 0.10)',
          fontFamily: FONTS.mono,
          fontSize: 14,
          fontWeight: 600,
          color: STAGE.textMuted,
          letterSpacing: '0.01em',
          whiteSpace: 'nowrap',
        }}
      >
        {footer}
      </div>
    </div>
  );
};

/** Beat 2: Process Guardian showcase + right summary card (local 0..104). */
const ProcessesBeat: React.FC<{ readonly copy: LoopCopy; readonly duration: number }> = ({
  copy,
  duration,
}) => {
  const { opacity, translateY } = useBeatEnvelope(duration, 14, 16);

  return (
    <AbsoluteFill
      style={{
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0)`,
      }}
    >
      <div style={{ display: 'flex', alignItems: 'center', gap: 28, width: 1168 }}>
        <ShowcaseCard
          variant="emerald"
          width={668}
          height={636}
          padding={18}
          enterDelay={0}
          enterDuration={14}
          headerLeft={
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 10 }}>
              <span
                style={{
                  width: 9,
                  height: 9,
                  borderRadius: '50%',
                  backgroundColor: UNSWAP_TONE.safe,
                }}
              />
              <span
                style={{
                  fontFamily: FONTS.sans,
                  fontSize: 18,
                  fontWeight: 700,
                  color: STAGE.textPrimary,
                }}
              >
                {copy.processHeader}
              </span>
            </div>
          }
          breadcrumb={copy.processBreadcrumb}
        >
          <div
            style={{
              flex: 1,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            <MacWindowFrame
              src={copy.processImg}
              width={600}
              alt={copy.processAlt}
              borderRadius={12}
              shadow={false}
            >
              <CalloutOverlay
                target={{ x: 0.270, y: 0.331, w: 0.369, h: 0.105 }}
                tone="caution"
                startFrame={10}
                glideDuration={16}
                cursorFrom={{ x: 0.50, y: 0.20 }}
                label={copy.processCalloutCursor}
                labelPosition="bottom"
                borderRadius={8}
              />
              <CalloutOverlay
                target={copy.processEvidenceTarget}
                tone="safe"
                startFrame={26}
                glideDuration={12}
                showCursor={false}
                label={copy.processCalloutEvidence}
                labelPosition="top"
                borderRadius={8}
              />
            </MacWindowFrame>
          </div>
        </ShowcaseCard>

        <SummaryPanel
          eyebrow={copy.processEyebrow}
          eyebrowTone={UNSWAP_TONE.safe}
          titleTop={copy.processTitleTop}
          titleBottom={copy.processTitleBottom}
          chipLabel={copy.processChip}
          chipMetric={copy.processChipMetric}
          chipTone={UNSWAP_TONE.caution}
          items={copy.processItems}
          footer={copy.processFooter}
          mode="process"
        />
      </div>
    </AbsoluteFill>
  );
};

/** Beat 3: High-contrast light #FFFFFF 5-step safety pipeline diagram (local 0..104). */
const PipelineBeat: React.FC<{ readonly copy: LoopCopy; readonly duration: number }> = ({
  copy,
  duration,
}) => {
  const frame = useCurrentFrame();
  const { opacity, translateY } = useBeatEnvelope(duration, 14, 16);

  // Diagram layout inside 1168 x 616 card
  const cardW = 1168;
  const cardH = 616;
  const nodeW = 176;
  const nodeH = 148;
  const nodeGap = 42;
  const startX = (cardW - (5 * nodeW + 4 * nodeGap)) / 2; // 60px
  const baseRowY = 208;
  const yOffsets = [0, -18, 0, -18, 0] as const;

  const nodeCenters = copy.pipelineNodes.map((_, i) => ({
    left: startX + i * (nodeW + nodeGap),
    top: baseRowY + yOffsets[i],
    cx: startX + i * (nodeW + nodeGap) + nodeW / 2,
    cy: baseRowY + yOffsets[i] + nodeH / 2,
  }));

  const chipW = 314;
  const chipH = 92;
  const chipGap = 36;
  const chipsStartX = (cardW - (3 * chipW + 2 * chipGap)) / 2; // 77px
  const chipY = 446;

  const accentHex = (accent: 'blue' | 'amber' | 'green'): string =>
    accent === 'green'
      ? UNSWAP_TONE_LIGHT.safe
      : accent === 'amber'
        ? UNSWAP_TONE_LIGHT.caution
        : UNSWAP_TONE_LIGHT.protected;

  const nodeIcons = [ScanSearch, ShieldAlert, UserCheck, ShieldCheck, Terminal] as const;

  return (
    <AbsoluteFill
      style={{
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0)`,
      }}
    >
      <div
        style={{
          position: 'relative',
          width: cardW,
          height: cardH,
          borderRadius: 28,
          backgroundColor: STAGE.lightSurface,
          border: '1px solid rgba(0, 0, 0, 0.08)',
          boxShadow: '0 28px 80px rgba(0, 0, 0, 0.62)',
          overflow: 'hidden',
          boxSizing: 'border-box',
        }}
      >
        {/* Subtle technical dot grid inside light card */}
        <div
          style={{
            position: 'absolute',
            inset: 0,
            backgroundImage: 'radial-gradient(rgba(17, 17, 19, 0.07) 1.2px, transparent 1.2px)',
            backgroundSize: '26px 26px',
            pointerEvents: 'none',
          }}
        />

        {/* Header */}
        <div
          style={{
            position: 'absolute',
            top: 40,
            left: 52,
            right: 52,
            display: 'flex',
            alignItems: 'flex-start',
            justifyContent: 'space-between',
          }}
        >
          <div>
            <div
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 8,
                padding: '6px 14px',
                borderRadius: RADII.pill,
                backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.10),
                border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.28)}`,
                marginBottom: 14,
              }}
            >
              <span
                style={{
                  width: 8,
                  height: 8,
                  borderRadius: '50%',
                  backgroundColor: UNSWAP_TONE_LIGHT.safe,
                }}
              />
              <span
                style={{
                  fontFamily: FONTS.mono,
                  fontSize: 13,
                  fontWeight: 700,
                  color: UNSWAP_TONE_LIGHT.safe,
                  letterSpacing: '0.04em',
                }}
              >
                {copy.pipelineEyebrow}
              </span>
            </div>
            <h2
              style={{
                margin: 0,
                fontFamily: FONTS.sans,
                fontSize: 36,
                lineHeight: 1.18,
                fontWeight: 800,
                letterSpacing: '-0.025em',
                color: STAGE.lightTextPrimary,
                wordBreak: 'keep-all',
              }}
            >
              {copy.pipelineTitle}
            </h2>
          </div>

          <div
            style={{
              padding: '9px 16px',
              borderRadius: RADII.pill,
              backgroundColor: STAGE.lightSurfaceSoft,
              border: '1px solid rgba(0, 0, 0, 0.12)',
              fontFamily: FONTS.mono,
              fontSize: 15,
              fontWeight: 700,
              color: STAGE.lightTextSecondary,
              whiteSpace: 'nowrap',
              marginTop: 6,
            }}
          >
            SignalTerminator.swift
          </div>
        </div>

        {/* Animated curved Bezier SplineConnectors between nodes */}
        {copy.pipelineNodes.slice(0, 4).map((_, i) => {
          const from = { x: nodeCenters[i].left + nodeW, y: nodeCenters[i].cy };
          const to = { x: nodeCenters[i + 1].left, y: nodeCenters[i + 1].cy };
          const color = i === 3 ? UNSWAP_TONE_LIGHT.safe : UNSWAP_TONE_LIGHT.protected;
          return (
            <SplineConnector
              key={`flow-${i}`}
              from={from}
              to={to}
              orientation="horizontal"
              color={color}
              strokeWidth={2.5}
              delay={10 + i * 7}
              duration={14}
              showTravelDot
              travelDotRadius={3.8}
              travelPeriod={46}
              arrowHead
              svgWidth={cardW}
              svgHeight={cardH}
            />
          );
        })}

        {/* Dashed red blocked branches down to exception chips */}
        <SplineConnector
          from={{ x: nodeCenters[1].cx, y: nodeCenters[1].top + nodeH }}
          to={{ x: chipsStartX + chipW / 2, y: chipY }}
          cp1={{ x: nodeCenters[1].cx, y: nodeCenters[1].top + nodeH + 54 }}
          cp2={{ x: chipsStartX + chipW / 2, y: chipY - 54 }}
          color={UNSWAP_TONE_LIGHT.critical}
          strokeWidth={2.5}
          dashed
          dashPattern="7 6"
          delay={26}
          duration={16}
          showEndpoints
          svgWidth={cardW}
          svgHeight={cardH}
        />
        <SplineConnector
          from={{ x: nodeCenters[3].cx, y: nodeCenters[3].top + nodeH }}
          to={{ x: chipsStartX + chipW + chipGap + chipW / 2, y: chipY }}
          cp1={{ x: nodeCenters[3].cx, y: nodeCenters[3].top + nodeH + 54 }}
          cp2={{ x: chipsStartX + chipW + chipGap + chipW / 2, y: chipY - 54 }}
          color={UNSWAP_TONE_LIGHT.critical}
          strokeWidth={2.5}
          dashed
          dashPattern="7 6"
          delay={34}
          duration={16}
          showEndpoints
          svgWidth={cardW}
          svgHeight={cardH}
        />
        <SplineConnector
          from={{ x: nodeCenters[4].cx, y: nodeCenters[4].top + nodeH }}
          to={{ x: chipsStartX + 2 * (chipW + chipGap) + chipW / 2, y: chipY }}
          cp1={{ x: nodeCenters[4].cx, y: nodeCenters[4].top + nodeH + 54 }}
          cp2={{ x: chipsStartX + 2 * (chipW + chipGap) + chipW / 2, y: chipY - 54 }}
          color={UNSWAP_TONE_LIGHT.safe}
          strokeWidth={2.5}
          dashed
          dashPattern="7 6"
          delay={40}
          duration={16}
          showEndpoints
          svgWidth={cardW}
          svgHeight={cardH}
        />

        {/* 5 Pipeline Nodes */}
        {copy.pipelineNodes.map((node, i) => {
          const pos = nodeCenters[i];
          const color = accentHex(node.accent);
          const Icon = nodeIcons[i];
          const delay = 6 + i * 6;
          const reveal = interpolate(frame, [delay, delay + 14], [0, 1], {
            easing: Easing.bezier(...MOTION.easeOut),
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
          });
          const isFinal = i === 4;

          return (
            <div
              key={node.step}
              style={{
                position: 'absolute',
                left: pos.left,
                top: pos.top,
                width: nodeW,
                height: nodeH,
                borderRadius: 20,
                backgroundColor: isFinal ? '#EEF8F2' : '#FFFFFF',
                border: isFinal
                  ? `2px solid ${UNSWAP_TONE_LIGHT.safe}`
                  : `1.5px solid ${hexAlpha(color, 0.32)}`,
                boxShadow: isFinal
                  ? `0 16px 36px ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.22)}`
                  : '0 12px 28px rgba(17, 17, 19, 0.08)',
                padding: '18px 16px',
                boxSizing: 'border-box',
                display: 'flex',
                flexDirection: 'column',
                justifyContent: 'space-between',
                opacity: reveal,
                transform: `translate3d(0, ${(1 - reveal) * 14}px, 0) scale(${0.96 + 0.04 * reveal})`,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <div
                  style={{
                    width: 38,
                    height: 38,
                    borderRadius: 11,
                    backgroundColor: hexAlpha(color, 0.12),
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  <Icon size={20} color={color} strokeWidth={2.3} />
                </div>
                <span
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 14,
                    fontWeight: 800,
                    color,
                  }}
                >
                  {node.step}
                </span>
              </div>

              <div>
                <div
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 21,
                    fontWeight: 800,
                    color: STAGE.lightTextPrimary,
                    letterSpacing: '-0.02em',
                    lineHeight: 1.15,
                  }}
                >
                  {node.title}
                </div>
                <div
                  style={{
                    marginTop: 5,
                    fontFamily: FONTS.sans,
                    fontSize: 14,
                    fontWeight: 600,
                    color: STAGE.lightTextSecondary,
                    whiteSpace: 'nowrap',
                  }}
                >
                  {node.sub}
                </div>
              </div>
            </div>
          );
        })}

        {/* Detached Blocked / Guard chips */}
        {[
          {
            title: copy.blockedUnknownTitle,
            sub: copy.blockedUnknownSub,
            tone: UNSWAP_TONE_LIGHT.critical,
            bg: '#FDF2F2',
            icon: 'x' as const,
            delay: 30,
          },
          {
            title: copy.blockedSigkillTitle,
            sub: copy.blockedSigkillSub,
            tone: UNSWAP_TONE_LIGHT.critical,
            bg: '#FDF2F2',
            icon: 'x' as const,
            delay: 38,
          },
          {
            title: copy.uidGuardTitle,
            sub: copy.uidGuardSub,
            tone: UNSWAP_TONE_LIGHT.safe,
            bg: '#EEF8F2',
            icon: 'lock' as const,
            delay: 44,
          },
        ].map((chip, idx) => {
          const reveal = interpolate(frame, [chip.delay, chip.delay + 14], [0, 1], {
            easing: Easing.bezier(...MOTION.easeOut),
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
          });
          return (
            <div
              key={chip.title}
              style={{
                position: 'absolute',
                left: chipsStartX + idx * (chipW + chipGap),
                top: chipY,
                width: chipW,
                height: chipH,
                borderRadius: 18,
                backgroundColor: chip.bg,
                border: `1.5px solid ${hexAlpha(chip.tone, 0.42)}`,
                boxShadow: '0 10px 24px rgba(17, 17, 19, 0.06)',
                padding: '0 20px',
                boxSizing: 'border-box',
                display: 'flex',
                alignItems: 'center',
                gap: 14,
                opacity: reveal,
                transform: `translate3d(0, ${(1 - reveal) * 12}px, 0)`,
              }}
            >
              <div
                style={{
                  width: 40,
                  height: 40,
                  borderRadius: '50%',
                  backgroundColor: chip.tone,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                }}
              >
                {chip.icon === 'x' ? (
                  <X size={22} color="#FFFFFF" strokeWidth={3} />
                ) : (
                  <Lock size={19} color="#FFFFFF" strokeWidth={2.5} />
                )}
              </div>
              <div>
                <div
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 21,
                    fontWeight: 800,
                    color: chip.tone,
                    lineHeight: 1.2,
                  }}
                >
                  {chip.title}
                </div>
                <div
                  style={{
                    marginTop: 3,
                    fontFamily: FONTS.sans,
                    fontSize: 15,
                    fontWeight: 600,
                    color: STAGE.lightTextSecondary,
                    wordBreak: 'keep-all',
                  }}
                >
                  {chip.sub}
                </div>
              </div>
            </div>
          );
        })}

        {/* Quiet bottom invariant strip */}
        <div
          style={{
            position: 'absolute',
            left: 0,
            right: 0,
            bottom: 24,
            textAlign: 'center',
            fontFamily: FONTS.mono,
            fontSize: 14,
            fontWeight: 700,
            color: STAGE.lightTextSecondary,
            letterSpacing: '0.02em',
          }}
        >
          {copy.pipelineFooter}
        </div>
      </div>
    </AbsoluteFill>
  );
};

/** Beat 4: Developer Caches summary card + emerald showcase (local 0..100). */
const CachesBeat: React.FC<{ readonly copy: LoopCopy; readonly duration: number }> = ({
  copy,
  duration,
}) => {
  const { opacity, translateY } = useBeatEnvelope(duration, 14, 14);

  return (
    <AbsoluteFill
      style={{
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0)`,
      }}
    >
      <div style={{ display: 'flex', alignItems: 'center', gap: 28, width: 1168 }}>
        <SummaryPanel
          eyebrow={copy.cacheEyebrow}
          eyebrowTone={UNSWAP_TONE.safe}
          titleTop={copy.cacheTitleTop}
          titleBottom={copy.cacheTitleBottom}
          chipLabel={copy.cacheChip}
          chipMetric={copy.cacheChipMetric}
          chipTone={UNSWAP_TONE.safe}
          items={copy.cacheItems}
          footer={copy.cacheFooter}
          mode="cache"
        />

        <ShowcaseCard
          variant="emerald"
          width={668}
          height={636}
          padding={18}
          enterDelay={0}
          enterDuration={14}
          headerLeft={
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 10 }}>
              <span
                style={{
                  width: 9,
                  height: 9,
                  borderRadius: '50%',
                  backgroundColor: UNSWAP_TONE.safe,
                }}
              />
              <span
                style={{
                  fontFamily: FONTS.sans,
                  fontSize: 18,
                  fontWeight: 700,
                  color: STAGE.textPrimary,
                }}
              >
                {copy.cacheHeader}
              </span>
            </div>
          }
          breadcrumb={copy.cacheBreadcrumb}
        >
          <div
            style={{
              flex: 1,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            <MacWindowFrame
              src={copy.cacheImg}
              width={600}
              alt={copy.cacheAlt}
              borderRadius={12}
              shadow={false}
            >
              <CalloutOverlay
                target={{ x: 0.270, y: 0.408, w: 0.369, h: 0.085 }}
                tone="critical"
                startFrame={10}
                glideDuration={16}
                cursorFrom={{ x: 0.56, y: 0.26 }}
                label={copy.cacheCalloutBlocked}
                labelPosition="top"
                borderRadius={8}
              />
              <CalloutOverlay
                target={copy.cacheTrashTarget}
                tone="safe"
                startFrame={26}
                glideDuration={12}
                showCursor={false}
                label={copy.cacheCalloutTrash}
                labelPosition="bottom"
                borderRadius={8}
              />
              <CalloutOverlay
                target={copy.cacheButtonTarget}
                tone="safe"
                startFrame={34}
                glideDuration={12}
                showCursor={false}
                borderRadius={8}
              />
            </MacWindowFrame>
          </div>
        </ShowcaseCard>
      </div>
    </AbsoluteFill>
  );
};

/**
 * 12.0s (360f @ 30fps, 1280x720) seamless-loop GitHub README highlight video (KO & EN).
 * Avoids compositor hint CSS properties to prevent Chromium flicker.
 */
export const UnswapReadmeLoop: React.FC<UnswapReadmeLoopProps> = ({ locale = 'ko' }) => {
  const copy = COPY[locale];

  return (
    <AbsoluteFill>
      <BackgroundStage
        loopFrames={README_LOOP_FRAMES}
        pitch={28}
        maxRadius={3.9}
        dotOpacity={0.86}
        vignette={0.34}
        ambientGlow="radial-gradient(ellipse 68% 60% at 50% 48%, rgba(12, 59, 40, 0.18) 0%, rgba(0, 0, 0, 0) 72%)"
      >
        {/* Beat 2: Process Guardian (f64..168) */}
        <Sequence from={64} durationInFrames={104}>
          <ProcessesBeat copy={copy} duration={104} />
        </Sequence>

        {/* Beat 3: 5-Step Safety Pipeline (f156..260) */}
        <Sequence from={156} durationInFrames={104}>
          <PipelineBeat copy={copy} duration={104} />
        </Sequence>

        {/* Beat 4: Developer Caches (f248..348) */}
        <Sequence from={248} durationInFrames={100}>
          <CachesBeat copy={copy} duration={100} />
        </Sequence>

        {/* Beat 1: Hero resting identically at f0..58 and f354..359 for seamless wrap */}
        <HeroBeat copy={copy} />
      </BackgroundStage>
    </AbsoluteFill>
  );
};
