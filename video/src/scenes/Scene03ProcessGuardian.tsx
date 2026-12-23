import React from 'react';
import { Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import { Activity, Check, Circle, Eye, RotateCw } from 'lucide-react';
import {
  BackgroundStage,
  CalloutOverlay,
  ChapterMarker,
  MacWindowFrame,
  MotionCard,
  ShowcaseCard,
  type CameraFocusStep,
} from '../components';
import {
  ASSETS,
  FONTS,
  hexAlpha,
  MEMORY_PALETTE,
  MOTION,
  PRESSURE_COLOR,
  RADII,
  STAGE,
  SURFACE_ALPHA,
  UNSWAP_TONE,
  UNSWAP_TONE_LIGHT,
} from '../design/theme';

export interface Scene03ProcessGuardianProps {
  /** Render the halftone BackgroundStage inside this scene. Default true (set false under a shared global stage). */
  readonly includeBackground?: boolean;
}

const EVIDENCE_CHECKS = [
  'CPU 활동이 기준보다 낮음',
  '디스크 활동이 기준보다 낮음',
  '연결된 클라이언트 없음',
  '활성 빌드 작업 없음',
  '수신 대기 포트 없음',
] as const;

const LEFT_BEHIND_ROWS = [
  { name: 'github-mcp', pid: 'PID 18629', mem: '69.5MB', meta: 'MCP · Cursor가 남김 · 탐지 전용' },
  { name: 'postgres-mcp', pid: 'PID 18630', mem: '69.5MB', meta: 'MCP · Cursor가 남김 · 탐지 전용' },
] as const;

const MEMORY_LEGEND = [
  { label: '앱 메모리', value: '7.17GB', pct: 29.9, color: MEMORY_PALETTE.dark.app },
  { label: '와이어드 메모리', value: '3.28GB', pct: 13.7, color: MEMORY_PALETTE.dark.wired },
  { label: '압축 메모리', value: '2.4GB', pct: 10.0, color: MEMORY_PALETTE.dark.compressed },
  { label: '여유 메모리', value: '11.14GB', pct: 46.4, color: MEMORY_PALETTE.dark.available },
] as const;

const DEV_PROC_BREAKDOWN = [
  { name: 'MCP', count: '프로세스 12개', mem: '693.6MB', color: UNSWAP_TONE.protected },
  { name: 'Gradle', count: '프로세스 1개', mem: '401.4MB', color: UNSWAP_TONE.caution },
  { name: 'Python', count: '프로세스 2개', mem: '118.5MB', color: '#D2D2D8' },
] as const;

const PROCESSES_CAMERA: readonly CameraFocusStep[] = [
  { frame: 36, x: 0.62, y: 0.34, zoom: 1.24, duration: 26 },
  { frame: 132, x: 0.45, y: 0.39, zoom: 1.26, duration: 24 },
  { frame: 234, x: 0.79, y: 0.85, zoom: 1.35, duration: 22 },
] as const;

const MEMORY_CAMERA: readonly CameraFocusStep[] = [
  { frame: 356, x: 0.62, y: 0.62, zoom: 1.12, duration: 28 },
] as const;

/**
 * Scene 03 (global 660..1122, local 0..462): Reason-first Process Guardian showcase.
 * Beats:
 *  3A (0..146):   Gradle 8.10 + 5-check 판정 근거   (click @ local 62)
 *  3B (146..244): Cursor가 남김 left-behind rows     (click @ local 156)
 *  3C (244..340): 자주 다시 실행됨 respawn warning   (tick  @ local 256)
 *  3D (336..462): memory-ko.png breakdown            (whoosh @ local 344)
 */
export const Scene03ProcessGuardian: React.FC<Scene03ProcessGuardianProps> = ({
  includeBackground = true,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);
  const easeInOut = Easing.bezier(...MOTION.easeInOut);

  const memSwap = interpolate(frame, [336, 356], [0, 1], {
    easing: easeInOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const procOpacity = 1 - memSwap;

  // Determine right-column alternating dark/light card windows cleanly
  const showBeat3A = frame < 148;
  const showBeat3B = frame >= 138 && frame < 246;
  const showBeat3C = frame >= 236 && frame < 344;
  const showBeat3D = frame >= 336;

  // Bar fill inside memory card (3D)
  const memBarGrow = interpolate(frame, [352, 382], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const content = (
    <div style={{ position: 'absolute', inset: 0, overflow: 'hidden' }}>
      <ChapterMarker
        number="03"
        title="근거부터 보여주는 프로세스 가디언"
        variant="popped"
        startFrame={14}
        holdFrames={44}
        accentColor={UNSWAP_TONE.safe}
        style={{ top: 38 }}
      />

      {/* Asymmetric two-column layout: Showcase left + crisp vector inspector right */}
      <div
        style={{
          position: 'absolute',
          left: '50%',
          top: 148,
          transform: 'translateX(-50%)',
          display: 'flex',
          alignItems: 'center',
          gap: 54,
        }}
      >
        {/* LEFT: Emerald (processes-ko) -> SlateBlue (memory-ko) ShowcaseCard */}
        <div style={{ position: 'relative', width: 790, height: 746, flexShrink: 0 }}>
          {procOpacity > 0.005 ? (
            <div style={{ position: 'absolute', inset: 0, opacity: procOpacity }}>
              <ShowcaseCard
                variant="emerald"
                width={790}
                height={746}
                padding={20}
                enterDelay={0}
                enterDuration={16}
                breadcrumb="개발 프로세스 · v0.6.2"
                headerLeft={
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <div
                      style={{
                        width: 28,
                        height: 28,
                        borderRadius: Math.round(28 * RADII.iconSquircleRatio),
                        overflow: 'hidden',
                        border: `1px solid ${hexAlpha(UNSWAP_TONE.safe, 0.36)}`,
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
                        fontSize: 17,
                        fontWeight: 700,
                        color: STAGE.textPrimary,
                      }}
                    >
                      Process Guardian
                    </span>
                  </div>
                }
              >
                <div style={{ display: 'flex', justifyContent: 'center' }}>
                  <MacWindowFrame
                    src={ASSETS.processesKo}
                    width={726}
                    focusSteps={PROCESSES_CAMERA}
                    maxScale={1.42}
                    alt="Unswap 개발 프로세스"
                  >
                    {/* Beat 3A: Gradle 8.10 row (click @ local 62) + 5-check 판정 근거 */}
                    <CalloutOverlay
                      target={{ x: 0.272, y: 0.078, w: 0.365, h: 0.059 }}
                      tone="caution"
                      startFrame={38}
                      glideDuration={24}
                      cursorFrom={{ x: 0.44, y: 0.26 }}
                      label="Gradle 8.10 · 관찰 중"
                      labelPosition="bottom"
                      exitFrame={138}
                      borderRadius={8}
                    />
                    <CalloutOverlay
                      target={{ x: 0.655, y: 0.468, w: 0.326, h: 0.156 }}
                      tone="safe"
                      startFrame={46}
                      glideDuration={20}
                      showCursor={false}
                      label="판정 근거 5가지"
                      labelPosition="top"
                      exitFrame={138}
                      borderRadius={9}
                    />

                    {/* Beat 3B: Cursor가 남김 rows (click @ local 156) */}
                    <CalloutOverlay
                      target={{ x: 0.274, y: 0.332, w: 0.361, h: 0.102 }}
                      tone="caution"
                      startFrame={132}
                      glideDuration={24}
                      cursorFrom={{ x: 0.62, y: 0.52 }}
                      label="Cursor가 남김 · 139MB"
                      labelPosition="bottom"
                      exitFrame={236}
                      borderRadius={8}
                    />

                    {/* Beat 3C: 자주 다시 실행됨 respawn warning (tick @ local 256) */}
                    <CalloutOverlay
                      target={{ x: 0.654, y: 0.922, w: 0.328, h: 0.062 }}
                      tone="caution"
                      startFrame={236}
                      glideDuration={20}
                      cursorFrom={{ x: 0.56, y: 0.72 }}
                      label="자동 정리 건너뜀"
                      labelPosition="top"
                      exitFrame={334}
                      borderRadius={8}
                    />
                  </MacWindowFrame>
                </div>
              </ShowcaseCard>
            </div>
          ) : null}

          {memSwap > 0.005 ? (
            <div style={{ position: 'absolute', inset: 0, opacity: memSwap }}>
              <ShowcaseCard
                variant="slateBlue"
                width={790}
                height={746}
                padding={20}
                enterDelay={336}
                enterDuration={18}
                breadcrumb="메모리 · 압력 25%"
                headerLeft={
                  <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                    <Activity size={20} color={UNSWAP_TONE.protected} strokeWidth={2.2} />
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 17,
                        fontWeight: 700,
                        color: STAGE.textPrimary,
                      }}
                    >
                      메모리 분석
                    </span>
                  </div>
                }
              >
                <div style={{ display: 'flex', justifyContent: 'center' }}>
                  <MacWindowFrame
                    src={ASSETS.memoryKo}
                    width={726}
                    focusSteps={MEMORY_CAMERA}
                    maxScale={1.32}
                    alt="Unswap 메모리 화면"
                  >
                    <CalloutOverlay
                      target={{ x: 0.285, y: 0.583, w: 0.694, h: 0.187 }}
                      tone="caution"
                      startFrame={354}
                      glideDuration={18}
                      showCursor={false}
                      label="개발 프로세스 1.19GB"
                      labelPosition="top"
                      borderRadius={10}
                    />
                    <CalloutOverlay
                      target={{ x: 0.285, y: 0.874, w: 0.694, h: 0.052 }}
                      tone="protected"
                      startFrame={374}
                      glideDuration={18}
                      showCursor={false}
                      label="Cursor가 남김 · 139MB"
                      labelPosition="top"
                      borderRadius={8}
                    />
                  </MacWindowFrame>
                </div>
              </ShowcaseCard>
            </div>
          ) : null}
        </div>

        {/* RIGHT: Alternating Light / Dark crisp vector inspector column */}
        <div
          style={{
            position: 'relative',
            width: 740,
            height: 620,
            display: 'flex',
            alignItems: 'center',
            flexShrink: 0,
          }}
        >
          {/* Beat 3A (Light card): 5가지 판정 근거 */}
          {showBeat3A ? (
            <div style={{ position: 'absolute', width: '100%' }}>
              <MotionCard
                surface="light"
                delay={18}
                duration={18}
                exitFrame={136}
                exitDuration={10}
                offsetX={24}
                offsetY={0}
                radius={RADII.card + 4}
                padding={34}
              >
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    marginBottom: 12,
                  }}
                >
                  <span
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 16,
                      fontWeight: 700,
                      color: STAGE.lightTextSecondary,
                    }}
                  >
                    이유부터 보여주는 안전 판단
                  </span>
                  <span
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 7,
                      padding: '6px 14px',
                      borderRadius: RADII.pill,
                      fontFamily: FONTS.sans,
                      fontSize: 14,
                      fontWeight: 700,
                      color: UNSWAP_TONE_LIGHT.caution,
                      backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.12),
                      border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.28)}`,
                    }}
                  >
                    <Eye size={15} strokeWidth={2.2} />
                    관찰 중
                  </span>
                </div>

                <h3
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 36,
                    fontWeight: 700,
                    letterSpacing: '-0.025em',
                    color: STAGE.lightTextPrimary,
                    margin: 0,
                  }}
                >
                  5가지 판정 근거
                </h3>
                <div
                  style={{
                    fontFamily: FONTS.mono,
                    fontSize: 16,
                    color: STAGE.lightTextSecondary,
                    marginTop: 8,
                    marginBottom: 24,
                    fontVariantNumeric: 'tabular-nums',
                  }}
                >
                  Gradle 8.10 · PID 18627 · 401.4MB
                </div>

                <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                  {EVIDENCE_CHECKS.map((text, idx) => {
                    const rowT = interpolate(
                      frame,
                      [58 + idx * 8, 72 + idx * 8],
                      [0, 1],
                      {
                        easing: easeOut,
                        extrapolateLeft: 'clamp',
                        extrapolateRight: 'clamp',
                      },
                    );
                    return (
                      <div
                        key={text}
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          gap: 14,
                          padding: '13px 16px',
                          borderRadius: RADII.tile,
                          backgroundColor: STAGE.lightSurfaceSoft,
                          border: `1px solid ${STAGE.lightBorder}`,
                          opacity: rowT,
                          transform: `translate3d(${(1 - rowT) * 14}px, 0, 0)`,
                        }}
                      >
                        <div
                          style={{
                            width: 26,
                            height: 26,
                            borderRadius: '50%',
                            backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.safe, 0.14),
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            flexShrink: 0,
                          }}
                        >
                          <Check size={15} strokeWidth={2.8} color={UNSWAP_TONE_LIGHT.safe} />
                        </div>
                        <span
                          style={{
                            fontFamily: FONTS.sans,
                            fontSize: 20,
                            fontWeight: 600,
                            color: STAGE.lightTextPrimary,
                          }}
                        >
                          {text}
                        </span>
                      </div>
                    );
                  })}
                </div>

                <div
                  style={{
                    marginTop: 22,
                    padding: '12px 16px',
                    borderRadius: RADII.cardSmall,
                    backgroundColor: STAGE.lightChip,
                    fontFamily: FONTS.mono,
                    fontSize: 15,
                    fontWeight: 600,
                    color: STAGE.lightTextSecondary,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                  }}
                >
                  <span>90초 안정 관찰</span>
                  <span>기본 대기 임계 60분 (15분–3시간)</span>
                </div>
              </MotionCard>
            </div>
          ) : null}

          {/* Beat 3B (Dark card): Cursor가 남김 left-behind tracking */}
          {showBeat3B ? (
            <div style={{ position: 'absolute', width: '100%' }}>
              <MotionCard
                surface="dark"
                delay={142}
                duration={18}
                exitFrame={234}
                exitDuration={10}
                offsetX={24}
                offsetY={0}
                radius={RADII.card + 4}
                padding={34}
                accentBorder={hexAlpha(UNSWAP_TONE.caution, 0.36)}
              >
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    marginBottom: 14,
                  }}
                >
                  <span
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 16,
                      fontWeight: 700,
                      color: UNSWAP_TONE.caution,
                    }}
                  >
                    실행 앱 추적 (LaunchMemory)
                  </span>
                  <span
                    style={{
                      fontFamily: FONTS.mono,
                      fontSize: 14,
                      fontWeight: 700,
                      color: UNSWAP_TONE.protected,
                      backgroundColor: hexAlpha(UNSWAP_TONE.protected, SURFACE_ALPHA.badgeFill),
                      border: `1px solid ${hexAlpha(UNSWAP_TONE.protected, 0.34)}`,
                      borderRadius: RADII.pill,
                      padding: '5px 12px',
                    }}
                  >
                    v0.6.0+
                  </span>
                </div>

                <h3
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 38,
                    fontWeight: 700,
                    letterSpacing: '-0.025em',
                    color: STAGE.textPrimary,
                    margin: 0,
                  }}
                >
                  Cursor가 남긴 프로세스
                </h3>
                <p
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 19,
                    lineHeight: 1.5,
                    color: STAGE.textSecondary,
                    marginTop: 10,
                    marginBottom: 24,
                    wordBreak: 'keep-all',
                  }}
                >
                  앱 창이나 세션이 끝난 뒤에도 남아 있는 백그라운드 프로세스를 메모리 내에서만
                  표시합니다.
                </p>

                <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                  {LEFT_BEHIND_ROWS.map((row, idx) => {
                    const rowT = interpolate(
                      frame,
                      [156 + idx * 10, 172 + idx * 10],
                      [0, 1],
                      {
                        easing: easeOut,
                        extrapolateLeft: 'clamp',
                        extrapolateRight: 'clamp',
                      },
                    );
                    return (
                      <div
                        key={row.name}
                        style={{
                          padding: '18px 20px',
                          borderRadius: RADII.tile,
                          backgroundColor: STAGE.darkSurfaceElevated,
                          border: `1px solid ${hexAlpha(UNSWAP_TONE.caution, 0.28)}`,
                          display: 'flex',
                          alignItems: 'center',
                          justifyContent: 'space-between',
                          opacity: rowT,
                          transform: `translate3d(0, ${(1 - rowT) * 12}px, 0)`,
                        }}
                      >
                        <div>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                            <span
                              style={{
                                fontFamily: FONTS.mono,
                                fontSize: 21,
                                fontWeight: 700,
                                color: STAGE.textPrimary,
                              }}
                            >
                              {row.name}
                            </span>
                            <span
                              style={{
                                fontFamily: FONTS.mono,
                                fontSize: 14,
                                color: STAGE.textMuted,
                              }}
                            >
                              {row.pid}
                            </span>
                          </div>
                          <div
                            style={{
                              fontFamily: FONTS.sans,
                              fontSize: 15,
                              color: UNSWAP_TONE.caution,
                              marginTop: 5,
                            }}
                          >
                            {row.meta}
                          </div>
                        </div>
                        <span
                          style={{
                            fontFamily: FONTS.mono,
                            fontSize: 24,
                            fontWeight: 700,
                            color: STAGE.textPrimary,
                            fontVariantNumeric: 'tabular-nums',
                          }}
                        >
                          {row.mem}
                        </span>
                      </div>
                    );
                  })}
                </div>

                <div
                  style={{
                    marginTop: 22,
                    padding: '14px 18px',
                    borderRadius: RADII.tile,
                    backgroundColor: hexAlpha(UNSWAP_TONE.protected, 0.08),
                    border: `1px solid ${hexAlpha(UNSWAP_TONE.protected, 0.24)}`,
                    fontFamily: FONTS.sans,
                    fontSize: 16,
                    color: STAGE.textSecondary,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                  }}
                >
                  <span>합계 2개 · 탐지 전용</span>
                  <span style={{ fontFamily: FONTS.mono, color: STAGE.textPrimary, fontWeight: 700 }}>
                    고아 MCP만 수동 SIGTERM
                  </span>
                </div>
              </MotionCard>
            </div>
          ) : null}

          {/* Beat 3C (Light card): 자주 다시 실행됨 Respawn Pattern Warning */}
          {showBeat3C ? (
            <div style={{ position: 'absolute', width: '100%' }}>
              <MotionCard
                surface="light"
                delay={240}
                duration={18}
                exitFrame={332}
                exitDuration={10}
                offsetX={24}
                offsetY={0}
                radius={RADII.card + 4}
                padding={36}
              >
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    marginBottom: 18,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
                    <RotateCw size={18} color={UNSWAP_TONE_LIGHT.caution} strokeWidth={2.4} />
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 17,
                        fontWeight: 700,
                        color: UNSWAP_TONE_LIGHT.caution,
                      }}
                    >
                      재실행 패턴 감지
                    </span>
                  </div>
                  <span
                    style={{
                      padding: '6px 14px',
                      borderRadius: RADII.pill,
                      fontFamily: FONTS.sans,
                      fontSize: 14,
                      fontWeight: 700,
                      color: UNSWAP_TONE_LIGHT.caution,
                      backgroundColor: hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.14),
                      border: `1px solid ${hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.3)}`,
                    }}
                  >
                    자동 정리 건너뜀
                  </span>
                </div>

                <h3
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 38,
                    fontWeight: 700,
                    letterSpacing: '-0.025em',
                    color: STAGE.lightTextPrimary,
                    margin: 0,
                  }}
                >
                  자주 다시 실행됨
                </h3>

                {/* Big ratio readout + 5 cleanup outcome dots */}
                <div
                  style={{
                    marginTop: 26,
                    padding: '24px 26px',
                    borderRadius: RADII.card,
                    backgroundColor: STAGE.lightSurfaceSoft,
                    border: `1px solid ${STAGE.lightBorder}`,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                  }}
                >
                  <div>
                    <div
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 64,
                        fontWeight: 800,
                        lineHeight: 1,
                        letterSpacing: '-0.04em',
                        color: UNSWAP_TONE_LIGHT.caution,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      4 / 5
                    </div>
                    <div
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 17,
                        fontWeight: 600,
                        color: STAGE.lightTextSecondary,
                        marginTop: 10,
                      }}
                    >
                      10초 내 재실행 비율 (80%)
                    </div>
                  </div>

                  <div style={{ display: 'flex', gap: 12 }}>
                    {[0, 1, 2, 3, 4].map((slot) => {
                      const respawned = slot < 4;
                      const dotT = interpolate(
                        frame,
                        [254 + slot * 6, 266 + slot * 6],
                        [0, 1],
                        {
                          easing: easeOut,
                          extrapolateLeft: 'clamp',
                          extrapolateRight: 'clamp',
                        },
                      );
                      return (
                        <div
                          key={slot}
                          style={{
                            width: 40,
                            height: 40,
                            borderRadius: 12,
                            backgroundColor: respawned
                              ? hexAlpha(UNSWAP_TONE_LIGHT.caution, 0.18)
                              : STAGE.lightChip,
                            border: `2px solid ${respawned ? UNSWAP_TONE_LIGHT.caution : 'rgba(0,0,0,0.14)'}`,
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            opacity: dotT,
                            transform: `scale(${0.86 + 0.14 * dotT})`,
                          }}
                        >
                          {respawned ? (
                            <RotateCw size={18} strokeWidth={2.5} color={UNSWAP_TONE_LIGHT.caution} />
                          ) : (
                            <Check size={18} strokeWidth={2.6} color={UNSWAP_TONE_LIGHT.safe} />
                          )}
                        </div>
                      );
                    })}
                  </div>
                </div>

                <p
                  style={{
                    fontFamily: FONTS.sans,
                    fontSize: 19,
                    lineHeight: 1.55,
                    color: STAGE.lightTextSecondary,
                    marginTop: 22,
                    marginBottom: 20,
                    wordBreak: 'keep-all',
                  }}
                >
                  최근 정리 5번 중 4번은 10초 안에 다시 실행되었습니다. 보통 열려 있는 IDE나 진행
                  중인 빌드가 다시 띄웁니다.
                </p>

                <div
                  style={{
                    padding: '13px 18px',
                    borderRadius: RADII.cardSmall,
                    backgroundColor: STAGE.lightChip,
                    fontFamily: FONTS.mono,
                    fontSize: 14,
                    fontWeight: 600,
                    color: STAGE.lightTextSecondary,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                  }}
                >
                  <span>기준: ≥ 80% (14일 · 최근 5회 중 3회+)</span>
                  <span style={{ color: STAGE.lightTextPrimary }}>수동 정리 유지</span>
                </div>
              </MotionCard>
            </div>
          ) : null}

          {/* Beat 3D (Dark elevated card): Exact 4-color MemoryPalette breakdown */}
          {showBeat3D ? (
            <div style={{ position: 'absolute', width: '100%' }}>
              <MotionCard
                surface="darkElevated"
                delay={340}
                duration={18}
                offsetX={24}
                offsetY={0}
                radius={RADII.card + 4}
                padding={34}
                accentBorder={hexAlpha(UNSWAP_TONE.protected, 0.34)}
              >
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    marginBottom: 14,
                  }}
                >
                  <span
                    style={{
                      fontFamily: FONTS.sans,
                      fontSize: 17,
                      fontWeight: 700,
                      color: STAGE.textSecondary,
                    }}
                  >
                    메모리 구성 내역
                  </span>
                  {/* Shape + color accessibility badge (v0.6.2 circle glyph for normal pressure) */}
                  <span
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 7,
                      padding: '6px 14px',
                      borderRadius: RADII.pill,
                      fontFamily: FONTS.sans,
                      fontSize: 14,
                      fontWeight: 700,
                      color: PRESSURE_COLOR.dark.normal,
                      backgroundColor: hexAlpha(PRESSURE_COLOR.dark.normal, SURFACE_ALPHA.badgeFill),
                      border: `1px solid ${hexAlpha(PRESSURE_COLOR.dark.normal, 0.34)}`,
                    }}
                  >
                    <Circle
                      size={10}
                      fill={PRESSURE_COLOR.dark.normal}
                      color={PRESSURE_COLOR.dark.normal}
                    />
                    여유 · 압력 25%
                  </span>
                </div>

                <div
                  style={{
                    display: 'flex',
                    alignItems: 'baseline',
                    justifyContent: 'space-between',
                    marginBottom: 18,
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: 10 }}>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 46,
                        fontWeight: 700,
                        color: STAGE.textPrimary,
                        letterSpacing: '-0.03em',
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      12.86GB
                    </span>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 22,
                        color: STAGE.textMuted,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      / 24GB
                    </span>
                  </div>
                  <span
                    style={{
                      fontFamily: FONTS.mono,
                      fontSize: 16,
                      color: UNSWAP_TONE.safe,
                      fontVariantNumeric: 'tabular-nums',
                    }}
                  >
                    스왑 0KB
                  </span>
                </div>

                {/* Proportional 4-color MemoryPalette bar */}
                <div
                  style={{
                    height: 14,
                    width: '100%',
                    borderRadius: RADII.pill,
                    overflow: 'hidden',
                    display: 'flex',
                    backgroundColor: 'rgba(255, 255, 255, 0.08)',
                    marginBottom: 20,
                  }}
                >
                  {MEMORY_LEGEND.map((item) => (
                    <div
                      key={item.label}
                      style={{
                        width: `${item.pct * memBarGrow}%`,
                        height: '100%',
                        backgroundColor: item.color,
                      }}
                    />
                  ))}
                </div>

                {/* 2x2 legend matching memory-ko.png */}
                <div
                  style={{
                    display: 'grid',
                    gridTemplateColumns: '1fr 1fr',
                    gap: '12px 24px',
                    paddingBottom: 20,
                    borderBottom: `1px solid ${STAGE.darkBorderSubtle}`,
                  }}
                >
                  {MEMORY_LEGEND.map((item) => (
                    <div
                      key={item.label}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                      }}
                    >
                      <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
                        <span
                          style={{
                            width: 10,
                            height: 10,
                            borderRadius: '50%',
                            backgroundColor: item.color,
                            flexShrink: 0,
                          }}
                        />
                        <span
                          style={{
                            fontFamily: FONTS.sans,
                            fontSize: 16,
                            color: STAGE.textSecondary,
                          }}
                        >
                          {item.label}
                        </span>
                      </div>
                      <span
                        style={{
                          fontFamily: FONTS.mono,
                          fontSize: 16,
                          fontWeight: 700,
                          color: STAGE.textPrimary,
                          fontVariantNumeric: 'tabular-nums',
                        }}
                      >
                        {item.value}
                      </span>
                    </div>
                  ))}
                </div>

                {/* Developer process breakdown + Left-behind summary */}
                <div style={{ marginTop: 20, display: 'flex', flexDirection: 'column', gap: 10 }}>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      marginBottom: 4,
                    }}
                  >
                    <span
                      style={{
                        fontFamily: FONTS.sans,
                        fontSize: 16,
                        fontWeight: 700,
                        color: STAGE.textPrimary,
                      }}
                    >
                      메모리를 쓰는 개발 프로세스
                    </span>
                    <span
                      style={{
                        fontFamily: FONTS.mono,
                        fontSize: 15,
                        fontWeight: 700,
                        color: UNSWAP_TONE.caution,
                        fontVariantNumeric: 'tabular-nums',
                      }}
                    >
                      합계 1.19GB
                    </span>
                  </div>

                  {DEV_PROC_BREAKDOWN.map((proc) => (
                    <div
                      key={proc.name}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        padding: '10px 14px',
                        borderRadius: RADII.cardSmall,
                        backgroundColor: 'rgba(255, 255, 255, 0.04)',
                        border: `1px solid ${STAGE.darkBorderSubtle}`,
                      }}
                    >
                      <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                        <span
                          style={{
                            width: 8,
                            height: 8,
                            borderRadius: '50%',
                            backgroundColor: proc.color,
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
                          {proc.name}
                        </span>
                        <span
                          style={{
                            fontFamily: FONTS.sans,
                            fontSize: 14,
                            color: STAGE.textMuted,
                          }}
                        >
                          {proc.count}
                        </span>
                      </div>
                      <span
                        style={{
                          fontFamily: FONTS.mono,
                          fontSize: 18,
                          fontWeight: 700,
                          color: STAGE.textPrimary,
                          fontVariantNumeric: 'tabular-nums',
                        }}
                      >
                        {proc.mem}
                      </span>
                    </div>
                  ))}
                </div>
              </MotionCard>
            </div>
          ) : null}
        </div>
      </div>
    </div>
  );

  if (!includeBackground) {
    return content;
  }

  return (
    <BackgroundStage
      ambientGlow={
        memSwap > 0.05
          ? `radial-gradient(ellipse 62% 56% at 32% 50%, rgba(11, 43, 92, ${0.26 * memSwap}) 0%, rgba(0, 0, 0, 0) 70%)`
          : 'radial-gradient(ellipse 62% 56% at 32% 50%, rgba(12, 59, 40, 0.22) 0%, rgba(0, 0, 0, 0) 70%)'
      }
    >
      {content}
    </BackgroundStage>
  );
};
