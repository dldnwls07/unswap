import React from 'react';
import { Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import { Layers, ShieldCheck, Sliders } from 'lucide-react';
import {
  BackgroundStage,
  CalloutOverlay,
  ChapterMarker,
  KineticText,
  MacWindowFrame,
  MotionCard,
  ShowcaseCard,
} from '../components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  MEMORY_PALETTE,
  MOTION,
  PRODUCT,
  RADII,
  STAGE,
  SURFACE_ALPHA,
  UNSWAP_TONE,
} from '../design/theme';

export interface Scene02MeetUnswapProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

const HERO_CHIPS = ['macOS 15+', 'Apple Silicon', 'Menu Bar App', 'MIT'] as const;

const MEMORY_SEGMENTS = [
  { label: '앱', value: '7.17GB', pct: 29.9, color: MEMORY_PALETTE.dark.app },
  { label: '와이어드', value: '3.28GB', pct: 13.7, color: MEMORY_PALETTE.dark.wired },
  { label: '압축', value: '2.4GB', pct: 10.0, color: MEMORY_PALETTE.dark.compressed },
  { label: '여유', value: '11.14GB', pct: 46.4, color: MEMORY_PALETTE.dark.available },
] as const;

/**
 * Scene 02 (global 330..672, local 0..342): Hero squircle icon & brand reveal
 * flowing into dashboard-ko.png inside an emerald radial-glow ShowcaseCard.
 * Synced SFX (local): pop@14, chime@38, whoosh@142, click@222.
 */
