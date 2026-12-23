import React from 'react';
import { AbsoluteFill, Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import {
  Activity,
  Ban,
  CheckCircle2,
  Cpu,
  Lock,
  RefreshCw,
  ShieldCheck,
  ShieldOff,
  Terminal,
  UserCheck,
} from 'lucide-react';
import {
  BackgroundStage,
  ChapterMarker,
  MotionCard,
  SplineConnector,
} from '../components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  LAYOUT,
  MOTION,
  RADII,
  STAGE,
  SURFACE_ALPHA,
  UNSWAP_TONE,
  UNSWAP_TONE_LIGHT,
} from '../design/theme';

interface PipelineStep {
  readonly index: string;
  readonly labelEn: string;
  readonly labelKo: string;
  readonly detail: string;
  readonly subTag: string;
  readonly activateFrame: number;
  readonly toneLight: string;
  readonly x: number;
  readonly y: number;
  readonly icon: React.ReactNode;
  readonly highlighted?: boolean;
}

const CARD_WIDTH = 1728;
const CARD_HEIGHT = 574;
const HEADER_HEIGHT = 68;
const FOOTER_HEIGHT = 58;
const STAGE_HEIGHT = CARD_HEIGHT - HEADER_HEIGHT - FOOTER_HEIGHT; // 448px

const NODE_WIDTH = 260;
const NODE_HEIGHT = 152;

const PIPELINE_STEPS: readonly PipelineStep[] = [
  {
    index: '01',
    labelEn: 'Identify',
    labelKo: '식별',
    detail: 'getuid() 현재 계정만',
    subTag: 'UID scope',
    activateFrame: 42,
    toneLight: UNSWAP_TONE_LIGHT.protected,
    x: 110,
    y: 54,
    icon: <UserCheck size={20} strokeWidth={2.2} />,
  },
  {
    index: '02',
    labelEn: 'Assess',
    labelKo: '판단',
    detail: '90s 관찰 · 60m 대기',
    subTag: '≥3 samples',
    activateFrame: 70,
    toneLight: UNSWAP_TONE_LIGHT.caution,
    x: 422,
    y: 86,
    icon: <Activity size={20} strokeWidth={2.2} />,
  },
  {
    index: '03',
    labelEn: 'Approve',
    labelKo: '승인',
    detail: 'SafeCandidate 토큰',
    subTag: 'reason-first',
    activateFrame: 98,
    toneLight: UNSWAP_TONE_LIGHT.protected,
    x: 734,
    y: 50,
    icon: <ShieldCheck size={20} strokeWidth={2.2} />,
  },
  {
    index: '04',
    labelEn: 'Revalidate',
    labelKo: '재검증',
    detail: 'PID + startMicros + 경로',
    subTag: '≥3s rate',
    activateFrame: 126,
    toneLight: UNSWAP_TONE_LIGHT.safe,
    x: 1046,
    y: 86,
    icon: <RefreshCw size={20} strokeWidth={2.2} />,
  },
  {
    index: '05',
    labelEn: 'SIGTERM only',
    labelKo: '종료',
    detail: 'SignalTerminator.swift',
    subTag: '10s · Kt 5s',
    activateFrame: 156,
    toneLight: UNSWAP_TONE_LIGHT.safe,
    x: 1358,
    y: 54,
    icon: <CheckCircle2 size={20} strokeWidth={2.2} />,
    highlighted: true,
  },
] as const;

interface InvariantTile {
  readonly title: string;
  readonly code: string;
  readonly description: string;
  readonly surface: 'dark' | 'light';
  readonly accent: string;
  readonly delay: number;
  readonly icon: React.ReactNode;
}

const INVARIANT_TILES: readonly InvariantTile[] = [
  {
    title: '단일 종료 경로',
    code: 'SignalTerminator.swift',
    description: 'SwiftLint 커스텀 규칙으로 외부 kill 차단',
    surface: 'dark',
    accent: UNSWAP_TONE.safe,
    delay: 258,
    icon: <Terminal size={19} strokeWidth={2.1} />,
  },
  {
    title: '타입 안전 토큰',
    code: 'fileprivate init',
    description: '미검증 PID가 종료 경로에 진입할 수 없음',
    surface: 'light',
    accent: UNSWAP_TONE_LIGHT.protected,
    delay: 270,
    icon: <Lock size={19} strokeWidth={2.1} />,
  },
  {
    title: '현재 사용자 UID 전용',
    code: 'getuid()',
    description: 'root 및 다른 사용자 프로세스 완전 제외',
    surface: 'dark',
    accent: UNSWAP_TONE.protected,
    delay: 282,
    icon: <Cpu size={19} strokeWidth={2.1} />,
  },
  {
    title: '텔레메트리 없음',
    code: 'Zero Analytics',
    description: '외부 요청은 주 1회 GitHub 릴리즈 확인만',
    surface: 'light',
    accent: UNSWAP_TONE_LIGHT.safe,
    delay: 294,
    icon: <ShieldCheck size={19} strokeWidth={2.1} />,
  },
] as const;

