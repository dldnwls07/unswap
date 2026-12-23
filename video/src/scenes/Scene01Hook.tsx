import React from 'react';
import { Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import { AlertTriangle, Cpu, Layers, Terminal } from 'lucide-react';
import { BackgroundStage, ChapterMarker, KineticText, MotionCard } from '../components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  LAYOUT,
  MOTION,
  RADII,
  STAGE,
  SURFACE_ALPHA,
  TYPE,
  UNSWAP_TONE,
} from '../design/theme';

export interface Scene01HookProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

interface DaemonCardData {
  readonly id: string;
  readonly delay: number;
  readonly name: string;
  readonly countOrPid: string;
  readonly memory: string;
  readonly memoryRatio: number;
  readonly statusLabel: string;
  readonly tone: string;
  readonly originLabel: string;
  readonly snippet: string;
  readonly icon: 'gradle' | 'mcp' | 'python';
}

const DAEMON_CARDS: readonly DaemonCardData[] = [
  {
    id: 'gradle',
    delay: 24,
    name: 'Gradle 8.10',
    countOrPid: 'PID 18627 · sample-app',
    memory: '401.4MB',
    memoryRatio: 0.33,
    statusLabel: '관찰 중',
    tone: UNSWAP_TONE.caution,
    originLabel: 'Gradle 데몬',
    snippet: 'java · org.gradle.launcher.daemon · /private/tmp/unswap-shots/sample-app',
    icon: 'gradle',
  },
  {
    id: 'mcp',
    delay: 48,
    name: 'MCP 서버',
    countOrPid: '프로세스 12개 · Cursor가 남김',
    memory: '693.6MB',
    memoryRatio: 0.57,
    statusLabel: '탐지 전용',
    tone: UNSWAP_TONE.protected,
    originLabel: 'github-mcp · postgres-mcp',
    snippet: 'chrome-devtools-mcp · @playwright/mcp@latest · github-mcp (69.5MB)',
    icon: 'mcp',
  },
  {
    id: 'python',
    delay: 72,
    name: 'Python',
    countOrPid: '프로세스 2개 · claude',
    memory: '118.5MB',
    memoryRatio: 0.1,
    statusLabel: '탐지 전용',
    tone: '#D2D2D8',
    originLabel: 'browser-use',
    snippet: 'browser-use · PID 8935 (64.6MB) · PID 11331 (53.9MB)',
    icon: 'python',
  },
] as const;

interface FanCardData {
  readonly id: string;
  readonly src: string;
  readonly title: string;
  readonly meta: string;
  readonly accent: string;
  readonly xOffset: number;
  readonly zOffset: number;
  readonly rotateY: number;
  readonly width: number;
  readonly isCenter: boolean;
  readonly zIndex: number;
}

const FAN_CARDS: readonly FanCardData[] = [
  {
    id: 'processes',
    src: ASSETS.processesKo,
    title: '개발 프로세스',
    meta: 'Gradle · MCP · Python',
    accent: UNSWAP_TONE.caution,
    xOffset: -556,
    zOffset: -72,
    rotateY: 17,
    width: 516,
    isCenter: false,
    zIndex: 1,
  },
  {
    id: 'dashboard',
    src: ASSETS.dashboardKo,
    title: '대시보드',
    meta: '여유 10.9GB · 스왑 0KB',
    accent: UNSWAP_TONE.safe,
    xOffset: 0,
    zOffset: 0,
    rotateY: 0,
    width: 584,
    isCenter: true,
    zIndex: 3,
  },
  {
    id: 'caches',
    src: ASSETS.cachesKo,
    title: '개발자 캐시',
    meta: '허용 목록 40개 · 휴지통',
    accent: UNSWAP_TONE.protected,
    xOffset: 556,
    zOffset: -72,
    rotateY: -17,
    width: 516,
    isCenter: false,
    zIndex: 2,
  },
] as const;

function renderDaemonIcon(kind: DaemonCardData['icon'], color: string): React.ReactNode {
  switch (kind) {
    case 'gradle':
      return <Cpu size={20} strokeWidth={2} color={color} />;
    case 'mcp':
      return <Layers size={20} strokeWidth={2} color={color} />;
    case 'python':
    default:
      return <Terminal size={20} strokeWidth={2} color={color} />;
  }
}

