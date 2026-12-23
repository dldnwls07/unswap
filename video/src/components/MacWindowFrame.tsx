import React from 'react';
import { Easing, Img, interpolate, staticFile, useCurrentFrame } from 'remotion';
import { LAYOUT, MOTION, RADII } from '../design/theme';

export interface CameraFocusStep {
  /** Local frame when the camera begins gliding to this target. */
  readonly frame: number;
  /** Normalized horizontal focal point (0..1) relative to screenshot width. */
  readonly x: number;
  /** Normalized vertical focal point (0..1) relative to screenshot height. */
  readonly y: number;
  /** Zoom scale (clamped cleanly between 1.0 and maxScale so 870x774 stays sharp). */
  readonly zoom: number;
  /** Transition duration in frames. Default 24. */
  readonly duration?: number;
}

export interface MacWindowFrameProps {
  /** Asset path relative to video/public/ (e.g. ASSETS.processesKo). */
  readonly src: string;
  /** Rendered frame width in px. Height preserves 870:774 aspect ratio unless specified. */
  readonly width?: number;
  readonly height?: number;
  /** Static focal point (0..1) when focusSteps is not used. Default center (0.5, 0.5). */
  readonly focusX?: number;
  readonly focusY?: number;
  /** Static zoom multiplier. Default 1.0. */
  readonly zoom?: number;
  /** Animated camera pan/zoom sequence in normalized screenshot coordinates. */
  readonly focusSteps?: readonly CameraFocusStep[];
  /** Upper zoom bound to preserve sharpness of 1x 870x774 captures. Default 1.55. */
  readonly maxScale?: number;
  readonly borderRadius?: number;
  readonly alt?: string;
  readonly shadow?: boolean;
  /** Overlay rendered inside the zoomed screenshot plane (ideal for normalized callouts). */
  readonly children?: React.ReactNode;
  /** Overlay rendered unscaled above the frame (e.g. floating crisp badges). */
  readonly unscaledOverlay?: React.ReactNode;
  readonly style?: React.CSSProperties;
}

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

function evaluateCamera(
  frame: number,
  steps: readonly CameraFocusStep[] | undefined,
  fallbackX: number,
  fallbackY: number,
  fallbackZoom: number,
  maxScale: number,
): { x: number; y: number; zoom: number } {
  if (!steps || steps.length === 0) {
    return {
      x: clamp(fallbackX, 0, 1),
      y: clamp(fallbackY, 0, 1),
      zoom: clamp(fallbackZoom, 1, maxScale),
    };
  }

  const ease = Easing.bezier(...MOTION.easeInOut);
  let curX = clamp(fallbackX, 0, 1);
  let curY = clamp(fallbackY, 0, 1);
  let curZ = clamp(fallbackZoom, 1, maxScale);

  for (const step of steps) {
    const dur = step.duration ?? MOTION.frames.cursorGlide;
    const t = interpolate(frame, [step.frame, step.frame + dur], [0, 1], {
      easing: ease,
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });
    if (t <= 0) {
      break;
    }
    const targetX = clamp(step.x, 0, 1);
    const targetY = clamp(step.y, 0, 1);
    const targetZ = clamp(step.zoom, 1, maxScale);
    curX += (targetX - curX) * t;
    curY += (targetY - curY) * t;
    curZ += (targetZ - curZ) * t;
  }

  return { x: curX, y: curY, zoom: curZ };
}

/**
 * Crisp macOS window presentation frame for Unswap's 870x774 dark-mode screenshots.
 * Keeps pan/zoom smoothly damped and bounded so 1x captures never turn mushy, and
 * shares the exact transformed plane with children so normalized (0..1) callouts stay locked.
 */
export const MacWindowFrame: React.FC<MacWindowFrameProps> = ({
  src,
  width = 870,
  height,
  focusX = 0.5,
  focusY = 0.5,
  zoom = 1,
  focusSteps,
  maxScale = 1.55,
  borderRadius = RADII.tile,
  alt = 'Unswap macOS window',
  shadow = true,
  children,
  unscaledOverlay,
  style,
}) => {
  const frame = useCurrentFrame();
  const aspect = LAYOUT.screenshotNativeHeight / LAYOUT.screenshotNativeWidth;
  const computedHeight = height ?? Math.round(width * aspect);

  const cam = evaluateCamera(frame, focusSteps, focusX, focusY, zoom, maxScale);

  // Clamp pan offset so scaled screenshot edges never pull away from viewport bounds
  const halfVisibleW = 0.5 / cam.zoom;
  const halfVisibleH = 0.5 / cam.zoom;
  const clampedX = cam.zoom <= 1.0001 ? 0.5 : clamp(cam.x, halfVisibleW, 1 - halfVisibleW);
  const clampedY = cam.zoom <= 1.0001 ? 0.5 : clamp(cam.y, halfVisibleH, 1 - halfVisibleH);

  const txPercent = (0.5 - clampedX) * 100 * cam.zoom;
  const tyPercent = (0.5 - clampedY) * 100 * cam.zoom;

  return (
    <div
      style={{
        position: 'relative',
        width,
        height: computedHeight,
        borderRadius: cam.zoom > 1.001 ? borderRadius : 0,
        overflow: cam.zoom > 1.001 ? 'hidden' : 'visible',
        backgroundColor: 'transparent',
        flexShrink: 0,
        ...style,
      }}
    >
      <div
        style={{
          position: 'absolute',
          inset: 0,
          transformOrigin: 'center center',
          transform: `translate3d(${txPercent}%, ${tyPercent}%, 0) scale(${cam.zoom})`,
        }}
      >
        <Img
          src={staticFile(src)}
          alt={alt}
          style={{
            width: '100%',
            height: '100%',
            objectFit: 'contain',
            display: 'block',
            filter: shadow ? 'drop-shadow(0 24px 48px rgba(0, 0, 0, 0.58))' : undefined,
          }}
        />
        {children ? (
          <div style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}>{children}</div>
        ) : null}
      </div>

      {unscaledOverlay ? (
        <div style={{ position: 'absolute', inset: 0, pointerEvents: 'none' }}>
          {unscaledOverlay}
        </div>
      ) : null}
    </div>
  );
};