function hexagonPoints(cx: number, cy: number, r: number): string {
  const pts: string[] = [];
  for (let i = 0; i < 6; i += 1) {
    const angle = ((Math.PI / 3) * i) - Math.PI / 2;
    pts.push(`${(cx + r * Math.cos(angle)).toFixed(1)},${(cy + r * Math.sin(angle)).toFixed(1)}`);
  }
  return pts.join(' ');
}

export interface Scene04SafetyPipelineProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

/**
 * Scene 04 — 5-Step Safety Pipeline (402f, global 1110..1512)
 * High-contrast light diagram card over the dark halftone dot-matrix stage,
 * linking the 5 safety steps with Bezier splines plus detached rejected nodes
 * for SIGKILL and Unknown processes, followed by 4 structural invariant tiles.
 */
export const Scene04SafetyPipeline: React.FC<Scene04SafetyPipelineProps> = ({
  includeBackground = true,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  // Beat 4A centers the diagram card comfortably; Beat 4B glides it up for 4 invariant tiles
  const shiftUpT = interpolate(frame, [236, 260], [0, 1], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const cardTop = 190 - shiftUpT * 58; // 190 -> 132 (bottom: 764 -> 706)

  const cardEnter = interpolate(frame, [6, 26], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const eyebrowOpacity = interpolate(frame, [16, 30], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const detachedEnter = interpolate(frame, [182, 204], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const footerOpacity = interpolate(frame, [168, 188], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const liveBadgeT = interpolate(frame, [156, 176], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const content = (
    <AbsoluteFill>
      <ChapterMarker number="04" title="5단계 안전 파이프라인" variant="badge" startFrame={14} />

      {/* Right-aligned quiet mono pill */}
      <div
        style={{
          position: 'absolute',
          right: LAYOUT.safeMarginX,
          top: LAYOUT.safeMarginTop,
          height: 44,
          display: 'inline-flex',
          alignItems: 'center',
          gap: 10,
          padding: '0 18px',
          borderRadius: RADII.pill,
          backgroundColor: 'rgba(14, 14, 16, 0.82)',
          border: `1px solid ${STAGE.darkBorder}`,
          fontFamily: FONTS.latinMono,
          fontSize: 15,
          fontWeight: 600,
          color: STAGE.textSecondary,
          opacity: eyebrowOpacity,
          zIndex: 30,
        }}
      >
        <span
          style={{
            width: 8,
            height: 8,
            borderRadius: '50%',
            backgroundColor: UNSWAP_TONE.safe,
          }}
        />
        Structural Invariants · SwiftLint Enforced
      </div>

      {/* Main high-contrast light diagram card (mirrors reference 08-ch5-swarm-diagram) */}
      <div
        style={{
          position: 'absolute',
          left: LAYOUT.safeMarginX,
          top: cardTop,
          width: CARD_WIDTH,
          height: CARD_HEIGHT,
          borderRadius: RADII.showcase,
          backgroundColor: STAGE.lightSurface,
          border: '1px solid rgba(0, 0, 0, 0.08)',
          boxShadow: '0 32px 84px rgba(0, 0, 0, 0.62), 0 0 0 1px rgba(255, 255, 255, 0.35)',
          overflow: 'hidden',
          opacity: cardEnter,
          transform: `translate3d(0, ${(1 - cardEnter) * 24}px, 0) scale(${0.97 + 0.03 * cardEnter})`,
          transformOrigin: 'center center',
        }}
      >
        {/* Minimal white studio header bar */}
        <div
          style={{
            height: HEADER_HEIGHT,
            padding: '0 32px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            borderBottom: '1px solid rgba(0, 0, 0, 0.08)',
            boxSizing: 'border-box',
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 28 }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
              <Img
                src={staticFile(ASSETS.heroIcon)}
                alt="Unswap"
                style={{
                  width: 28,
                  height: 28,
                  borderRadius: Math.round(28 * RADII.iconSquircleRatio),
                  display: 'block',
                }}
              />
              <span
                style={{
                  fontFamily: FONTS.sans,
                  fontSize: 20,
                  fontWeight: 700,
                  letterSpacing: '-0.02em',
                  color: STAGE.lightTextPrimary,
                }}
              >
                Unswap Safety Pipeline
              </span>
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: 20, height: HEADER_HEIGHT }}>
              {(['Overview', 'Pipeline', 'Exceptions'] as const).map((tab) => {
                const active = tab === 'Pipeline';
                return (
                  <div
                    key={tab}
                    style={{
                      position: 'relative',
                      height: '100%',
                      display: 'flex',
                      alignItems: 'center',
                      fontFamily: FONTS.sans,
                      fontSize: 15,
                      fontWeight: active ? 700 : 500,
                      color: active ? STAGE.lightTextPrimary : '#6E6E78',
                    }}
                  >
                    {tab}
                    {active ? (
                      <div
                        style={{
                          position: 'absolute',
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 2.5,
                          backgroundColor: STAGE.lightTextPrimary,
                          borderRadius: 2,
                        }}
                      />
                    ) : null}
                  </div>
                );
              })}
            </div>
          </div>

          <div
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 8,
              padding: '7px 15px',
              borderRadius: RADII.pill,
              backgroundColor:
                liveBadgeT > 0.5
                  ? hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.1)
                  : 'rgba(17, 17, 19, 0.06)',
              border: `1px solid ${
                liveBadgeT > 0.5
                  ? hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.34)
                  : 'rgba(17, 17, 19, 0.10)'
              }`,
              fontFamily: FONTS.latinMono,
              fontSize: 14,
              fontWeight: 700,
              color: liveBadgeT > 0.5 ? UNSWAP_TONE_LIGHT.safe : STAGE.lightTextSecondary,
            }}
          >
            <span
              style={{
                width: 8,
                height: 8,
                borderRadius: '50%',
                backgroundColor: liveBadgeT > 0.5 ? UNSWAP_TONE_LIGHT.safe : '#8A8A94',
              }}
            />
            {liveBadgeT > 0.5 ? 'Verified · Invariant Enforced' : 'Live Flow · 5 Steps'}
          </div>
        </div>

        {/* Diagram stage canvas */}
        <div
          style={{
            position: 'relative',
            width: CARD_WIDTH,
            height: STAGE_HEIGHT,
            backgroundImage:
              'radial-gradient(rgba(17, 17, 19, 0.065) 1px, transparent 1px)',
            backgroundSize: '28px 28px',
            backgroundPosition: '14px 14px',
          }}
        >
          {/* Faint geometric hexagon halos behind each node (echoing reference 08) */}
          <svg
            width={CARD_WIDTH}
            height={STAGE_HEIGHT}
            viewBox={`0 0 ${CARD_WIDTH} ${STAGE_HEIGHT}`}
            style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}
          >
            {PIPELINE_STEPS.map((step) => {
              const cx = step.x + NODE_WIDTH / 2;
              const cy = step.y + NODE_HEIGHT / 2;
              return (
                <polygon
                  key={`hex-${step.index}`}
                  points={hexagonPoints(cx, cy, 118)}
                  fill={hexAlpha(step.toneLight, 0.025)}
                  stroke="rgba(17, 17, 19, 0.06)"
                  strokeWidth={1.2}
                />
              );
            })}
          </svg>

          {/* Animated cubic Bezier connectors between steps 1 -> 2 -> 3 -> 4 -> 5 */}
          {PIPELINE_STEPS.slice(0, -1).map((step, idx) => {
            const next = PIPELINE_STEPS[idx + 1];
            const from = { x: step.x + NODE_WIDTH, y: step.y + NODE_HEIGHT / 2 };
            const to = { x: next.x, y: next.y + NODE_HEIGHT / 2 };
            return (
              <SplineConnector
                key={`link-${step.index}-${next.index}`}
                from={from}
                to={to}
                color={next.toneLight}
                strokeWidth={2.6}
                delay={step.activateFrame + 10}
                duration={20}
                showTravelDot
                travelDotRadius={4}
                travelPeriod={60}
                arrowHead
                svgWidth={CARD_WIDTH}
                svgHeight={STAGE_HEIGHT}
              />
            );
          })}

          {/* Detached dashed red connectors stopping short before rejected nodes */}
          <SplineConnector
            from={{ x: 552, y: 238 }}
            to={{ x: 616, y: 294 }}
            orientation="vertical"
            color={UNSWAP_TONE_LIGHT.critical}
            strokeWidth={2}
            dashed
            dashPattern="6 6"
            delay={178}
            duration={18}
            showEndpoints
            opacity={0.58}
            svgWidth={CARD_WIDTH}
            svgHeight={STAGE_HEIGHT}
          />
          <SplineConnector
            from={{ x: 1488, y: 206 }}
            to={{ x: 1112, y: 294 }}
            cp1={{ x: 1488, y: 266 }}
            cp2={{ x: 1112, y: 236 }}
            color={UNSWAP_TONE_LIGHT.critical}
            strokeWidth={2}
            dashed
            dashPattern="6 6"
            delay={186}
            duration={20}
            showEndpoints
            opacity={0.58}
            svgWidth={CARD_WIDTH}
            svgHeight={STAGE_HEIGHT}
          />

          {/* Tiny cut/blocked glyphs marking the unreachable gap */}
          {[
            { cx: 616, cy: 296, delay: 192 },
            { cx: 1112, cy: 296, delay: 200 },
          ].map((cut) => {
            const cutT = interpolate(frame, [cut.delay, cut.delay + 10], [0, 1], {
              easing: easeOut,
              extrapolateLeft: 'clamp',
              extrapolateRight: 'clamp',
            });
            return (
              <div
                key={`cut-${cut.cx}`}
                style={{
                  position: 'absolute',
                  left: cut.cx - 11,
                  top: cut.cy - 11,
                  width: 22,
                  height: 22,
                  borderRadius: '50%',
                  backgroundColor: '#FFFFFF',
                  border: `1.5px solid ${hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.72)}`,
                  color: UNSWAP_TONE_LIGHT.critical,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  fontFamily: FONTS.latinMono,
                  fontSize: 13,
                  fontWeight: 800,
                  opacity: cutT,
                  transform: `scale(${0.75 + 0.25 * cutT})`,
                  zIndex: 6,
                }}
              >
                ×
              </div>
            );
          })}

          {/* 5 main pipeline node cards */}
          {PIPELINE_STEPS.map((step) => {
            const enterT = interpolate(
              frame,
              [step.activateFrame - 12, step.activateFrame + 6],
              [0, 1],
              {
                easing: easeOut,
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              },
            );
            const isHighlighted = Boolean(step.highlighted);

            return (
              <div
                key={step.index}
                style={{
                  position: 'absolute',
                  left: step.x,
                  top: step.y,
                  width: NODE_WIDTH,
                  height: NODE_HEIGHT,
                  padding: '18px 20px',
                  borderRadius: RADII.card,
                  backgroundColor: isHighlighted
                    ? '#F2FAF5'
                    : STAGE.lightSurface,
                  border: `1.5px solid ${
                    enterT > 0.2
                      ? hexAlpha(step.toneLight, isHighlighted ? 0.62 : 0.42)
                      : 'rgba(17, 17, 19, 0.12)'
                  }`,
                  boxShadow:
                    enterT > 0.2
                      ? `0 14px 32px rgba(17, 17, 19, 0.08), 0 0 0 3px ${hexAlpha(
                          step.toneLight,
                          isHighlighted ? 0.12 : 0.06,
                        )}`
                      : '0 6px 18px rgba(17, 17, 19, 0.04)',
                  boxSizing: 'border-box',
                  display: 'flex',
                  flexDirection: 'column',
                  justifyContent: 'space-between',
                  opacity: 0.28 + 0.72 * enterT,
                  transform: `translate3d(0, ${(1 - enterT) * 14}px, 0) scale(${
                    0.96 + 0.04 * enterT
                  })`,
                  zIndex: 5,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <div
                      style={{
                        width: 36,
                        height: 36,
                        borderRadius: 11,
                        backgroundColor: hexAlpha(step.toneLight, 0.12),
                        color: step.toneLight,
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                      }}
                    >
                      {step.icon}
                    </div>
                    <span
                      style={{
                        fontFamily: FONTS.latinMono,
                        fontSize: 13,
                        fontWeight: 700,
                        color: step.toneLight,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      STEP {step.index}
                    </span>
                  </div>
                  <span
                    style={{
                      fontFamily: FONTS.latinMono,
                      fontSize: 11.5,
                      fontWeight: 600,
                      color: STAGE.lightTextSecondary,
                      backgroundColor: 'rgba(17, 17, 19, 0.05)',
                      borderRadius: RADII.pill,
                      padding: '4px 9px',
                    }}
                  >
                    {step.subTag}
                  </span>
                </div>

                <div>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'baseline',
                      gap: 8,
                    }}
                  >
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 23,
                        fontWeight: 800,
                        letterSpacing: '-0.025em',
                        color: STAGE.lightTextPrimary,
                      }}
                    >
                      {step.labelEn}
                    </span>
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 15,
                        fontWeight: 600,
                        color: step.toneLight,
                      }}
                    >
                      {step.labelKo}
                    </span>
                  </div>
                  <div
                    style={{
                      marginTop: 6,
                      fontFamily: FONTS.mono,
                      fontSize: 14,
                      fontWeight: 600,
                      color: STAGE.lightTextSecondary,
                      whiteSpace: 'nowrap',
                    }}
                  >
                    {step.detail}
                  </div>
                </div>
              </div>
            );
          })}

          {/* Detached dashed rejected exception nodes (mirrors reference 04 detached node) */}
          <div
            style={{
              position: 'absolute',
              left: 446,
              top: 314,
              width: 340,
              height: 98,
              borderRadius: 18,
              backgroundColor: '#FFF7F7',
              border: `1.5px dashed ${hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.48)}`,
              padding: '16px 22px',
              boxSizing: 'border-box',
              display: 'flex',
              alignItems: 'center',
              gap: 16,
              opacity: detachedEnter,
              transform: `translate3d(0, ${(1 - detachedEnter) * 14}px, 0)`,
              zIndex: 5,
            }}
          >
            <div
              style={{
                width: 44,
                height: 44,
                borderRadius: 12,
                backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.12),
                color: UNSWAP_TONE_LIGHT.critical,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                flexShrink: 0,
              }}
            >
              <Ban size={22} strokeWidth={2.2} />
            </div>
            <div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <span
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 20,
                    fontWeight: 800,
                    color: UNSWAP_TONE_LIGHT.critical,
                    letterSpacing: '-0.02em',
                  }}
                >
                  Unknown
                </span>
                <span
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 13,
                    fontWeight: 700,
                    color: UNSWAP_TONE_LIGHT.critical,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.11),
                    borderRadius: RADII.pill,
                    padding: '3px 9px',
                  }}
                >
                  종료 불가
                </span>
              </div>
              <div
                style={{
                  marginTop: 5,
                  fontFamily: FONTS.sans,
                  fontSize: 14,
                  fontWeight: 500,
                  color: '#6C3C3E',
                }}
              >
                알 수 없는 프로세스는 절대 종료하지 않음
              </div>
            </div>
          </div>

          <div
            style={{
              position: 'absolute',
              left: 942,
              top: 314,
              width: 340,
              height: 98,
              borderRadius: 18,
              backgroundColor: '#FFF7F7',
              border: `1.5px dashed ${hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.48)}`,
              padding: '16px 22px',
              boxSizing: 'border-box',
              display: 'flex',
              alignItems: 'center',
              gap: 16,
              opacity: detachedEnter,
              transform: `translate3d(0, ${(1 - detachedEnter) * 14}px, 0)`,
              zIndex: 5,
            }}
          >
            <div
              style={{
                width: 44,
                height: 44,
                borderRadius: 12,
                backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.12),
                color: UNSWAP_TONE_LIGHT.critical,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                flexShrink: 0,
              }}
            >
              <ShieldOff size={22} strokeWidth={2.2} />
            </div>
            <div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 19,
                    fontWeight: 800,
                    color: UNSWAP_TONE_LIGHT.critical,
                    letterSpacing: '-0.02em',
                  }}
                >
                  SIGKILL
                </span>
                <span
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 13,
                    fontWeight: 700,
                    color: UNSWAP_TONE_LIGHT.critical,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.11),
                    borderRadius: RADII.pill,
                    padding: '3px 9px',
                  }}
                >
                  사용 안 함
                </span>
              </div>
              <div
                style={{
                  marginTop: 5,
                  fontFamily: FONTS.sans,
                  fontSize: 14,
                  fontWeight: 500,
                  color: '#6C3C3E',
                }}
              >
                강제 종료 호출 없음 · SIGTERM 단일 신호
              </div>
            </div>
          </div>

          {/* Quiet centered label between detached rejected nodes */}
          <div
            style={{
              position: 'absolute',
              left: 786,
              width: 156,
              top: 344,
              textAlign: 'center',
              fontFamily: FONTS.latinMono,
              fontSize: 12,
              fontWeight: 700,
              letterSpacing: '0.06em',
              color: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.72),
              opacity: detachedEnter,
            }}
          >
            BLOCKED PATHS
          </div>
        </div>

        {/* Soft bottom code bar enforcing fileprivate init invariant */}
        <div
          style={{
            height: FOOTER_HEIGHT,
            padding: '0 32px',
            backgroundColor: STAGE.lightSurfaceSoft,
            borderTop: '1px solid rgba(0, 0, 0, 0.08)',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            boxSizing: 'border-box',
            opacity: 0.45 + 0.55 * footerOpacity,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
            <span
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 14,
                fontWeight: 700,
                color: '#FFFFFF',
                backgroundColor: STAGE.lightTextPrimary,
                borderRadius: 8,
                padding: '5px 12px',
              }}
            >
              fileprivate init
            </span>
            <span
              style={{
                fontFamily: FONTS.mono,
                fontSize: 15,
                fontWeight: 500,
                color: STAGE.lightTextSecondary,
              }}
            >
              SafeCandidate · RevalidatedTarget은 외부 호출자가 직접 생성할 수 없습니다
            </span>
          </div>

          <span
            style={{
              fontFamily: FONTS.latinMono,
              fontSize: 13.5,
              fontWeight: 600,
              color: '#6E6E78',
            }}
          >
            kill_outside_terminator · process_spawn_outside_fallback
          </span>
        </div>
      </div>

      {/* Beat 4B — 4 alternating dark/light structural invariant tiles */}
      <div
        style={{
          position: 'absolute',
          left: LAYOUT.safeMarginX,
          top: 734,
          width: CARD_WIDTH,
          display: 'grid',
          gridTemplateColumns: 'repeat(4, 1fr)',
          gap: 24,
        }}
      >
        {INVARIANT_TILES.map((tile) => {
          const isLight = tile.surface === 'light';
          const titleColor = isLight ? STAGE.lightTextPrimary : STAGE.textPrimary;
          const descColor = isLight ? STAGE.lightTextSecondary : STAGE.textSecondary;
          return (
            <MotionCard
              key={tile.title}
              surface={tile.surface}
              accentBorder={hexAlpha(tile.accent, isLight ? 0.36 : 0.32)}
              delay={tile.delay}
              duration={18}
              offsetY={24}
              padding="20px 24px"
              radius={RADII.card}
              height={166}
              style={{
                display: 'flex',
                flexDirection: 'column',
                justifyContent: 'space-between',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <div
                  style={{
                    width: 36,
                    height: 36,
                    borderRadius: 10,
                    backgroundColor: hexAlpha(tile.accent, isLight ? 0.12 : SURFACE_ALPHA.badgeFill),
                    color: tile.accent,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  {tile.icon}
                </div>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13,
                    fontWeight: 700,
                    color: tile.accent,
                    backgroundColor: hexAlpha(tile.accent, isLight ? 0.09 : 0.14),
                    border: `1px solid ${hexAlpha(tile.accent, 0.28)}`,
                    borderRadius: RADII.pill,
                    padding: '4px 10px',
                    whiteSpace: 'nowrap',
                  }}
                >
                  {tile.code}
                </span>
              </div>

              <div>
                <div
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 22,
                    fontWeight: 700,
                    letterSpacing: '-0.02em',
                    color: titleColor,
                  }}
                >
                  {tile.title}
                </div>
                <div
                  style={{
                    marginTop: 5,
                    fontFamily: FONTS.sans,
                    fontSize: 15,
                    fontWeight: 500,
                    color: descColor,
                    lineHeight: 1.38,
                    wordBreak: 'keep-all',
                  }}
                >
                  {tile.description}
                </div>
              </div>
            </MotionCard>
          );
        })}
      </div>
    </AbsoluteFill>
  );

  if (!includeBackground) {
    return content;
  }

  return (
    <BackgroundStage
      dotOpacity={0.94}
      vignette={0.36}
      ambientGlow="radial-gradient(ellipse 68% 58% at 50% 48%, rgba(20, 115, 61, 0.16) 0%, rgba(0, 0, 0, 0) 72%)"
    >
      {content}
    </BackgroundStage>
  );
};
