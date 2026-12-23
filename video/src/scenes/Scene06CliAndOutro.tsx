import React from 'react';
import { AbsoluteFill, Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import {
  CheckCircle2,
  Eye,
  FileSearch,
  ShieldCheck,
  Terminal,
} from 'lucide-react';
import {
  BackgroundStage,
  ChapterMarker,
  KineticText,
  MotionCard,
  SplineConnector,
} from '../components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  LAYOUT,
  MOTION,
  PRODUCT,
  RADII,
  STAGE,
  SURFACE_ALPHA,
  TYPE,
  UNSWAP_TONE,
  UNSWAP_TONE_LIGHT,
} from '../design/theme';

interface CliLine {
  readonly command: string;
  readonly hint?: string;
  readonly delay: number;
  readonly accent?: string;
}

const CLI_COMMANDS: readonly CliLine[] = [
  {
    command: 'unswap-cli scan --json',
    hint: '→ dev procs 1.19GB · memory pressure 25%',
    delay: 34,
  },
  {
    command: 'unswap-cli explain <pid>',
    hint: '→ 5 evidence checks · quiet window 90s',
    delay: 52,
  },
  {
    command: 'unswap-cli clean <pid> --dry-run',
    hint: '→ pre-check only · SIGTERM (no SIGKILL)',
    delay: 70,
    accent: UNSWAP_TONE.caution,
  },
  {
    command: 'unswap-cli caches',
    hint: '→ 40 allowlist roots · 1.47GB safe · 1 blocked',
    delay: 88,
  },
] as const;

const PLUGIN_COMMANDS: readonly CliLine[] = [
  {
    command: PRODUCT.pluginAdd,
    delay: 108,
    accent: UNSWAP_TONE.protected,
  },
  {
    command: PRODUCT.pluginInstall,
    delay: 120,
    accent: UNSWAP_TONE.safe,
  },
] as const;

const SKILL_STEPS = [
  {
    num: '01',
    title: '읽기 (Read first)',
    desc: 'SessionStart 요약과 scan · caches 조회 전용으로 먼저 확인',
    icon: <Eye size={20} strokeWidth={2.2} />,
    tone: UNSWAP_TONE_LIGHT.protected,
    delay: 128,
  },
  {
    num: '02',
    title: 'dry-run 미리보기',
    desc: '변경 전 반드시 --dry-run으로 대상과 판정 근거 사전 점검',
    icon: <FileSearch size={20} strokeWidth={2.2} />,
    tone: UNSWAP_TONE_LIGHT.caution,
    delay: 144,
  },
  {
    num: '03',
    title: '이름으로 승인',
    desc: '명시 승인 후 실행 · 임의 kill · rm 명령 호출 절대 금지',
    icon: <CheckCircle2 size={20} strokeWidth={2.2} />,
    tone: UNSWAP_TONE_LIGHT.safe,
    delay: 160,
  },
] as const;

const SPEC_PILLS = [
  { label: 'macOS 15+', sub: 'Sequoia 이상', accent: UNSWAP_TONE.protected, surface: 'dark' as const },
  { label: 'Apple Silicon', sub: 'arm64 전용', accent: UNSWAP_TONE.safe, surface: 'light' as const },
  { label: 'MIT', sub: 'Open Source', accent: UNSWAP_TONE.protected, surface: 'dark' as const },
  { label: '유휴 RAM 50–65MB', sub: '<80MB · CPU <1%', accent: UNSWAP_TONE.safe, surface: 'light' as const },
  { label: '텔레메트리 없음', sub: '주 1회 릴리즈 확인만', accent: UNSWAP_TONE.safe, surface: 'dark' as const },
] as const;

export interface Scene06CliAndOutroProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

/**
 * Scene 06 — CLI, Claude Code Plugin, Spec Strip & Hero Outro (390f, global 1890..2280)
 * Beat 6A (0..208): Dark D2Coding terminal card + SplineConnector -> light SKILL.md workflow card.
 * Beat 6B (202..266): Calm spec proof strip (macOS 15+, arm64, MIT, 50-65MB RAM, zero telemetry).
 * Beat 6C (262..390): Serene hero squircle icon + Unswap v0.6.2 + tagline + GitHub CTA
 *                     framed by live halftone dots (mirrors reference 10-outro.jpg).
 */
