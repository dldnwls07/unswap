import React from 'react';
import { AbsoluteFill, Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import {
  Check,
  Clock,
  FolderX,
  HardDrive,
  Lock,
  ShieldAlert,
  ShieldCheck,
  Trash2,
  TrendingUp,
} from 'lucide-react';
import {
  BackgroundStage,
  CalloutOverlay,
  ChapterMarker,
  MacWindowFrame,
  ShowcaseCard,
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

const ALLOWLIST_CHIPS = [
  'Xcode DerivedData',
  '~/.cache/uv',
  '~/.npm/_cacache',
  'SwiftPM',
  '*.tmp.<pid> (>1h)',
] as const;

const OWNER_ACTIVE_TOOLS = [
  'Gradle / Kotlin',
  'Xcode / xcodebuild',
  'npm / npx',
  'Yarn',
  'Homebrew',
] as const;

const SAFETY_CHECKS = [
  '소스 코드 및 인증/키 파일 제외됨',
  '허용 목록에 등록된 개발자 캐시 경로',
  '실제 폴더 확인됨 (심볼릭 링크 거부)',
  '캐시를 쓰는 도구가 실행 중이 아님',
] as const;

const EXCLUDED_AUTH = [
  '~/.npmrc',
  '~/.ssh',
  '~/.aws',
  '~/.netrc',
  '~/.pypirc',
  '~/.gnupg',
] as const;

const EXCLUDED_ML = [
  '~/.cache/huggingface',
  '~/.cache/torch',
  '~/.cache/wandb',
  '~/.cache/tensorflow',
  '.jupyter/runtime',
] as const;

/** Smoothly cross-faded inspector card slot keyed to a local frame window. */
const PhaseCard: React.FC<{
  readonly start: number;
  readonly end?: number;
  readonly surface: 'light' | 'dark';
  readonly accentBorder?: string;
  readonly children: React.ReactNode;
}> = ({ start, end, surface, accentBorder, children }) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  const enter = interpolate(frame, [start, start + 16], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const exit =
    end !== undefined
      ? interpolate(frame, [end - 12, end], [1, 0], {
          easing: easeInOut,
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        })
      : 1;

  const opacity = enter * exit;
  if (opacity <= 0.005) {
    return null;
  }

  const isLight = surface === 'light';
  const translateY = (1 - enter) * 20 - (1 - exit) * 14;

  return (
    <div
      style={{
        position: 'absolute',
        inset: 0,
        borderRadius: RADII.showcase,
        padding: '38px 40px',
        backgroundColor: isLight ? STAGE.lightSurface : STAGE.darkSurface,
        border: `1px solid ${
          accentBorder ?? (isLight ? STAGE.lightBorder : STAGE.darkBorder)
        }`,
        boxShadow: isLight
          ? '0 28px 72px rgba(0, 0, 0, 0.56)'
          : '0 28px 72px rgba(0, 0, 0, 0.68)',
        color: isLight ? STAGE.lightTextPrimary : STAGE.textPrimary,
        boxSizing: 'border-box',
        display: 'flex',
        flexDirection: 'column',
        justifyContent: 'space-between',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0) scale(${0.975 + 0.025 * enter})`,
      }}
    >
      {children}
    </div>
  );
};

export interface Scene05CachesAndMemoryProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

/**
 * Scene 05 — Allowlisted Developer Caches & Privacy Exclusions (402f, global 1500..1902)
 * Pairs caches-ko.png callouts (Xcode DerivedData 674.2MB safe verdict, red blocked
 * Gradle Wrapper row, recoverable Trash button & 4 safety checks) with alternating
 * light/dark vector cards highlighting 40 allowlist roots, 24h growth badge (>=2 GB/day),
 * owner-active blocking, and untouched auth/ML paths.
 */
export const Scene05CachesAndMemory: React.FC<Scene05CachesAndMemoryProps> = ({
  includeBackground = true,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);

  const eyebrowOpacity = interpolate(frame, [16, 30], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  // Left showcase width = 836 (MacWindowFrame 784x698 -> card height 816px, bottom reserve 140px)
  const content = (
    <AbsoluteFill>
      <ChapterMarker number="05" title="허용 목록 캐시 정리" variant="badge" startFrame={14} />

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
        <Trash2 size={15} color={UNSWAP_TONE.safe} />
        Trash Recovery · No Permanent rm
      </div>

      {/* Main two-column stage: top 124px, height 816px -> bottom 140px (>= 130px safe space) */}
      <div
        style={{
          position: 'absolute',
          left: LAYOUT.safeMarginX,
          right: LAYOUT.safeMarginX,
          top: 124,
          height: 816,
          display: 'flex',
          alignItems: 'stretch',
          justifyContent: 'space-between',
          gap: 48,
        }}
      >
        {/* Left: Emerald showcase framing caches-ko.png (inner h = 816 - 40 - 54 = 722px; 784x698 fits with 24px cushion) */}
        <ShowcaseCard
          variant="emerald"
          breadcrumb="Unswap v0.6.2 > 캐시"
          headerLeft={
            <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
              <Img
                src={staticFile(ASSETS.heroIcon)}
                alt="Unswap"
                style={{
                  width: 30,
                  height: 30,
                  borderRadius: Math.round(30 * RADII.iconSquircleRatio),
                  display: 'block',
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
                캐시 안전 스캔
              </span>
              <span
                style={{
                  fontFamily: FONTS.mono,
                  fontSize: 13.5,
                  fontWeight: 600,
                  color: UNSWAP_TONE.safe,
                  backgroundColor: hexAlpha(UNSWAP_TONE.safe, SURFACE_ALPHA.badgeFill),
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.34)}`,
                  borderRadius: RADII.pill,
                  padding: '4px 11px',
                  fontVariantNumeric: 'tabular-nums',
                }}
              >
                1.47GB 안전 · 1개 차단
              </span>
            </div>
          }
          width={836}
          height={816}
          padding={20}
          enterDelay={4}
          enterDuration={18}
        >
          <div style={{ display: 'flex', justifyContent: 'center', alignItems: 'center', flex: 1 }}>
            <MacWindowFrame
              src={ASSETS.cachesKo}
              width={784}
              maxScale={1.38}
              alt="Unswap 캐시 화면"
              focusSteps={[
                { frame: 40, x: 0.56, y: 0.23, zoom: 1.15, duration: 22 },
                { frame: 122, x: 0.45, y: 0.44, zoom: 1.24, duration: 20 },
                { frame: 210, x: 0.72, y: 0.68, zoom: 1.17, duration: 22 },
                { frame: 304, x: 0.5, y: 0.5, zoom: 1.0, duration: 22 },
              ]}
            >
              {/* Beat 5A: Xcode DerivedData 674.2MB row + green VerdictCallout (click @ local 64) */}
              <CalloutOverlay
                target={{ x: 0.274, y: 0.158, w: 0.361, h: 0.088 }}
                tone="safe"
                startFrame={44}
                glideDuration={20}
                cursorFrom={{ x: 0.52, y: 0.62 }}
                label="Xcode DerivedData · 674.2MB"
                labelPosition="bottom"
                exitFrame={120}
              />
              <CalloutOverlay
                target={{ x: 0.660, y: 0.158, w: 0.322, h: 0.134 }}
                tone="safe"
                showCursor={false}
                startFrame={50}
                glideDuration={18}
                exitFrame={120}
              />

              {/* Beat 5B: Red blocked Gradle Wrapper row (tick @ local 144) */}
              <CalloutOverlay
                target={{ x: 0.274, y: 0.408, w: 0.361, h: 0.085 }}
                tone="critical"
                startFrame={126}
                glideDuration={18}
                cursorFrom={{ x: 0.58, y: 0.28 }}
                label="삭제 차단됨 · 도구 실행 중"
                labelPosition="top"
                exitFrame={210}
              />
              <CalloutOverlay
                target={{ x: 0.299, y: 0.444, w: 0.138, h: 0.021 }}
                tone="critical"
                showCursor={false}
                borderRadius={6}
                startFrame={134}
                glideDuration={14}
                exitFrame={210}
              />

              {/* Beat 5C: Recoverable Trash + 4 safety checks + button (click @ local 232) */}
              <CalloutOverlay
                target={{ x: 0.660, y: 0.532, w: 0.322, h: 0.067 }}
                tone="safe"
                startFrame={214}
                glideDuration={18}
                cursorFrom={{ x: 0.55, y: 0.48 }}
                label="휴지통 복구"
                labelPosition="top"
                exitFrame={298}
              />
              <CalloutOverlay
                target={{ x: 0.660, y: 0.636, w: 0.322, h: 0.121 }}
                tone="safe"
                showCursor={false}
                startFrame={222}
                glideDuration={16}
                exitFrame={298}
              />
              <CalloutOverlay
                target={{ x: 0.671, y: 0.943, w: 0.126, h: 0.039 }}
                tone="safe"
                showCursor={false}
                borderRadius={8}
                startFrame={230}
                glideDuration={14}
                exitFrame={298}
              />
            </MacWindowFrame>
          </div>
        </ShowcaseCard>

        {/* Right: Alternating Light/Dark crisp vector inspector cards */}
        <div style={{ position: 'relative', flex: 1, height: 816 }}>
          {/* Beat 5A (0..130) — LIGHT: 40 Allowlisted Caches + 24h Growth Badge */}
          <PhaseCard start={8} end={130} surface="light">
            <div>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13.5,
                    fontWeight: 700,
                    color: UNSWAP_TONE_LIGHT.safe,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.11),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.3)}`,
                    borderRadius: RADII.pill,
                    padding: '6px 14px',
                  }}
                >
                  ● ALLOWLIST ONLY
                </span>
                <span
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 14,
                    fontWeight: 600,
                    color: STAGE.lightTextSecondary,
                  }}
                >
                  CacheCatalog.swift
                </span>
              </div>

              <div style={{ marginTop: 32, display: 'flex', alignItems: 'baseline', gap: 18 }}>
                <span
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 112,
                    fontWeight: 700,
                    lineHeight: 0.92,
                    letterSpacing: '-0.05em',
                    color: UNSWAP_TONE_LIGHT.safe,
                    fontVariantNumeric: 'tabular-nums',
                  }}
                >
                  40
                </span>
                <div>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 30,
                      fontWeight: 800,
                      letterSpacing: '-0.025em',
                      color: STAGE.lightTextPrimary,
                    }}
                  >
                    개 허용 목록 캐시
                  </div>
                  <div
                    style={{
                      marginTop: 6,
                      fontFamily: FONTS.sans,
                      fontSize: 18,
                      fontWeight: 500,
                      color: STAGE.lightTextSecondary,
                    }}
                  >
                    다시 생성 가능한 검증 개발 캐시만 표시
                  </div>
                </div>
              </div>

              {/* Ecosystem chips */}
              <div style={{ marginTop: 34, display: 'flex', flexWrap: 'wrap', gap: 10 }}>
                {ALLOWLIST_CHIPS.map((chip) => (
                  <span
                    key={chip}
                    style={{
                      fontFamily: FONTS.mono,
                      fontSize: 15,
                      fontWeight: 600,
                      color: STAGE.lightTextPrimary,
                      backgroundColor: STAGE.lightSurfaceSoft,
                      border: '1px solid rgba(0, 0, 0, 0.09)',
                      borderRadius: RADII.pill,
                      padding: '8px 16px',
                    }}
                  >
                    {chip}
                  </span>
                ))}
              </div>

              {/* Highlighted Xcode DerivedData + 그대로 유지되는 항목 */}
              <div
                style={{
                  marginTop: 34,
                  padding: '20px 22px',
                  borderRadius: 18,
                  backgroundColor: '#F2FAF5',
                  border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.3)}`,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <HardDrive size={19} color={UNSWAP_TONE_LIGHT.safe} />
                    <span style={{ fontFamily: FONTS.sans, fontSize: 19, fontWeight: 700, color: STAGE.lightTextPrimary }}>
                      Xcode DerivedData
                    </span>
                  </div>
                  <span
                    style={{
                      fontFamily: FONTS.mono,
                      fontSize: 19,
                      fontWeight: 700,
                      color: UNSWAP_TONE_LIGHT.safe,
                      fontVariantNumeric: 'tabular-nums',
                    }}
                  >
                    674.2MB
                  </span>
                </div>
                <div
                  style={{
                    marginTop: 12,
                    display: 'flex',
                    alignItems: 'center',
                    gap: 8,
                    fontFamily: FONTS.sans,
                    fontSize: 15.5,
                    fontWeight: 600,
                    color: '#1E5434',
                  }}
                >
                  <Check size={16} strokeWidth={2.6} />
                  그대로 유지되는 항목: 소스 코드 · Archives · 서명 인증서 · 시뮬레이터
                </div>
              </div>
            </div>

            {/* 24h growth badge footer */}
            <div
              style={{
                padding: '18px 22px',
                borderRadius: 16,
                backgroundColor: '#FFF8EE',
                border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.34)}`,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                <TrendingUp size={20} color={UNSWAP_TONE_LIGHT.caution} />
                <div>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 16.5,
                      fontWeight: 700,
                      color: UNSWAP_TONE_LIGHT.caution,
                    }}
                  >
                    최근 24시간 사용 안내 · 성장 추적
                  </div>
                  <div
                    style={{
                      marginTop: 2,
                      fontFamily: FONTS.mono,
                      fontSize: 13.5,
                      color: '#734B12',
                    }}
                  >
                    cache-sizes.json · 12h 샘플 / 30d 기록
                  </div>
                </div>
              </div>
              <span
                style={{
                  fontFamily: FONTS.mono,
                  fontSize: 16,
                  fontWeight: 700,
                  color: UNSWAP_TONE_LIGHT.caution,
                  backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.14),
                  border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.35)}`,
                  borderRadius: RADII.pill,
                  padding: '6px 14px',
                  fontVariantNumeric: 'tabular-nums',
                  whiteSpace: 'nowrap',
                }}
              >
                ≥2 GB/day
              </span>
            </div>
          </PhaseCard>

          {/* Beat 5B (126..220) — DARK: Owner-Active Blocking */}
          <PhaseCard
            start={126}
            end={220}
            surface="dark"
            accentBorder={hexAlpha(UNSWAP_TONE.critical, 0.42)}
          >
            <div>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13.5,
                    fontWeight: 700,
                    color: UNSWAP_TONE.critical,
                    backgroundColor: hexAlpha(UNSWAP_TONE.critical, SURFACE_ALPHA.badgeFill),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.critical, 0.42)}`,
                    borderRadius: RADII.pill,
                    padding: '6px 14px',
                  }}
                >
                  ● OWNER-ACTIVE GUARD
                </span>
                <span
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 14,
                    color: STAGE.textMuted,
                    fontVariantNumeric: 'tabular-nums',
                  }}
                >
                  199.2MB
                </span>
              </div>

              <div style={{ marginTop: 40, display: 'flex', alignItems: 'center', gap: 16 }}>
                <div
                  style={{
                    width: 56,
                    height: 56,
                    borderRadius: 16,
                    backgroundColor: hexAlpha(UNSWAP_TONE.critical, 0.14),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.critical, 0.36)}`,
                    color: UNSWAP_TONE.critical,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    flexShrink: 0,
                  }}
                >
                  <ShieldAlert size={28} strokeWidth={2.2} />
                </div>
                <div>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 36,
                      fontWeight: 800,
                      letterSpacing: '-0.025em',
                      color: UNSWAP_TONE.critical,
                    }}
                  >
                    삭제 차단됨
                  </div>
                  <div
                    style={{
                      marginTop: 4,
                      fontFamily: FONTS.sans,
                      fontSize: 19,
                      fontWeight: 600,
                      color: STAGE.textPrimary,
                    }}
                  >
                    Gradle Wrapper 배포판 · 도구 실행 중
                  </div>
                </div>
              </div>

              <div
                style={{
                  marginTop: 32,
                  fontFamily: FONTS.sans,
                  fontSize: 20,
                  fontWeight: 500,
                  lineHeight: 1.5,
                  color: STAGE.textSecondary,
                  wordBreak: 'keep-all',
                }}
              >
                해당 캐시를 쓰는 도구가 켜져 있으면 빌드 손상을 막기 위해 정리를 자동으로 잠급니다.
              </div>

              <div style={{ marginTop: 36 }}>
                <div
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 12.5,
                    fontWeight: 700,
                    letterSpacing: '0.08em',
                    color: STAGE.textMuted,
                    marginBottom: 14,
                  }}
                >
                  PROTECTED ACTIVE OWNERS
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 12 }}>
                  {OWNER_ACTIVE_TOOLS.map((tool) => (
                    <span
                      key={tool}
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 8,
                        fontFamily: FONTS.mono,
                        fontSize: 16,
                        fontWeight: 600,
                        color: STAGE.textPrimary,
                        backgroundColor: STAGE.darkTile,
                        border: `1px solid ${hexAlpha(UNSWAP_TONE.critical, 0.28)}`,
                        borderRadius: RADII.pill,
                        padding: '10px 18px',
                      }}
                    >
                      <span
                        style={{
                          width: 7,
                          height: 7,
                          borderRadius: '50%',
                          backgroundColor: UNSWAP_TONE.critical,
                        }}
                      />
                      {tool}
                    </span>
                  ))}
                </div>
              </div>
            </div>

            <div
              style={{
                padding: '18px 22px',
                borderRadius: 16,
                backgroundColor: STAGE.darkSurfaceElevated,
                border: `1px solid ${STAGE.darkBorderSubtle}`,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                fontFamily: FONTS.mono,
                fontSize: 15.5,
                fontVariantNumeric: 'tabular-nums',
              }}
            >
              <span style={{ color: UNSWAP_TONE.safe, fontWeight: 700 }}>1.47GB 삭제 안전</span>
              <span style={{ color: STAGE.textMuted }}>·</span>
              <span style={{ color: UNSWAP_TONE.critical, fontWeight: 700 }}>1개 차단됨</span>
              <span style={{ color: STAGE.textMuted }}>·</span>
              <span style={{ color: STAGE.textSecondary, fontWeight: 500 }}>5개 스캔</span>
            </div>
          </PhaseCard>

          {/* Beat 5C (216..308) — LIGHT: Trash Recovery & 4 Safety Checks */}
          <PhaseCard start={216} end={308} surface="light">
            <div>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13.5,
                    fontWeight: 700,
                    color: UNSWAP_TONE_LIGHT.safe,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.11),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.3)}`,
                    borderRadius: RADII.pill,
                    padding: '6px 14px',
                  }}
                >
                  ● RECOVERABLE TRASH
                </span>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13.5,
                    fontWeight: 700,
                    color: UNSWAP_TONE_LIGHT.critical,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.critical, 0.09),
                    borderRadius: RADII.pill,
                    padding: '5px 12px',
                  }}
                >
                  rm 영구 삭제 없음
                </span>
              </div>

              <div style={{ marginTop: 34, display: 'flex', alignItems: 'center', gap: 16 }}>
                <div
                  style={{
                    width: 56,
                    height: 56,
                    borderRadius: 16,
                    backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.12),
                    color: UNSWAP_TONE_LIGHT.safe,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    flexShrink: 0,
                  }}
                >
                  <Trash2 size={28} strokeWidth={2.2} />
                </div>
                <div>
                  <div
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 34,
                      fontWeight: 800,
                      letterSpacing: '-0.025em',
                      color: STAGE.lightTextPrimary,
                    }}
                  >
                    macOS 휴지통으로 이동
                  </div>
                  <div
                    style={{
                      marginTop: 4,
                      fontFamily: FONTS.sans,
                      fontSize: 18,
                      fontWeight: 500,
                      color: STAGE.lightTextSecondary,
                    }}
                  >
                    언제든 되돌릴 수 있는 안전한 복구 방식
                  </div>
                </div>
              </div>

              <div style={{ marginTop: 36, display: 'flex', flexDirection: 'column', gap: 14 }}>
                {SAFETY_CHECKS.map((line, i) => {
                  const rowT = interpolate(frame, [224 + i * 7, 238 + i * 7], [0, 1], {
                    easing: easeOut,
                    extrapolateLeft: 'clamp',
                    extrapolateRight: 'clamp',
                  });
                  return (
                    <div
                      key={line}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: 14,
                        padding: '15px 18px',
                        borderRadius: 14,
                        backgroundColor: STAGE.lightSurfaceSoft,
                        border: '1px solid rgba(0, 0, 0, 0.06)',
                        opacity: 0.35 + 0.65 * rowT,
                        transform: `translate3d(${(1 - rowT) * 10}px, 0, 0)`,
                      }}
                    >
                      <div
                        style={{
                          width: 26,
                          height: 26,
                          borderRadius: '50%',
                          backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.14),
                          color: UNSWAP_TONE_LIGHT.safe,
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          flexShrink: 0,
                        }}
                      >
                        <Check size={15} strokeWidth={2.8} />
                      </div>
                      <span
                        style={{
                          fontFamily: FONTS.sans,
                          fontSize: 18.5,
                          fontWeight: 600,
                          color: STAGE.lightTextPrimary,
                        }}
                      >
                        {line}
                      </span>
                    </div>
                  );
                })}
              </div>
            </div>

            <div
              style={{
                padding: '18px 22px',
                borderRadius: 16,
                backgroundColor: '#F2FAF5',
                border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.3)}`,
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                fontFamily: FONTS.sans,
                fontSize: 16,
                fontWeight: 600,
                color: '#195031',
              }}
            >
              <ShieldCheck size={20} color={UNSWAP_TONE_LIGHT.safe} />
              <span>그대로 유지되는 항목: 프로젝트 · 서명 인증서 · 시뮬레이터 · 별칭 폴더 거부</span>
            </div>
          </PhaseCard>

          {/* Beat 5D (304..402) — DARK: Privacy & ML Exclusions Card */}
          <PhaseCard
            start={304}
            surface="dark"
            accentBorder={hexAlpha(UNSWAP_TONE.protected, 0.38)}
          >
            <div>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  style={{
                    fontFamily: FONTS.latinMono,
                    fontSize: 13.5,
                    fontWeight: 700,
                    color: UNSWAP_TONE.protected,
                    backgroundColor: hexAlpha(UNSWAP_TONE.protected, SURFACE_ALPHA.badgeFill),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.protected, 0.38)}`,
                    borderRadius: RADII.pill,
                    padding: '6px 14px',
                  }}
                >
                  ● NEVER READ · NEVER DELETE
                </span>
                <Lock size={19} color={UNSWAP_TONE.protected} />
              </div>

              <div
                style={{
                  marginTop: 32,
                  fontFamily: FONTS.sans,
                  fontSize: 34,
                  fontWeight: 800,
                  letterSpacing: '-0.025em',
                  color: STAGE.textPrimary,
                }}
              >
                건드리지 않는 보호 경로
              </div>
              <div
                style={{
                  marginTop: 8,
                  fontFamily: FONTS.sans,
                  fontSize: 18,
                  fontWeight: 500,
                  color: STAGE.textSecondary,
                }}
              >
                자격 증명과 ML 모델 캐시는 스캔 대상에서 완전히 제외됩니다
              </div>

              {/* Group 1: Auth / Secret files */}
              <div
                style={{
                  marginTop: 34,
                  padding: '22px 24px',
                  borderRadius: 18,
                  backgroundColor: STAGE.darkSurfaceElevated,
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.critical, 0.24)}`,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 10, marginBottom: 14 }}>
                  <Lock size={17} color={UNSWAP_TONE.critical} />
                  <span style={{ fontFamily: FONTS.sans, fontSize: 18, fontWeight: 700, color: STAGE.textPrimary }}>
                    인증 · 비밀 파일
                  </span>
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10 }}>
                  {EXCLUDED_AUTH.map((p) => (
                    <span
                      key={p}
                      style={{
                        fontFamily: FONTS.latinMono,
                        fontSize: 16,
                        fontWeight: 600,
                        color: '#FFD0CE',
                        backgroundColor: hexAlpha(UNSWAP_TONE.critical, 0.12),
                        border: `1px solid ${hexAlpha(UNSWAP_TONE.critical, 0.28)}`,
                        borderRadius: RADII.pill,
                        padding: '8px 15px',
                      }}
                    >
                      {p}
                    </span>
                  ))}
                </div>
              </div>

              {/* Group 2: ML models / Notebook runtimes */}
              <div
                style={{
                  marginTop: 20,
                  padding: '22px 24px',
                  borderRadius: 18,
                  backgroundColor: STAGE.darkSurfaceElevated,
                  border: `1px solid ${hexAlpha(UNSWAP_TONE.protected, 0.24)}`,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 10, marginBottom: 14 }}>
                  <FolderX size={17} color={UNSWAP_TONE.protected} />
                  <span style={{ fontFamily: FONTS.sans, fontSize: 18, fontWeight: 700, color: STAGE.textPrimary }}>
                    ML 모델 · 노트북 런타임
                  </span>
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10 }}>
                  {EXCLUDED_ML.map((p) => (
                    <span
                      key={p}
                      style={{
                        fontFamily: FONTS.latinMono,
                        fontSize: 15.5,
                        fontWeight: 600,
                        color: '#CFE4FF',
                        backgroundColor: hexAlpha(UNSWAP_TONE.protected, 0.12),
                        border: `1px solid ${hexAlpha(UNSWAP_TONE.protected, 0.28)}`,
                        borderRadius: RADII.pill,
                        padding: '8px 15px',
                      }}
                    >
                      {p}
                    </span>
                  ))}
                </div>
              </div>
            </div>

            <div
              style={{
                padding: '18px 22px',
                borderRadius: 16,
                backgroundColor: 'rgba(255, 255, 255, 0.04)',
                border: `1px solid ${STAGE.darkBorderSubtle}`,
                display: 'flex',
                alignItems: 'center',
                gap: 12,
                fontFamily: FONTS.mono,
                fontSize: 15,
                fontWeight: 500,
                color: STAGE.textSecondary,
              }}
            >
              <Clock size={17} color={UNSWAP_TONE.safe} />
              <span>KERN_PROCARGS2 환경변수 블록 폐기 · argv 전용</span>
            </div>
          </PhaseCard>
        </div>
      </div>
    </AbsoluteFill>
  );

  if (!includeBackground) {
    return content;
  }

  return (
    <BackgroundStage
      dotOpacity={0.94}
      vignette={0.38}
      ambientGlow="radial-gradient(ellipse 62% 58% at 30% 48%, rgba(12, 59, 40, 0.22) 0%, rgba(0, 0, 0, 0) 70%)"
    >
      {content}
    </BackgroundStage>
  );
};
