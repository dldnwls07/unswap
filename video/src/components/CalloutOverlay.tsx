import React from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { FONTS, hexAlpha, MOTION, RADII, STAGE, SURFACE_ALPHA, TYPE, UNSWAP_TONE } from '../design/theme';

export type CalloutTone = 'safe' | 'caution' | 'critical' | 'protected' | 'neutral';

export interface NormalizedRect {
  /** Left edge (0..1 relative to parent container). */
  readonly x: number;
  /** Top edge (0..1 relative to parent container). */
  readonly y: number;
  /** Width (0..1 relative to parent container). */
  readonly w: number;
  /** Height (0..1 relative to parent container). */
  readonly h: number;
}

export interface CalloutOverlayProps {
  /** Target bounding box in normalized 0..1 coordinates. */
  readonly target: NormalizedRect;
  /** Semantic Unswap tone or explicit #RRGGBB hex. Default 'safe'. */
  readonly tone?: CalloutTone | string;
  /** Local frame when the cursor begins gliding toward the target. */
  readonly startFrame?: number;
  /** Glide duration in frames. Default MOTION.frames.cursorGlide (24). */
  readonly glideDuration?: number;
  /** Normalized starting position for the cursor. Default bottom-right of target. */
  readonly cursorFrom?: { readonly x: number; readonly y: number };
  /** Hide the pointer cursor after ripple finishes (or disable entirely). Default true. */
  readonly showCursor?: boolean;
  /** Hide cursor after clicking. Default true. */
  readonly hideCursorAfterClick?: boolean;
  /** Optional floating label pill text. */
  readonly label?: string;
  /** Placement of floating label relative to target rect. Default 'top'. */
  readonly labelPosition?: 'top' | 'bottom' | 'left' | 'right';
  /** Border radius of the 2px focus outline. Default 10. */
  readonly borderRadius?: number;
  /** Local frame when the highlight fades out cleanly. */
  readonly exitFrame?: number;
  readonly exitDuration?: number;
  /** Subtle dark spotlight dim outside target? Keep subtle (0..0.45). Default 0. */
  readonly dimOutside?: number;
}

export function resolveCalloutColor(tone: CalloutTone | string): string {
  switch (tone) {
    case 'safe':
      return UNSWAP_TONE.safe;
    case 'caution':
      return UNSWAP_TONE.caution;
    case 'critical':
      return UNSWAP_TONE.critical;
    case 'protected':
      return UNSWAP_TONE.protected;
    case 'neutral':
      return '#D2D2D8';
    default:
      return tone;
  }
}

/**
 * 3-beat UI callout choreography matching the reference video:
 * 1) Pointer cursor glides on a damped Bezier path
 * 2) Translucent click ripple expands cleanly on arrival
 * 3) Crisp 2px semantic focus border + optional floating label pill lock onto the target
 */