export const Scene06CliAndOutro: React.FC<Scene06CliAndOutroProps> = ({
  includeBackground = true,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  // Fade chapter marker out gracefully before Beat 6C Hero Outro
  const markerExit = interpolate(frame, [246, 262], [1, 0], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  // Beat 6B wrapper timing
  const specExit = interpolate(frame, [252, 266], [1, 0], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  // Beat 6C Hero Outro entrance & serene lock (no bounce, calm settle before f326, holds to f390)
  const outroEnter = interpolate(frame, [262, 286], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const iconSettle = interpolate(frame, [264, 290], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const ctaEnter = interpolate(frame, [286, 308], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const footnoteEnter = interpolate(frame, [296, 316], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const terminalHeaderOpacity = interpolate(frame, [16, 30], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const content = (
    <AbsoluteFill>
      {markerExit > 0.005 ? (
        <div style={{ opacity: markerExit }}>
          <ChapterMarker
            number="06"
            title="CLI & Claude Code 워크플로우"
            variant="badge"
            startFrame={14}
          />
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
              opacity: terminalHeaderOpacity,
              zIndex: 30,
            }}
          >
            <Terminal size={15} color={UNSWAP_TONE.safe} />
            unswap-cli · Claude Code Plugin
          </div>
        </div>
      ) : null}

      {/* Beat 6A — Terminal CLI Card + SplineConnector + Light SKILL.md Card */}
      <SplineConnector
        from={{ x: 1044, y: 492 }}
        to={{ x: 1136, y: 452 }}
        color={UNSWAP_TONE.safe}
        strokeWidth={2.6}
        delay={118}
        duration={20}
        exitFrame={192}
        exitDuration={14}
        showTravelDot
        travelDotRadius={4.5}
        travelPeriod={48}
        arrowHead
      />

      {/* Left: Dark D2Coding Terminal Card */}
      <MotionCard
        surface="dark"
        accentBorder="rgba(255, 255, 255, 0.14)"
        delay={4}
        duration={18}
        exitFrame={192}
        exitDuration={16}
        offsetY={22}
        padding={0}
        radius={24}
        width={948}
        height={574}
        style={{
          position: 'absolute',
          left: LAYOUT.safeMarginX,
          top: 184,
          overflow: 'hidden',
          display: 'flex',
          flexDirection: 'column',
        }}
      >
        {/* macOS terminal titlebar */}
        <div
          style={{
            height: 50,
            padding: '0 22px',
            backgroundColor: STAGE.darkSidebar,
            borderBottom: '1px solid rgba(255, 255, 255, 0.08)',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            flexShrink: 0,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
            <span style={{ width: 12, height: 12, borderRadius: '50%', backgroundColor: '#FF5F57' }} />
            <span style={{ width: 12, height: 12, borderRadius: '50%', backgroundColor: '#FEBC2E' }} />
            <span style={{ width: 12, height: 12, borderRadius: '50%', backgroundColor: '#28C840' }} />
          </div>
          <span
            style={{
              fontFamily: FONTS.latinMono,
              fontSize: 14,
              fontWeight: 600,
              color: STAGE.textMuted,
            }}
          >
            zsh — unswap-cli · {PRODUCT.version}
          </span>
          <span style={{ width: 54 }} />
        </div>

        {/* Monospace terminal body */}
        <div
          style={{
            flex: 1,
            padding: '28px 32px',
            display: 'flex',
            flexDirection: 'column',
            justifyContent: 'space-between',
            fontFamily: FONTS.mono,
          }}
        >
          <div style={{ display: 'flex', flexDirection: 'column', gap: 18 }}>
            {CLI_COMMANDS.map((line) => {
              const t = interpolate(frame, [line.delay, line.delay + 12], [0, 1], {
                easing: easeOut,
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              });
              return (
                <div
                  key={line.command}
                  style={{
                    opacity: t,
                    transform: `translate3d(0, ${(1 - t) * 8}px, 0)`,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 12, fontSize: 20, fontWeight: 700 }}>
                    <span style={{ color: UNSWAP_TONE.safe }}>$</span>
                    <span style={{ color: line.accent ?? STAGE.textPrimary }}>{line.command}</span>
                  </div>
                  {line.hint ? (
                    <div
                      style={{
                        marginTop: 5,
                        paddingLeft: 26,
                        fontSize: 15.5,
                        fontWeight: 500,
                        color: STAGE.textMuted,
                      }}
                    >
                      {line.hint}
                    </div>
                  ) : null}
                </div>
              );
            })}
          </div>

          <div
            style={{
              borderTop: '1px solid rgba(255, 255, 255, 0.08)',
              paddingTop: 20,
              display: 'flex',
              flexDirection: 'column',
              gap: 12,
            }}
          >
            <div
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 12,
                fontWeight: 700,
                letterSpacing: '0.09em',
                color: STAGE.textMuted,
                opacity: interpolate(frame, [100, 112], [0, 1], {
                  extrapolateLeft: 'clamp',
                  extrapolateRight: 'clamp',
                }),
              }}
            >
              CLAUDE CODE PLUGIN
            </div>

            {PLUGIN_COMMANDS.map((line) => {
              const t = interpolate(frame, [line.delay, line.delay + 12], [0, 1], {
                easing: easeOut,
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              });
              return (
                <div
                  key={line.command}
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: 12,
                    fontSize: 18.5,
                    fontWeight: 700,
                    opacity: t,
                    transform: `translate3d(0, ${(1 - t) * 8}px, 0)`,
                  }}
                >
                  <span style={{ color: UNSWAP_TONE.safe }}>$</span>
                  <span style={{ color: line.accent ?? STAGE.textPrimary }}>{line.command}</span>
                </div>
              );
            })}

            {/* Calm steady terminal cursor (no harsh blinking) */}
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 10,
                marginTop: 2,
                opacity: interpolate(frame, [132, 144], [0, 0.8], {
                  extrapolateLeft: 'clamp',
                  extrapolateRight: 'clamp',
                }),
              }}
            >
              <span style={{ color: UNSWAP_TONE.safe, fontSize: 18, fontWeight: 700 }}>$</span>
              <span
                style={{
                  width: 10,
                  height: 20,
                  borderRadius: 2,
                  backgroundColor: UNSWAP_TONE.safe,
                  opacity: 0.72,
                }}
              />
            </div>
          </div>
        </div>
      </MotionCard>

      {/* Right: Crisp Light Claude Code Skill Safety Card */}
      <MotionCard
        surface="light"
        accentBorder="rgba(0, 0, 0, 0.08)"
        delay={112}
        duration={18}
        exitFrame={192}
        exitDuration={16}
        offsetX={18}
        offsetY={16}
        padding="34px 36px"
        radius={24}
        width={688}
        height={574}
        style={{
          position: 'absolute',
          left: 1136,
          top: 184,
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
        }}
      >
        <div>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
            <span
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 13.5,
                fontWeight: 700,
                color: UNSWAP_TONE_LIGHT.protected,
                backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.protected, 0.1),
                border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.protected, 0.28)}`,
                borderRadius: RADII.pill,
                padding: '6px 14px',
              }}
            >
              skills/unswap/SKILL.md
            </span>
            <span
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 13,
                fontWeight: 700,
                color: UNSWAP_TONE_LIGHT.safe,
              }}
            >
              ● Read-only First
            </span>
          </div>

          <div
            style={{
              marginTop: 22,
              fontFamily: FONTS.sans,
              fontSize: 32,
              fontWeight: 800,
              letterSpacing: '-0.025em',
              color: STAGE.lightTextPrimary,
            }}
          >
            안전 워크플로우 규칙
          </div>

          <div style={{ marginTop: 28, display: 'flex', flexDirection: 'column', gap: 16 }}>
            {SKILL_STEPS.map((step) => {
              const t = interpolate(frame, [step.delay, step.delay + 14], [0, 1], {
                easing: easeOut,
                extrapolateLeft: 'clamp',
                extrapolateRight: 'clamp',
              });
              return (
                <div
                  key={step.num}
                  style={{
                    display: 'flex',
                    alignItems: 'flex-start',
                    gap: 16,
                    padding: '18px 20px',
                    borderRadius: 16,
                    backgroundColor: STAGE.lightSurfaceSoft,
                    border: '1px solid rgba(0, 0, 0, 0.06)',
                    opacity: 0.25 + 0.75 * t,
                    transform: `translate3d(${(1 - t) * 12}px, 0, 0)`,
                  }}
                >
                  <div
                    style={{
                      width: 40,
                      height: 40,
                      borderRadius: 12,
                      backgroundColor: hexAlpha(step.tone, 0.12),
                      color: step.tone,
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      flexShrink: 0,
                    }}
                  >
                    {step.icon}
                  </div>
                  <div>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                      <span
                        style={{
                          fontFamily: FONTS.latinMono,
                          fontSize: 13.5,
                          fontWeight: 700,
                          color: step.tone,
                        }}
                      >
                        {step.num}
                      </span>
                      <span
                        style={{
                          fontFamily: FONTS.sans,
                          fontSize: 21,
                          fontWeight: 700,
                          letterSpacing: '-0.02em',
                          color: STAGE.lightTextPrimary,
                        }}
                      >
                        {step.title}
                      </span>
                    </div>
                    <div
                      style={{
                        marginTop: 5,
                        fontFamily: FONTS.sans,
                        fontSize: 15.5,
                        fontWeight: 500,
                        lineHeight: 1.4,
                        color: STAGE.lightTextSecondary,
                        wordBreak: 'keep-all',
                      }}
                    >
                      {step.desc}
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        <div
          style={{
            padding: '14px 18px',
            borderRadius: 14,
            backgroundColor: '#F2FAF5',
            border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.3)}`,
            display: 'flex',
            alignItems: 'center',
            gap: 10,
            fontFamily: FONTS.mono,
            fontSize: 14.5,
            fontWeight: 700,
            color: UNSWAP_TONE_LIGHT.safe,
          }}
        >
          <ShieldCheck size={18} strokeWidth={2.3} />
          zero shell kill · zero rm — Unswap 검증 경로만 사용
        </div>
      </MotionCard>

      {/* Beat 6B (202..266) — Calm Spec Proof Strip */}
      {frame >= 200 && specExit > 0.005 ? (
        <div
          style={{
            position: 'absolute',
            left: LAYOUT.safeMarginX,
            right: LAYOUT.safeMarginX,
            top: 256,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            opacity: specExit,
          }}
        >
          <KineticText
            as="h2"
            delay={204}
            duration={16}
            style={{
              ...TYPE.sectionTitle,
              fontSize: 52,
              textAlign: 'center',
            }}
          >
            가볍고 투명한 macOS 개발 도구
          </KineticText>

          <KineticText
            as="p"
            delay={210}
            duration={14}
            color={STAGE.textSecondary}
            style={{
              marginTop: 14,
              fontFamily: FONTS.mono,
              fontSize: 20,
              fontWeight: 500,
              textAlign: 'center',
            }}
          >
            실측 유휴 메모리 50–65MB · CPU &lt; 1% · MIT 오픈소스
          </KineticText>

          <div
            style={{
              marginTop: 58,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              flexWrap: 'wrap',
              gap: 20,
              width: '100%',
            }}
          >
            {SPEC_PILLS.map((pill, i) => {
              const isLight = pill.surface === 'light';
              return (
                <MotionCard
                  key={pill.label}
                  surface={pill.surface}
                  accentBorder={hexAlpha(
                    isLight ? UNSWAP_TONE_LIGHT.safe : pill.accent,
                    0.36,
                  )}
                  delay={212 + i * 5}
                  duration={16}
                  offsetY={20}
                  padding="24px 34px"
                  radius={22}
                  style={{
                    minWidth: 274,
                    display: 'flex',
                    flexDirection: 'column',
                    alignItems: 'center',
                    textAlign: 'center',
                  }}
                >
                  <span
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 26,
                      fontWeight: 800,
                      letterSpacing: '-0.02em',
                      color: isLight ? STAGE.lightTextPrimary : STAGE.textPrimary,
                      whiteSpace: 'nowrap',
                    }}
                  >
                    {pill.label}
                  </span>
                  <span
                    style={{
                      marginTop: 8,
                      fontFamily: FONTS.mono,
                      fontSize: 15,
                      fontWeight: 600,
                      color: isLight ? UNSWAP_TONE_LIGHT.safe : pill.accent,
                      whiteSpace: 'nowrap',
                    }}
                  >
                    {pill.sub}
                  </span>
                </MotionCard>
              );
            })}
          </div>
        </div>
      ) : null}

      {/* Beat 6C (262..390) — Serene Hero Outro Card framed by live halftone dots (mirrors 10-outro.jpg) */}
      {frame >= 260 ? (
        <div
          style={{
            position: 'absolute',
            left: '50%',
            top: 156,
            width: 1180,
            height: 606,
            marginLeft: -590,
            borderRadius: 32,
            background:
              'radial-gradient(ellipse 72% 62% at 50% 24%, rgba(12, 59, 40, 0.56) 0%, rgba(14, 14, 16, 0.94) 62%, rgba(10, 10, 12, 0.97) 100%)',
            border: '1px solid rgba(102, 217, 143, 0.30)',
            boxShadow:
              '0 36px 96px rgba(0, 0, 0, 0.78), 0 0 80px rgba(102, 217, 143, 0.10)',
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            justifyContent: 'center',
            padding: '48px 72px',
            boxSizing: 'border-box',
            overflow: 'hidden',
            opacity: outroEnter,
            transform: `translate3d(0, ${(1 - outroEnter) * 18}px, 0) scale(${
              0.965 + 0.035 * outroEnter
            })`,
          }}
        >
          {/* Crisp top edge specular highlight */}
          <div
            style={{
              position: 'absolute',
              top: 0,
              left: '16%',
              right: '16%',
              height: 1,
              background:
                'linear-gradient(90deg, rgba(102,217,143,0) 0%, rgba(102,217,143,0.48) 50%, rgba(102,217,143,0) 100%)',
            }}
          />

          {/* Hero App Icon Squircle (168x168) */}
          <div
            style={{
              width: 168,
              height: 168,
              borderRadius: Math.round(168 * RADII.iconSquircleRatio),
              overflow: 'hidden',
              boxShadow:
                '0 22px 60px rgba(0, 0, 0, 0.68), 0 0 64px rgba(102, 217, 143, 0.24)',
              border: '1px solid rgba(255, 255, 255, 0.14)',
              transform: `translate3d(0, ${(1 - iconSettle) * 12}px, 0) scale(${
                0.94 + 0.06 * iconSettle
              })`,
            }}
          >
            <Img
              src={staticFile(ASSETS.heroIcon)}
              alt="Unswap App Icon"
              style={{ width: '100%', height: '100%', display: 'block' }}
            />
          </div>

          {/* Wordmark + version pill */}
          <div
            style={{
              marginTop: 34,
              display: 'flex',
              alignItems: 'center',
              gap: 18,
              opacity: iconSettle,
              transform: `translate3d(0, ${(1 - iconSettle) * 10}px, 0)`,
            }}
          >
            <span
              style={{
                fontFamily: FONTS.sans,
                ...TYPE.heroTitle,
                color: STAGE.textPrimary,
                letterSpacing: '-0.035em',
              }}
            >
              {PRODUCT.name}
            </span>
            <span
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 22,
                fontWeight: 700,
                color: UNSWAP_TONE.safe,
                backgroundColor: hexAlpha(UNSWAP_TONE.safe, SURFACE_ALPHA.badgeFill),
                border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.42)}`,
                borderRadius: RADII.pill,
                padding: '7px 18px',
                lineHeight: 1.1,
              }}
            >
              {PRODUCT.version}
            </span>
          </div>

          {/* Tagline */}
          <div
            style={{
              marginTop: 18,
              fontFamily: FONTS.sans,
              fontSize: 27,
              fontWeight: 500,
              letterSpacing: '-0.015em',
              color: 'rgba(255, 255, 255, 0.84)',
              textAlign: 'center',
              wordBreak: 'keep-all',
              opacity: ctaEnter,
              transform: `translate3d(0, ${(1 - ctaEnter) * 10}px, 0)`,
            }}
          >
            {PRODUCT.taglineKo}
          </div>

          {/* GitHub CTA pill */}
          <div
            style={{
              marginTop: 36,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 14,
              padding: '15px 32px',
              borderRadius: RADII.pill,
              backgroundColor: hexAlpha(UNSWAP_TONE.safe, 0.13),
              border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.46)}`,
              boxShadow: '0 12px 32px rgba(0, 0, 0, 0.42)',
              opacity: ctaEnter,
              transform: `translate3d(0, ${(1 - ctaEnter) * 8}px, 0)`,
            }}
          >
            <span
              style={{
                width: 10,
                height: 10,
                borderRadius: '50%',
                backgroundColor: UNSWAP_TONE.safe,
                boxShadow: `0 0 12px ${hexAlpha(UNSWAP_TONE.safe, 0.72)}`,
              }}
            />
            <span
              style={{
                fontFamily: FONTS.latinMono,
                fontSize: 24,
                fontWeight: 700,
                color: STAGE.textPrimary,
                letterSpacing: '-0.01em',
              }}
            >
              {PRODUCT.githubSlug}
            </span>
          </div>

          {/* Quiet factual micro-footnote */}
          <div
            style={{
              marginTop: 26,
              fontFamily: FONTS.mono,
              fontSize: 15.5,
              fontWeight: 500,
              color: STAGE.textMuted,
              letterSpacing: '0.01em',
              opacity: footnoteEnter,
            }}
          >
            Zero telemetry · Unsigned ad-hoc builds · Open source (MIT)
          </div>
        </div>
      ) : null}
    </AbsoluteFill>
  );

  if (!includeBackground) {
    return content;
  }

  return (
    <BackgroundStage
      dotOpacity={0.96}
      vignette={0.32}
      ambientGlow="radial-gradient(ellipse 64% 58% at 50% 48%, rgba(12, 59, 40, 0.22) 0%, rgba(0, 0, 0, 0) 70%)"
    >
      {content}
    </BackgroundStage>
  );
};
