import React from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { MOTION, RADII, STAGE } from '../design/theme';

export type MotionCardSurface = 'dark' | 'darkElevated' | 'light' | 'lightSoft' | 'glass';

export interface MotionCardProps {
  readonly children: React.ReactNode;
  readonly surface?: MotionCardSurface;
  /** Optional semantic or subtle accent border color. */
  readonly accentBorder?: string;
  readonly delay?: number;
  readonly duration?: number;
  readonly exitFrame?: number;
  readonly exitDuration?: number;
  readonly offsetX?: number;
  readonly offsetY?: number;
  readonly scaleFrom?: number;
  /** Optional 3D Y-axis rotation (degrees) for perspective card fans. */
  readonly rotateY?: number;
  /** Animate rotateY from this start angle (degrees) to rotateY. */
  readonly rotateYFrom?: number;
  /** Optional 3D X-axis tilt (degrees). */
  readonly rotateX?: number;
  readonly perspective?: number;
  /** Subtle depth blur in px (e.g. stacked background cards in Scene 01). */
  readonly blur?: number;
  /** Resting opacity multiplier (0..1). Default 1. */
  readonly opacity?: number;
  readonly radius?: number;
  readonly padding?: number | string;
  readonly width?: number | string;
  readonly height?: number | string;
  readonly style?: React.CSSProperties;
}

const SURFACE_MAP: Record<
  MotionCardSurface,
  { background: string; border: string; color: string; shadow: string; backdropFilter?: string }
> = {
  dark: {
    background: STAGE.darkSurface,
    border: STAGE.darkBorder,
    color: STAGE.textPrimary,
    shadow: '0 22px 54px rgba(0, 0, 0, 0.62)',
  },
  darkElevated: {
    background: STAGE.darkSurfaceElevated,
    border: 'rgba(255, 255, 255, 0.14)',
    color: STAGE.textPrimary,
    shadow: '0 24px 60px rgba(0, 0, 0, 0.68)',
  },
  light: {
    background: STAGE.lightSurface,
    border: STAGE.lightBorder,
    color: STAGE.lightTextPrimary,
    shadow: '0 24px 64px rgba(0, 0, 0, 0.48)',
  },
  lightSoft: {
    background: STAGE.lightSurfaceSoft,
    border: STAGE.lightBorder,
    color: STAGE.lightTextPrimary,
    shadow: '0 20px 54px rgba(0, 0, 0, 0.45)',
  },
  glass: {
    background: 'rgba(20, 20, 24, 0.76)',
    border: 'rgba(255, 255, 255, 0.16)',
    color: STAGE.textPrimary,
    shadow: '0 20px 54px rgba(0, 0, 0, 0.56)',
    backdropFilter: 'blur(18px)',
  },
};

/**
 * Alternating dark & light rounded card primitive mirroring the reference video's
 * high-contrast conceptual cards, stacked depth layers, and 3D perspective card fan.
 */
export const MotionCard: React.FC<MotionCardProps> = ({
  children,
  surface = 'dark',
  accentBorder,
  delay = 0,
  duration = MOTION.frames.reveal,
  exitFrame,
  exitDuration = 10,
  offsetX = 0,
  offsetY = 22,
  scaleFrom = 0.96,
  rotateY = 0,
  rotateYFrom,
  rotateX = 0,
  perspective = 1200,
  blur = 0,
  opacity = 1,
  radius = RADII.card,
  padding = 28,
  width,
  height,
  style,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);

  const enter = interpolate(frame, [delay, delay + duration], [0, 1], {
    easing: easeOut,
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

  const s = SURFACE_MAP[surface];
  const tx = (1 - enter) * offsetX;
  const ty = (1 - enter) * offsetY;
  const scale = scaleFrom + (1 - scaleFrom) * enter;
  const ry = rotateYFrom !== undefined ? rotateYFrom + (rotateY - rotateYFrom) * enter : rotateY;

  const has3D = ry !== 0 || rotateX !== 0;
  const transform = has3D
    ? `perspective(${perspective}px) translate3d(${tx}px, ${ty}px, 0) rotateY(${ry}deg) rotateX(${rotateX}deg) scale(${scale})`
    : `translate3d(${tx}px, ${ty}px, 0) scale(${scale})`;

  return (
    <div
      style={{
        position: 'relative',
        width,
        height,
        padding,
        borderRadius: radius,
        backgroundColor: s.background,
        border: `1px solid ${accentBorder ?? s.border}`,
        color: s.color,
        boxShadow: s.shadow,
        backdropFilter: s.backdropFilter,
        opacity: enter * exit * opacity,
        transform,
        transformOrigin: 'center center',
        filter: blur > 0 ? `blur(${blur}px)` : undefined,
        boxSizing: 'border-box',
        ...style,
      }}
    >
      {children}
    </div>
  );
};
