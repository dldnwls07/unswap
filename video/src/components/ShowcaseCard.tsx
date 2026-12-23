import React from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { FONTS, MOTION, RADII, STAGE, TYPE } from '../design/theme';

export type ShowcaseVariant = 'emerald' | 'slateBlue' | 'neutral';

export interface ShowcaseCardProps {
  readonly children: React.ReactNode;
  readonly variant?: ShowcaseVariant;
  /** Optional top-right breadcrumb pill (e.g. "macOS · Unswap v0.6.2"). */
  readonly breadcrumb?: string;
  /** Optional top-left header element (e.g. app icon + label). */
  readonly headerLeft?: React.ReactNode;
  readonly width?: number | string;
  readonly height?: number | string;
  readonly padding?: number | string;
  readonly borderRadius?: number;
  readonly enterDelay?: number;
  readonly enterDuration?: number;
  readonly exitFrame?: number;
  readonly exitDuration?: number;
  readonly style?: React.CSSProperties;
}

const VARIANT_STYLES: Record<ShowcaseVariant, { background: string; border: string; glow: string }> = {
  emerald: {
    background: `radial-gradient(ellipse 80% 72% at 22% 16%, ${STAGE.emeraldGlowInner} 0%, ${STAGE.emeraldGlowMid} 52%, ${STAGE.emeraldGlowEdge} 100%)`,
    border: STAGE.emeraldRim,
    glow: '0 28px 80px rgba(0, 0, 0, 0.72), 0 0 64px rgba(102, 217, 143, 0.08)',
  },
  slateBlue: {
    background: `radial-gradient(ellipse 82% 72% at 78% 18%, ${STAGE.slateBlueGlowInner} 0%, ${STAGE.slateBlueGlowMid} 52%, ${STAGE.slateBlueGlowEdge} 100%)`,
    border: STAGE.slateBlueRim,
    glow: '0 28px 80px rgba(0, 0, 0, 0.72), 0 0 64px rgba(133, 189, 255, 0.09)',
  },
  neutral: {
    background: `radial-gradient(ellipse 80% 72% at 50% 10%, #1E1F24 0%, ${STAGE.darkSurfaceElevated} 58%, ${STAGE.darkSurface} 100%)`,
    border: STAGE.darkBorder,
    glow: '0 28px 80px rgba(0, 0, 0, 0.72)',
  },
};

/**
 * Rounded radial-glow ambient showcase frame (inspired by the reference video's
 * Setup UI showcase frame, re-tuned to Unswap's calm emerald & slate-blue palette).
 */
export const ShowcaseCard: React.FC<ShowcaseCardProps> = ({
  children,
  variant = 'emerald',
  breadcrumb,
  headerLeft,
  width,
  height,
  padding = 32,
  borderRadius = RADII.showcase,
  enterDelay = 0,
  enterDuration = MOTION.frames.sceneEnter,
  exitFrame,
  exitDuration = 12,
  style,
}) => {
  const frame = useCurrentFrame();
  const enter = interpolate(frame, [enterDelay, enterDelay + enterDuration], [0, 1], {
    easing: Easing.bezier(...MOTION.easeOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const exit =
    exitFrame !== undefined
      ? interpolate(frame, [exitFrame, exitFrame + exitDuration], [1, 0], {
          easing: Easing.bezier(...MOTION.easeInOut),
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        })
      : 1;

  const palette = VARIANT_STYLES[variant];
  const opacity = enter * exit;
  const scale = 0.97 + 0.03 * enter;
  const translateY = (1 - enter) * 20;

  return (
    <div
      style={{
        position: 'relative',
        width,
        height,
        padding,
        borderRadius,
        background: palette.background,
        border: `1px solid ${palette.border}`,
        boxShadow: palette.glow,
        overflow: 'hidden',
        opacity,
        transform: `translate3d(0, ${translateY}px, 0) scale(${scale})`,
        transformOrigin: 'center center',
        display: 'flex',
        flexDirection: 'column',
        boxSizing: 'border-box',
        ...style,
      }}
    >
      {/* Subtle top edge highlight rim for calm macOS hardware polish */}
      <div
        style={{
          position: 'absolute',
          top: 0,
          left: '12%',
          right: '12%',
          height: 1,
          background: 'linear-gradient(90deg, rgba(255,255,255,0) 0%, rgba(255,255,255,0.28) 50%, rgba(255,255,255,0) 100%)',
          pointerEvents: 'none',
        }}
      />

      {headerLeft || breadcrumb ? (
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            marginBottom: 20,
            position: 'relative',
            zIndex: 2,
          }}
        >
          <div>{headerLeft}</div>
          {breadcrumb ? (
            <div
              style={{
                fontFamily: FONTS.mono,
                ...TYPE.badge,
                color: STAGE.textSecondary,
                backgroundColor: 'rgba(0, 0, 0, 0.36)',
                border: '1px solid rgba(255, 255, 255, 0.14)',
                borderRadius: RADII.pill,
                padding: '8px 16px',
                letterSpacing: '0.02em',
                whiteSpace: 'nowrap',
              }}
            >
              {breadcrumb}
            </div>
          ) : null}
        </div>
      ) : null}

      <div style={{ position: 'relative', zIndex: 1, flex: 1, display: 'flex', flexDirection: 'column' }}>
        {children}
      </div>
    </div>
  );
};
