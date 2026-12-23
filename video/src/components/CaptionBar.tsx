import React from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { CAPTIONS, type CaptionCue } from '../config/timeline';
import { FONTS, LAYOUT, MOTION, RADII, STAGE, TYPE } from '../design/theme';

export interface CaptionBarProps {
  /** Override captions list (defaults to master CAPTIONS from timeline.ts). */
  readonly captions?: readonly CaptionCue[];
  /** Bottom safe margin in px. Default LAYOUT.captionBottom (58). */
  readonly bottom?: number;
  /** Fade in/out frames at each caption boundary. Default 6. */
  readonly fadeFrames?: number;
}

/**
 * Centered single-line bold white bottom caption bar inside a subtle translucent dark pill.
 * Guarantees crisp legibility across both pitch-black halftone voids and bright white diagram cards.
 */
export const CaptionBar: React.FC<CaptionBarProps> = ({
  captions = CAPTIONS,
  bottom = LAYOUT.captionBottom,
  fadeFrames = 6,
}) => {
  const frame = useCurrentFrame();

  const active = captions.find((cue) => frame >= cue.startFrame && frame <= cue.endFrame);
  if (!active) {
    return null;
  }

  const easeOut = Easing.bezier(...MOTION.easeOut);
  const fadeIn = interpolate(frame, [active.startFrame, active.startFrame + fadeFrames], [0, 1], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const fadeOut = interpolate(frame, [active.endFrame - fadeFrames, active.endFrame], [1, 0], {
    easing: easeOut,
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const opacity = Math.min(fadeIn, fadeOut);
  const translateY = (1 - fadeIn) * 5;

  return (
    <div
      style={{
        position: 'absolute',
        left: 0,
        right: 0,
        bottom,
        display: 'flex',
        justifyContent: 'center',
        alignItems: 'center',
        pointerEvents: 'none',
        zIndex: 100,
      }}
    >
      <div
        style={{
          fontFamily: FONTS.sans,
          ...TYPE.caption,
          color: STAGE.textPrimary,
          backgroundColor: STAGE.captionBg,
          border: `1px solid ${STAGE.captionBorder}`,
          borderRadius: RADII.captionPill,
          padding: '10px 26px',
          whiteSpace: 'nowrap',
          boxShadow: '0 8px 28px rgba(0, 0, 0, 0.52)',
          opacity,
          transform: `translate3d(0, ${translateY}px, 0)`,
          wordBreak: 'keep-all',
        }}
      >
        {active.text}
      </div>
    </div>
  );
};
