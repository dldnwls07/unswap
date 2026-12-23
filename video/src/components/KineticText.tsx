import React from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { FONTS, MOTION, STAGE } from '../design/theme';

export interface KineticTextProps {
  readonly children: React.ReactNode;
  /** Local start frame for entrance animation. Default 0. */
  readonly delay?: number;
  /** Entrance duration in frames. Default MOTION.frames.reveal (16). */
  readonly duration?: number;
  /** Optional local frame to begin calm fade-out. */
  readonly exitFrame?: number;
  /** Exit duration in frames. Default 10. */
  readonly exitDuration?: number;
  /** Vertical slide distance in px. Default 18. */
  readonly yOffset?: number;
  /** Enable overflow-hidden mask reveal for clean editorial headlines. Default true. */
  readonly masked?: boolean;
  /** Semantic element tag. Default 'div'. */
  readonly as?: 'h1' | 'h2' | 'h3' | 'p' | 'div' | 'span';
  readonly color?: string;
  readonly fontFamily?: string;
  readonly style?: React.CSSProperties;
}

/**
 * Calm ease-out Korean/Latin kinetic typography primitive.
 * Enforces word-break: keep-all for natural Hangul phrasing and avoids bouncy overshoot.
 */
export const KineticText: React.FC<KineticTextProps> = ({
  children,
  delay = 0,
  duration = MOTION.frames.reveal,
  exitFrame,
  exitDuration = 10,
  yOffset = 18,
  masked = true,
  as = 'div',
  color = STAGE.textPrimary,
  fontFamily = FONTS.sans,
  style,
}) => {
  const frame = useCurrentFrame();
  const easeOut = Easing.bezier(...MOTION.easeOut);

  const enterProgress = interpolate(frame, [delay, delay + duration], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const exitProgress =
    exitFrame !== undefined
      ? interpolate(frame, [exitFrame, exitFrame + exitDuration], [1, 0], {
          easing: Easing.bezier(...MOTION.easeInOut),
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        })
      : 1;

  const opacity = enterProgress * exitProgress;
  const translateY = (1 - enterProgress) * yOffset + (exitProgress - 1) * 8;

  const Tag = as;

  const innerStyle: React.CSSProperties = {
    color,
    fontFamily,
    wordBreak: 'keep-all',
    opacity,
    transform: `translate3d(0, ${translateY}px, 0)`,
    margin: 0,
    ...style,
  };

  if (!masked) {
    return <Tag style={innerStyle}>{children}</Tag>;
  }

  return (
    <div
      style={{
        overflow: 'hidden',
        display: as === 'span' ? 'inline-block' : 'block',
        paddingBottom: 4,
        marginBottom: -4,
      }}
    >
      <Tag style={innerStyle}>{children}</Tag>
    </div>
  );
};