export const Scene02MeetUnswap: React.FC<Scene02MeetUnswapProps> = ({
  includeBackground = true,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  // Beat 2A: Hero icon & wordmark (0..146)
  const iconEnter = interpolate(frame, [10, 38], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const beatAExit = interpolate(frame, [130, 148], [1, 0], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const beatAShiftY = interpolate(frame, [130, 148], [0, -34], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const beatAShiftX = interpolate(frame, [130, 148], [0, -140], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const beatAScale = (0.9 + 0.1 * iconEnter) * interpolate(frame, [130, 148], [1, 0.86], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  // Gentle emerald halo settle (zero blinking, pure calm breathing)
  const haloOpacity = 0.72 + 0.22 * Math.sin(interpolate(frame, [0, 150], [0, Math.PI * 1.4]));

  // Beat 2B: Dashboard emerald ShowcaseCard (142..342)
  const showcaseVisible = frame >= 136;

  // Memory bar highlight bar animation synced with click @ local 222
  const barFill = interpolate(frame, [224, 250], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const content = (
    <div style={{ position: 'absolute', inset: 0, overflow: 'hidden' }}>
      <ChapterMarker
        number="02"
        title="Unswap v0.6.2"
        variant="popped"
        startFrame={14}
        holdFrames={44}
        accentColor={UNSWAP_TONE.safe}
      />

      {/* Beat 2A: Centered squircle icon + wordmark + tagline */}
      {beatAExit > 0.005 ? (
        <div
          style={{
            position: 'absolute',
            inset: 0,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            justifyContent: 'center',
            paddingBottom: 68,
            opacity: beatAExit,
            transform: `translate3d(${beatAShiftX}px, ${beatAShiftY}px, 0) scale(${beatAScale})`,
            transformOrigin: 'center center',
          }}
        >
          {/* Ambient emerald halo behind squircle */}
          <div
            style={{
              position: 'relative',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              marginBottom: 34,
            }}
          >
            <div
              style={{
                position: 'absolute',
                width: 420,
                height: 420,
                borderRadius: '50%',
                background:
                  'radial-gradient(circle, rgba(102, 217, 143, 0.24) 0%, rgba(12, 59, 40, 0.14) 44%, rgba(0, 0, 0, 0) 72%)',
                opacity: iconEnter * haloOpacity,
                pointerEvents: 'none',
              }}
            />
            <div
              style={{
                position: 'relative',
                width: 240,
                height: 240,
                borderRadius: Math.round(240 * RADII.iconSquircleRatio),
                overflow: 'hidden',
                border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.36)}`,
                boxShadow:
                  '0 34px 90px rgba(0, 0, 0, 0.8), 0 0 64px rgba(102, 217, 143, 0.2)',
                opacity: iconEnter,
              }}
            >
              <Img
                src={staticFile(ASSETS.heroIcon)}
                alt="Unswap app icon"
                style={{ width: '100%', height: '100%', display: 'block' }}
              />
            </div>
          </div>

          <KineticText delay={20} duration={18} yOffset={16}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 18 }}>
              <span
                style={{
                  fontFamily: FONTS.sans,
                  fontSize: 80,
                  fontWeight: 700,
                  letterSpacing: '-0.035em',
                  lineHeight: 1.05,
                  color: STAGE.textPrimary,
                }}
              >
                {PRODUCT.name}
              </span>
              <span
                style={{
                  fontFamily: FONTS.mono,
                  fontSize: 22,
                  fontWeight: 700,
                  color: UNSWAP_TONE.safe,
                  backgroundColor: hexAlpha(UNSWAP_TONE.safe, SURFACE_ALPHA.badgeFill),
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.42)}`,
                  borderRadius: RADII.pill,
                  padding: '8px 18px',
                  marginTop: 8,
                }}
              >
                {PRODUCT.version}
              </span>
            </div>
          </KineticText>

          <KineticText
            as="p"
            delay={32}
            duration={18}
            yOffset={14}
            color={STAGE.textSecondary}
            style={{
              fontSize: 30,
              fontWeight: 500,
              letterSpacing: '-0.02em',
              marginTop: 18,
              textAlign: 'center',
            }}
          >
            {PRODUCT.taglineKo}
          </KineticText>

          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: 12,
              marginTop: 30,
            }}
          >
            {HERO_CHIPS.map((chip, idx) => {
              const chipEnter = interpolate(frame, [44 + idx * 5, 58 + idx * 5], [0, 1], {
                easing: easeOut,
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              });
              return (
                <div
                  key={chip}
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 16,
                    fontWeight: 600,
                    color: STAGE.textSecondary,
                    backgroundColor: 'rgba(20, 20, 24, 0.88)',
                    border: `1px solid ${STAGE.darkBorder}`,
                    borderRadius: RADII.pill,
                    padding: '9px 18px',
                    opacity: chipEnter,
                    transform: `translate3d(0, ${(1 - chipEnter) * 10}px, 0)`,
                  }}
                >
                  {chip}
                </div>
              );
            })}
          </div>
        </div>
      ) : null}

      {/* Beat 2B: Emerald radial-glow ShowcaseCard with dashboard-ko.png + side inspector */}
      {showcaseVisible ? (
        <div
          style={{
            position: 'absolute',
            left: 0,
            right: 0,
            top: 86,
            display: 'flex',
            justifyContent: 'center',
            alignItems: 'center',
          }}
        >
          <ShowcaseCard
            variant="emerald"
            width={1340}
            padding={26}
            enterDelay={142}
            enterDuration={20}
            breadcrumb={`${PRODUCT.name} ${PRODUCT.version} > 대시보드`}
            headerLeft={
              <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                <div
                  style={{
                    width: 34,
                    height: 34,
                    borderRadius: Math.round(34 * RADII.iconSquircleRatio),
                    overflow: 'hidden',
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.42)}`,
                    flexShrink: 0,
                  }}
                >
                  <Img
                    src={staticFile(ASSETS.heroIcon)}
                    alt="Unswap icon"
                    style={{ width: '100%', height: '100%', display: 'block' }}
                  />
                </div>
                <span
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 20,
                    fontWeight: 700,
                    letterSpacing: '-0.015em',
                    color: STAGE.textPrimary,
                  }}
                >
                  {PRODUCT.name}
                </span>
                <span
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 13,
                    fontWeight: 700,
                    color: UNSWAP_TONE.safe,
                    backgroundColor: hexAlpha(UNSWAP_TONE.safe, SURFACE_ALPHA.badgeFill),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.34)}`,
                    borderRadius: RADII.pill,
                    padding: '4px 10px',
                  }}
                >
                  Apple Silicon
                </span>
              </div>
            }
          >
            <div style={{ display: 'flex', alignItems: 'center', gap: 34 }}>
              {/* Sharp ~0.91x native macOS dashboard screenshot */}
              <MacWindowFrame src={ASSETS.dashboardKo} width={788} alt="Unswap 대시보드">
                {/* Callout 1: click lands at local 222 (global 552) */}
                <CalloutOverlay
                  target={{ x: 0.284, y: 0.334, w: 0.696, h: 0.082 }}
                  tone="safe"
                  startFrame={198}
                  glideDuration={24}
                  cursorFrom={{ x: 0.84, y: 0.72 }}
                  label="여유 10.9GB / 24GB · 스왑 0KB"
                  labelPosition="bottom"
                  borderRadius={8}
                />
                {/* Callout 2: secondary calm pulse on Liquid Glass footer capsule */}
                <CalloutOverlay
                  target={{ x: 0.014, y: 0.935, w: 0.236, h: 0.056 }}
                  tone="protected"
                  startFrame={262}
                  glideDuration={18}
                  cursorFrom={{ x: 0.38, y: 0.78 }}
                  label="Liquid Glass 제어 바"
                  labelPosition="top"
                  borderRadius={999}
                />
              </MacWindowFrame>

              {/* Crisp right vector summary cards */}
              <div
                style={{
                  flex: 1,
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 18,
                  minWidth: 0,
                }}
              >
                <MotionCard
                  surface="dark"
                  delay={168}
                  duration={16}
                  offsetX={18}
                  offsetY={0}
                  radius={RADII.card}
                  padding={24}
                  accentBorder={hexAlpha(UNSWAP_TONE.safe, 0.3)}
                >
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      marginBottom: 14,
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
                      <ShieldCheck size={18} color={UNSWAP_TONE.safe} strokeWidth={2.2} />
                      <span
                        style={{
                          fontFamily: FONTS.sans,
                          fontSize: 18,
                          fontWeight: 700,
                          color: STAGE.textPrimary,
                        }}
                      >
                        Unswap 상태
                      </span>
                    </div>
                    <span
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 6,
                        padding: '4px 11px',
                        borderRadius: RADII.pill,
                        fontFamily: FONTS.sans,
                        fontSize: 13,
                        fontWeight: 700,
                        color: UNSWAP_TONE.safe,
                        backgroundColor: hexAlpha(UNSWAP_TONE.safe, SURFACE_ALPHA.badgeFill),
                        border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.36)}`,
                      }}
                    >
                      <span
                        style={{
                          width: 7,
                          height: 7,
                          borderRadius: '50%',
                          backgroundColor: UNSWAP_TONE.safe,
                        }}
                      />
                      여유
                    </span>
                  </div>

                  <div style={{ display: 'flex', alignItems: 'baseline', gap: 8 }}>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 38,
                        fontWeight: 700,
                        color: STAGE.textPrimary,
                        fontVariantNumeric: 'tabular-nums',
                        letterSpacing: '-0.03em',
                      }}
                    >
                      10.9GB
                    </span>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 16,
                        color: STAGE.textMuted,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      사용 가능 / 전체 24GB
                    </span>
                  </div>

                  {/* Crisp 4-color MemoryPalette bar */}
                  <div
                    style={{
                      marginTop: 16,
                      height: 10,
                      width: '100%',
                      borderRadius: RADII.pill,
                      overflow: 'hidden',
                      display: 'flex',
                      backgroundColor: 'rgba(255, 255, 255, 0.08)',
                    }}
                  >
                    {MEMORY_SEGMENTS.map((seg) => (
                      <div
                        key={seg.label}
                        style={{
                          width: `${seg.pct * barFill}%`,
                          height: '100%',
                          backgroundColor: seg.color,
                        }}
                      />
                    ))}
                  </div>

                  <div
                    style={{
                      marginTop: 14,
                      display: 'grid',
                      gridTemplateColumns: '1fr 1fr',
                      gap: '10px 14px',
                      fontFamily: FONTS.mono,
                      fontSize: 14,
                      fontVariantNumeric: 'tabular-nums',
                    }}
                  >
                    <div style={{ color: STAGE.textSecondary }}>
                      스왑 <strong style={{ color: STAGE.textPrimary }}>0KB</strong>
                    </div>
                    <div style={{ color: STAGE.textSecondary, textAlign: 'right' }}>
                      탐지 <strong style={{ color: STAGE.textPrimary }}>10개</strong>
                    </div>
                    <div style={{ color: STAGE.textSecondary }}>
                      캐시 <strong style={{ color: STAGE.textPrimary }}>5개 · 1.67GB</strong>
                    </div>
                    <div style={{ color: STAGE.textSecondary, textAlign: 'right' }}>
                      확보 <strong style={{ color: UNSWAP_TONE.safe }}>581.7MB</strong>
                    </div>
                  </div>
                </MotionCard>

                <MotionCard
                  surface="light"
                  delay={258}
                  duration={16}
                  offsetX={18}
                  offsetY={0}
                  radius={RADII.card}
                  padding={22}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10, marginBottom: 8 }}>
                    <Sliders size={18} color="#2461B8" strokeWidth={2.2} />
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 18,
                        fontWeight: 700,
                        color: STAGE.lightTextPrimary,
                      }}
                    >
                      Liquid Glass 제어 바
                    </span>
                  </div>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 15,
                      fontWeight: 500,
                      lineHeight: 1.5,
                      color: STAGE.lightTextSecondary,
                      wordBreak: 'keep-all',
                    }}
                  >
                    macOS 26+에서 설정·일시정지·종료 등 제어 계층에만 절제해 적용합니다.
                  </div>
                </MotionCard>

                <MotionCard
                  surface="glass"
                  delay={274}
                  duration={16}
                  offsetX={14}
                  offsetY={0}
                  radius={RADII.tile}
                  padding="16px 20px"
                  style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <Layers size={17} color={UNSWAP_TONE.safe} strokeWidth={2} />
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 15,
                        fontWeight: 600,
                        color: STAGE.textSecondary,
                      }}
                    >
                      MacBook Pro (14-inch, M5 Pro)
                    </span>
                  </div>
                  <span
                    style={{
                      fontFamily: FONTS.mono,
                      fontSize: 13,
                      color: STAGE.textMuted,
                      fontVariantNumeric: 'tabular-nums',
                    }}
                  >
                    macOS 27.3
                  </span>
                </MotionCard>
              </div>
            </div>
          </ShowcaseCard>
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
        showcaseVisible
          ? 'radial-gradient(ellipse 68% 60% at 50% 48%, rgba(12, 59, 40, 0.24) 0%, rgba(0, 0, 0, 0) 70%)'
          : 'radial-gradient(ellipse 46% 46% at 50% 44%, rgba(102, 217, 143, 0.14) 0%, rgba(0, 0, 0, 0) 68%)'
      }
    >
      {content}
    </BackgroundStage>
  );
};