export const CalloutOverlay: React.FC<CalloutOverlayProps> = ({
  target,
  tone = 'safe',
  startFrame = 0,
  glideDuration = MOTION.frames.cursorGlide,
  cursorFrom,
  showCursor = true,
  hideCursorAfterClick = true,
  label,
  labelPosition = 'top',
  borderRadius = RADII.cardSmall,
  exitFrame,
  exitDuration = 10,
  dimOutside = 0,
}) => {
  const frame = useCurrentFrame();
  const color = resolveCalloutColor(tone);
  const clickFrame = startFrame + glideDuration;

  const targetCx = target.x + target.w / 2;
  const targetCy = target.y + target.h / 2;
  const originX = cursorFrom?.x ?? Math.min(0.95, targetCx + 0.14);
  const originY = cursorFrom?.y ?? Math.min(0.95, targetCy + 0.16);

  const globalExit =
    exitFrame !== undefined
      ? interpolate(frame, [exitFrame, exitFrame + exitDuration], [1, 0], {
          easing: Easing.bezier(...MOTION.easeInOut),
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        })
      : 1;

  // Beat 1: Cursor glide along slight organic arc
  const glideT = interpolate(frame, [startFrame, clickFrame], [0, 1], {
    easing: Easing.bezier(...MOTION.easeInOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const cursorEnterOpacity = interpolate(frame, [startFrame, startFrame + 6], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const cursorPostClickOpacity = hideCursorAfterClick
    ? interpolate(frame, [clickFrame + 14, clickFrame + 24], [1, 0], {
        extrapolateLeft: 'clamp',
        extrapolateRight: 'clamp',
      })
    : 1;
  const cursorOpacity = cursorEnterOpacity * cursorPostClickOpacity * globalExit;

  // Gentle arc control offset perpendicular to travel vector
  const arcOffset = Math.sin(glideT * Math.PI) * 0.032;
  const cursorX = originX + (targetCx - originX) * glideT + arcOffset;
  const cursorY = originY + (targetCy - originY) * glideT - arcOffset * 0.6;
  const pressScale =
    frame >= clickFrame && frame < clickFrame + 6
      ? interpolate(frame, [clickFrame, clickFrame + 2, clickFrame + 6], [1, 0.86, 1], {
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        })
      : 1;

  // Beat 2: Translucent click ripple
  const rippleT = interpolate(frame, [clickFrame, clickFrame + MOTION.frames.ripple], [0, 1], {
    easing: Easing.bezier(...MOTION.easeOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const rippleActive = frame >= clickFrame && frame <= clickFrame + MOTION.frames.ripple;
  const rippleSize = 18 + rippleT * 74;
  const rippleOpacity = (1 - rippleT) * 0.72 * globalExit;

  // Beat 3: Crisp 2px semantic focus border + label pill
  const focusT = interpolate(frame, [clickFrame + 2, clickFrame + 14], [0, 1], {
    easing: Easing.bezier(...MOTION.easeOut),
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const focusOpacity = focusT * globalExit;
  const focusScale = 1.03 - 0.03 * focusT;

  const labelStyle = getLabelStyle(labelPosition);

  return (
    <div style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}>
      {focusOpacity > 0.01 ? (
        <div
          style={{
            position: 'absolute',
            left: `${target.x * 100}%`,
            top: `${target.y * 100}%`,
            width: `${target.w * 100}%`,
            height: `${target.h * 100}%`,
            borderRadius,
            border: `2px solid ${color}`,
            backgroundColor: hexAlpha(color, SURFACE_ALPHA.calloutFill * 0.75),
            boxShadow: `0 0 0 4px ${hexAlpha(color, SURFACE_ALPHA.focusRingGlow * 0.55)}, 0 0 24px ${hexAlpha(color, SURFACE_ALPHA.focusRingGlow)}${dimOutside > 0 ? `, 0 0 0 2000px rgba(0,0,0,${dimOutside * focusOpacity})` : ''}`,
            opacity: focusOpacity,
            transform: `scale(${focusScale})`,
            transformOrigin: 'center center',
            boxSizing: 'border-box',
          }}
        >
          {label ? (
            <div
              style={{
                position: 'absolute',
                ...labelStyle,
                display: 'inline-flex',
                alignItems: 'center',
                gap: 7,
                padding: '6px 12px',
                borderRadius: RADII.pill,
                backgroundColor: 'rgba(14, 14, 16, 0.94)',
                border: `1px solid ${hexAlpha(color, 0.65)}`,
                boxShadow: `0 8px 24px rgba(0, 0, 0, 0.55)`,
                color: STAGE.textPrimary,
                fontFamily: FONTS.sans,
                ...TYPE.badge,
                fontSize: 14,
                fontWeight: 700,
                whiteSpace: 'nowrap',
              }}
            >
              <span
                style={{
                  width: 7,
                  height: 7,
                  borderRadius: '50%',
                  backgroundColor: color,
                  flexShrink: 0,
                }}
              />
              {label}
            </div>
          ) : null}
        </div>
      ) : null}

      {rippleActive && rippleOpacity > 0.01 ? (
        <div
          style={{
            position: 'absolute',
            left: `${targetCx * 100}%`,
            top: `${targetCy * 100}%`,
            width: rippleSize,
            height: rippleSize,
            borderRadius: '50%',
            transform: 'translate(-50%, -50%)',
            border: `2px solid ${hexAlpha(color, 0.9)}`,
            backgroundColor: hexAlpha(color, 0.2),
            opacity: rippleOpacity,
          }}
        />
      ) : null}

      {showCursor && cursorOpacity > 0.01 && frame >= startFrame ? (
        <svg
          width="28"
          height="28"
          viewBox="0 0 28 28"
          style={{
            position: 'absolute',
            left: `${cursorX * 100}%`,
            top: `${cursorY * 100}%`,
            transform: `translate(-4px, -3px) scale(${pressScale})`,
            transformOrigin: '4px 3px',
            opacity: cursorOpacity,
            filter: 'drop-shadow(0 4px 10px rgba(0,0,0,0.65))',
          }}
        >
          <path
            d="M4.5 3.5L4.5 21.2L9.4 16.5L13.1 24.4L16.2 22.9L12.6 15.2L19.4 15.2L4.5 3.5Z"
            fill="#FFFFFF"
            stroke="#111113"
            strokeWidth="1.8"
            strokeLinejoin="round"
          />
        </svg>
      ) : null}
    </div>
  );
};

function getLabelStyle(pos: 'top' | 'bottom' | 'left' | 'right'): React.CSSProperties {
  switch (pos) {
    case 'bottom':
      return { left: '50%', top: '100%', transform: 'translate(-50%, 10px)' };
    case 'left':
      return { right: '100%', top: '50%', transform: 'translate(-12px, -50%)' };
    case 'right':
      return { left: '100%', top: '50%', transform: 'translate(12px, -50%)' };
    case 'top':
    default:
      return { left: '50%', bottom: '100%', transform: 'translate(-50%, -10px)' };
  }
}
