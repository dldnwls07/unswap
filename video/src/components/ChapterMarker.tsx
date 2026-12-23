import React from 'react';
import { Easing, interpolate, spring, useCurrentFrame, useVideoConfig } from 'remotion';
import {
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

export type ChapterMarkerVariant = 'badge' | 'popped';

export interface ChapterMarkerProps {
  /** Two-digit chapter numeral (e.g. "01".."06"). */
  readonly number: string;
  /** Optional short Korean chapter label. */
  readonly title?: string;
  /** 'badge' shows a calm top-left pill; 'popped' echoes the reference video's brief popped numeral. */
  readonly variant?: ChapterMarkerVariant;
  /** Local start frame inside the scene. Default 0. */
  readonly startFrame?: number;
  /** Hold duration before fading out (when persist is false). Default MOTION.frames.chapterHold (44). */
  readonly holdFrames?: number;
  /** Keep badge visible for the full scene duration. Default true for 'badge', false for 'popped'. */
  readonly persist?: boolean;
  /** Accent hex color. Default UNSWAP_TONE.safe (#66D98F). */
  readonly accentColor?: string;
  readonly style?: React.CSSProperties;
}

/**
 * Calm Unswap interpretation of the reference video's brief popped chapter numeral.
 * Pairs #66D98F mono chapter index with an optional Korean title pill.
 */
export const ChapterMarker: React.FC<ChapterMarkerProps> = ({
  number,
  title,
  variant = 'badge',
  startFrame = 0,
  holdFrames = MOTION.frames.chapterHold,
  persist,
  accentColor = UNSWAP_TONE.safe,
  style,
}) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  const shouldPersist = persist ?? variant === 'badge';
  const localFrame = frame - startFrame;

  if (localFrame < 0) {
    return null;
  }

  const pop = spring({
    frame: localFrame,
    fps,
    config: MOTION.snappySpring,
    durationInFrames: MOTION.frames.chapterPopIn + 6,
  });

  const fadeOutStart = MOTION.frames.chapterPopIn + holdFrames;
  const exitOpacity = shouldPersist
    ? 1
    : interpolate(localFrame, [fadeOutStart, fadeOutStart + MOTION.frames.chapterFadeOut], [1, 0], {
        easing: Easing.bezier(...MOTION.easeInOut),
        extrapolateLeft: 'clamp',
        extrapolateRight: 'clamp',
      });

  if (exitOpacity <= 0.005) {
    return null;
  }

  if (variant === 'popped') {
    const scale = 0.86 + 0.14 * pop;
    return (
      <div
        style={{
          position: 'absolute',
          left: LAYOUT.safeMarginX,
          top: LAYOUT.safeMarginTop,
          display: 'inline-flex',
          alignItems: 'center',
          gap: 16,
          opacity: Math.min(1, pop * 1.15) * exitOpacity,
          transform: `scale(${scale})`,
          transformOrigin: 'left top',
          pointerEvents: 'none',
          zIndex: 40,
          ...style,
        }}
      >
        <span
          style={{
            fontFamily: FONTS.latinMono,
            ...TYPE.chapterNumeral,
            color: accentColor,
            WebkitTextStroke: '3px #000000',
            paintOrder: 'stroke fill',
            textShadow: '0 8px 28px rgba(0, 0, 0, 0.72)',
            fontVariantNumeric: 'tabular-nums',
            lineHeight: 0.95,
          }}
        >
          {number}
        </span>
        {title ? (
          <span
            style={{
              fontFamily: FONTS.sans,
              fontSize: 22,
              fontWeight: 700,
              letterSpacing: '-0.02em',
              color: STAGE.textPrimary,
              backgroundColor: 'rgba(14, 14, 16, 0.86)',
              border: `1px solid ${hexAlpha(accentColor, 0.42)}`,
              borderRadius: RADII.pill,
              padding: '10px 20px',
              boxShadow: '0 10px 28px rgba(0, 0, 0, 0.55)',
              whiteSpace: 'nowrap',
            }}
          >
            {title}
          </span>
        ) : null}
      </div>
    );
  }

  const translateY = (1 - pop) * -8;

  return (
    <div
      style={{
        position: 'absolute',
        left: LAYOUT.safeMarginX,
        top: LAYOUT.safeMarginTop,
        display: 'inline-flex',
        alignItems: 'center',
        gap: 12,
        padding: '8px 18px 8px 10px',
        borderRadius: RADII.pill,
        backgroundColor: 'rgba(14, 14, 16, 0.82)',
        border: `1px solid ${hexAlpha(accentColor, SURFACE_ALPHA.borderTint + 0.14)}`,
        boxShadow: '0 8px 24px rgba(0, 0, 0, 0.48)',
        opacity: Math.min(1, pop * 1.1) * exitOpacity,
        transform: `translate3d(0, ${translateY}px, 0)`,
        pointerEvents: 'none',
        zIndex: 40,
        ...style,
      }}
    >
      <span
        style={{
          fontFamily: FONTS.latinMono,
          fontSize: 15,
          fontWeight: 700,
          fontVariantNumeric: 'tabular-nums',
          color: accentColor,
          backgroundColor: hexAlpha(accentColor, SURFACE_ALPHA.badgeFill + 0.04),
          border: `1px solid ${hexAlpha(accentColor, 0.36)}`,
          borderRadius: RADII.pill,
          padding: '5px 11px',
          lineHeight: 1,
        }}
      >
        {number}
      </span>
      {title ? (
        <span
          style={{
            fontFamily: FONTS.sans,
            fontSize: 18,
            fontWeight: 600,
            letterSpacing: '-0.015em',
            color: STAGE.textPrimary,
            whiteSpace: 'nowrap',
          }}
        >
          {title}
        </span>
      ) : null}
    </div>
  );
};