/**
 * Scene 01 (0..342, clean 0..330): Hook with stacked dark monospace daemon cards
 * (exact memory-ko.png figures) transitioning into a concave 3D perspective 3-card fan.
 */
export const Scene01Hook: React.FC<Scene01HookProps> = ({ includeBackground = true }) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  // Beat 1A fades cleanly as Beat 1B's 3D card fan opens (SFX whoosh @ 188)
  const beatAExit = interpolate(frame, [176, 194], [1, 0], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const beatAScale = interpolate(frame, [176, 194], [1, 0.96], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  // Beat 1B 3D perspective fan entrance + gentle continuous drift
  const fanEnter = interpolate(frame, [186, 212], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const fanDrift = interpolate(frame, [206, 336], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const ghostDriftL = interpolate(frame, [0, 190], [-14, 6], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const ghostDriftR = interpolate(frame, [0, 190], [16, -6], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const content = (
    <div style={{ position: 'absolute', inset: 0, overflow: 'hidden' }}>
      <ChapterMarker
        number="01"
        title="사라진 여유 메모리"
        variant="popped"
        startFrame={8}
        holdFrames={44}
        accentColor={UNSWAP_TONE.safe}
      />

      {/* Beat 1A: Stacked forgotten daemons with shallow blurred depth layers */}
      {beatAExit > 0.005 ? (
        <div
          style={{
            position: 'absolute',
            inset: 0,
            opacity: beatAExit,
            transform: `scale(${beatAScale})`,
            transformOrigin: 'center 52%',
          }}
        >
          {/* Blurred background ghost cards echoing reference 01-intro-hook.jpg depth */}
          <MotionCard
            surface="dark"
            delay={12}
            duration={20}
            blur={3.5}
            opacity={0.36}
            offsetX={-24}
            offsetY={16}
            width={520}
            padding={24}
            style={{
              position: 'absolute',
              left: 112 + ghostDriftL,
              top: 312,
              borderColor: 'rgba(255, 255, 255, 0.09)',
            }}
          >
            <div
              style={{
                fontFamily: FONTS.mono,
                fontSize: 13,
                color: STAGE.textMuted,
                lineHeight: 1.75,
                whiteSpace: 'nowrap',
                overflow: 'hidden',
              }}
            >
              <div>$ ps -axo pid,ppid,rss,comm</div>
              <div style={{ color: 'rgba(250, 184, 82, 0.7)' }}>18627 1 411033 java</div>
              <div>18629 1 71168 github-mcp</div>
              <div>18630 1 71168 postgres-mcp</div>
              <div>8935 1 66150 python3</div>
              <div>11331 1 55194 python3</div>
            </div>
          </MotionCard>

          <MotionCard
            surface="dark"
            delay={20}
            duration={20}
            blur={3.5}
            opacity={0.34}
            offsetX={24}
            offsetY={18}
            width={500}
            padding={24}
            style={{
              position: 'absolute',
              right: 112 + ghostDriftR,
              top: 416,
              borderColor: 'rgba(255, 255, 255, 0.09)',
            }}
          >
            <div
              style={{
                fontFamily: FONTS.mono,
                fontSize: 13,
                color: STAGE.textMuted,
                lineHeight: 1.75,
                whiteSpace: 'nowrap',
                overflow: 'hidden',
              }}
            >
              <div>memory_pressure · 24GB unified</div>
              <div>app_memory: 7.17GB</div>
              <div>wired_memory: 3.28GB</div>
              <div>compressed: 2.40GB</div>
              <div style={{ color: 'rgba(102, 217, 143, 0.65)' }}>swap_used: 0KB</div>
            </div>
          </MotionCard>

          {/* Centered Hook Headline (leaves left corner clear for popped 01 marker) */}
          <div
            style={{
              position: 'absolute',
              left: 480,
              right: 480,
              top: 84,
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              textAlign: 'center',
              gap: 12,
            }}
          >
            <KineticText delay={4} duration={16} yOffset={12} masked={false}>
              <div
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 10,
                  padding: '7px 16px',
                  borderRadius: RADII.pill,
                  backgroundColor: 'rgba(14, 14, 16, 0.92)',
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.caution, 0.48)}`,
                  boxShadow: '0 8px 24px rgba(0, 0, 0, 0.58)',
                  fontFamily: FONTS.mono,
                  fontSize: 16,
                  fontWeight: 700,
                  color: UNSWAP_TONE.caution,
                  fontVariantNumeric: 'tabular-nums',
                }}
              >
                <AlertTriangle size={16} strokeWidth={2.2} />
                개발 프로세스 점유 · 1.19GB
              </div>
            </KineticText>

            <KineticText
              as="h1"
              delay={10}
              duration={18}
              style={{
                ...TYPE.sectionTitle,
                fontSize: 54,
                letterSpacing: '-0.03em',
                textAlign: 'center',
              }}
            >
              창을 닫아도 남아 있는 프로세스
            </KineticText>

            <KineticText
              as="p"
              delay={16}
              duration={16}
              color={STAGE.textMuted}
              fontFamily={FONTS.mono}
              style={{
                fontSize: 18,
                fontWeight: 500,
                letterSpacing: '-0.01em',
              }}
            >
              사용 중인 12.86GB 가운데 1.19GB를 차지합니다
            </KineticText>
          </div>

          {/* Sharp focal stack of 3 verified daemon cards */}
          <div
            style={{
              position: 'absolute',
              left: '50%',
              top: 268,
              width: 860,
              transform: 'translateX(-50%)',
              display: 'flex',
              flexDirection: 'column',
              gap: 18,
              zIndex: 4,
            }}
          >
            {DAEMON_CARDS.map((card, index) => {
              const barGrow = interpolate(
                frame,
                [card.delay + 6, card.delay + 28],
                [0, 1],
                {
                  easing: easeOut,
                  extrapolateLeft: 'clamp',
                  extrapolateRight: 'clamp',
                },
              );
              const lateralShift = (index - 1) * 18;

              return (
                <MotionCard
                  key={card.id}
                  surface="dark"
                  delay={card.delay}
                  duration={18}
                  offsetY={26}
                  scaleFrom={0.95}
                  radius={RADII.card}
                  padding="22px 26px"
                  accentBorder={hexAlpha(card.tone, 0.34)}
                  style={{
                    marginLeft: lateralShift,
                    marginRight: -lateralShift,
                    boxShadow: `0 26px 64px rgba(0, 0, 0, 0.72), 0 0 0 1px rgba(255,255,255,0.03) inset`,
                  }}
                >
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 16,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 16, minWidth: 0 }}>
                      <div
                        style={{
                          width: 44,
                          height: 44,
                          borderRadius: 12,
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          backgroundColor: hexAlpha(card.tone, SURFACE_ALPHA.badgeFill),
                          border: `1px solid ${hexAlpha(card.tone, 0.3)}`,
                          flexShrink: 0,
                        }}
                      >
                        {renderDaemonIcon(card.icon, card.tone)}
                      </div>
                      <div style={{ minWidth: 0 }}>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                          <span
                            style={{
                              fontFamily: FONTS.sans,
                              fontSize: 24,
                              fontWeight: 700,
                              letterSpacing: '-0.02em',
                              color: STAGE.textPrimary,
                            }}
                          >
                            {card.name}
                          </span>
                          <span
                            style={{
                              display: 'inline-flex',
                              alignItems: 'center',
                              gap: 6,
                              padding: '4px 10px',
                              borderRadius: RADII.pill,
                              fontFamily: FONTS.sans,
                              fontSize: 13,
                              fontWeight: 700,
                              color: card.tone,
                              backgroundColor: hexAlpha(card.tone, SURFACE_ALPHA.badgeFill),
                              border: `1px solid ${hexAlpha(card.tone, 0.34)}`,
                              whiteSpace: 'nowrap',
                            }}
                          >
                            <span
                              style={{
                                width: 6,
                                height: 6,
                                borderRadius: '50%',
                                backgroundColor: card.tone,
                              }}
                            />
                            {card.statusLabel}
                          </span>
                        </div>
                        <div
                          style={{
                            fontFamily: FONTS.mono,
                            fontSize: 15,
                            color: STAGE.textSecondary,
                            marginTop: 5,
                            fontVariantNumeric: 'tabular-nums',
                          }}
                        >
                          {card.countOrPid}
                        </div>
                      </div>
                    </div>

                    <div style={{ textAlign: 'right', flexShrink: 0 }}>
                      <div
                        style={{
                          fontFamily: FONTS.mono,
                          fontSize: 30,
                          fontWeight: 700,
                          color: STAGE.textPrimary,
                          fontVariantNumeric: 'tabular-nums',
                          letterSpacing: '-0.02em',
                        }}
                      >
                        {card.memory}
                      </div>
                      <div
                        style={{
                          fontFamily: FONTS.mono,
                          fontSize: 13,
                          color: STAGE.textMuted,
                          marginTop: 3,
                        }}
                      >
                        {card.originLabel}
                      </div>
                    </div>
                  </div>

                  {/* Proportional occupancy bar + monospace command summary */}
                  <div
                    style={{
                      marginTop: 14,
                      height: 5,
                      width: '100%',
                      borderRadius: RADII.pill,
                      backgroundColor: 'rgba(255, 255, 255, 0.08)',
                      overflow: 'hidden',
                    }}
                  >
                    <div
                      style={{
                        height: '100%',
                        width: `${card.memoryRatio * 100 * barGrow}%`,
                        borderRadius: RADII.pill,
                        backgroundColor: card.tone,
                      }}
                    />
                  </div>
                  <div
                    style={{
                      marginTop: 10,
                      fontFamily: FONTS.mono,
                      fontSize: 13,
                      color: STAGE.textMuted,
                      whiteSpace: 'nowrap',
                      overflow: 'hidden',
                      textOverflow: 'ellipsis',
                    }}
                  >
                    {card.snippet}
                  </div>
                </MotionCard>
              );
            })}

            {/* Calm total summary bar directly beneath the 3 cards */}
            <MotionCard
              surface="glass"
              delay={96}
              duration={16}
              offsetY={12}
              radius={RADII.tile}
              padding="14px 22px"
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                marginTop: 4,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                <span
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 16,
                    fontWeight: 600,
                    color: STAGE.textSecondary,
                  }}
                >
                  개발 프로세스 합계 (실측)
                </span>
                <div
                  style={{
                    width: 220,
                    height: 8,
                    borderRadius: RADII.pill,
                    overflow: 'hidden',
                    display: 'flex',
                    backgroundColor: 'rgba(255,255,255,0.08)',
                  }}
                >
                  <div style={{ width: '57%', backgroundColor: UNSWAP_TONE.protected }} />
                  <div style={{ width: '33%', backgroundColor: UNSWAP_TONE.caution }} />
                  <div style={{ width: '10%', backgroundColor: '#D2D2D8' }} />
                </div>
              </div>
              <span
                style={{
                  fontFamily: FONTS.mono,
                  fontSize: 19,
                  fontWeight: 700,
                  color: UNSWAP_TONE.caution,
                  fontVariantNumeric: 'tabular-nums',
                }}
              >
                1.19GB / 12.86GB 사용 중
              </span>
            </MotionCard>
          </div>
        </div>
      ) : null}

      {/* Beat 1B: Concave 3D perspective 3-card fan previewing Unswap's views */}
      {fanEnter > 0.005 ? (
        <div
          style={{
            position: 'absolute',
            inset: 0,
            opacity: fanEnter,
          }}
        >
          <div
            style={{
              position: 'absolute',
              left: LAYOUT.safeMarginX,
              right: LAYOUT.safeMarginX,
              top: 86,
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              textAlign: 'center',
              gap: 10,
            }}
          >
            <KineticText
              delay={188}
              duration={14}
              yOffset={10}
              masked={false}
              fontFamily={FONTS.mono}
              color={UNSWAP_TONE.safe}
              style={{ fontSize: 16, fontWeight: 700, letterSpacing: '0.03em' }}
            >
              <div
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  padding: '7px 18px',
                  borderRadius: RADII.pill,
                  backgroundColor: 'rgba(14, 14, 16, 0.92)',
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.38)}`,
                  boxShadow: '0 8px 24px rgba(0, 0, 0, 0.58)',
                }}
              >
                개발 프로세스 · 대시보드 · 개발자 캐시
              </div>
            </KineticText>
            <KineticText
              as="h2"
              delay={194}
              duration={16}
              style={{ ...TYPE.sectionTitle, fontSize: 50 }}
            >
              남아 있는 메모리, 한눈에 확인
            </KineticText>
          </div>

          <div
            style={{
              position: 'absolute',
              left: 0,
              right: 0,
              top: 238,
              height: 610,
              perspective: 1400,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            {FAN_CARDS.map((card) => {
              const cardHeight = Math.round(
                card.width * (LAYOUT.screenshotNativeHeight / LAYOUT.screenshotNativeWidth),
              );
              const slideFromCenter = card.xOffset * (0.28 + 0.72 * fanEnter);
              const swayX =
                card.xOffset === 0
                  ? 0
                  : Math.sign(card.xOffset) * fanDrift * 14;
              const angleY =
                card.rotateY * (0.45 + 0.55 * fanEnter) +
                (card.isCenter ? 0 : Math.sign(card.rotateY) * -fanDrift * 2.5);
              const zPos = card.zOffset * fanEnter;
              const scale = card.isCenter
                ? 0.92 + 0.08 * fanEnter
                : 0.88 + 0.06 * fanEnter;

              return (
                <div
                  key={card.id}
                  style={{
                    position: 'absolute',
                    width: card.width,
                    zIndex: card.zIndex,
                    transform: `translate3d(${slideFromCenter + swayX}px, ${(1 - fanEnter) * 26}px, ${zPos}px) rotateY(${angleY}deg) scale(${scale})`,
                    transformStyle: 'preserve-3d',
                    borderRadius: RADII.card,
                    backgroundColor: STAGE.darkSurface,
                    border: `1px solid ${card.isCenter ? hexAlpha(UNSWAP_TONE.safe, 0.5) : hexAlpha(card.accent, 0.3)}`,
                    boxShadow: card.isCenter
                      ? `0 34px 90px rgba(0, 0, 0, 0.82), 0 0 56px ${hexAlpha(UNSWAP_TONE.safe, 0.16)}`
                      : '0 26px 68px rgba(0, 0, 0, 0.72)',
                    overflow: 'hidden',
                  }}
                >
                  {/* Crisp header pill strip keeping bottom edge uncluttered above CaptionBar */}
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      padding: '12px 18px',
                      backgroundColor: 'rgba(20, 20, 24, 0.96)',
                      borderBottom: `1px solid ${STAGE.darkBorderSubtle}`,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
                      <span
                        style={{
                          width: 9,
                          height: 9,
                          borderRadius: '50%',
                          backgroundColor: card.accent,
                        }}
                      />
                      <span
                        style={{
                          fontFamily: FONTS.sans,
                          fontSize: 17,
                          fontWeight: 700,
                          color: STAGE.textPrimary,
                        }}
                      >
                        {card.title}
                      </span>
                    </div>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 13,
                        color: STAGE.textSecondary,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      {card.meta}
                    </span>
                  </div>

                  <Img
                    src={staticFile(card.src)}
                    alt={card.title}
                    style={{
                      width: card.width,
                      height: cardHeight,
                      display: 'block',
                      objectFit: 'cover',
                    }}
                  />
                </div>
              );
            })}
          </div>
        </div>
      ) : null}
    </div>
  );

  if (!includeBackground) {
    return content;
  }

  return (
    <BackgroundStage
      ambientGlow={
        fanEnter > 0.05
          ? `radial-gradient(ellipse 68% 58% at 50% 54%, rgba(12, 59, 40, ${0.26 * fanEnter}) 0%, rgba(0, 0, 0, 0) 70%)`
          : 'radial-gradient(ellipse 58% 50% at 50% 48%, rgba(250, 184, 82, 0.05) 0%, rgba(0, 0, 0, 0) 72%)'
      }
    >
      {content}
    </BackgroundStage>
  );
};
