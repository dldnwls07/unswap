import React, { useId } from 'react';
import { Easing, interpolate, useCurrentFrame } from 'remotion';
import { LAYOUT, MOTION, UNSWAP_TONE } from '../design/theme';

export interface Point2D {
  readonly x: number;
  readonly y: number;
}

export interface SplineConnectorProps {
  readonly from: Point2D;
  readonly to: Point2D;
  /** Optional explicit cubic Bezier control points; auto-computed as smooth S-curve otherwise. */
  readonly cp1?: Point2D;
  readonly cp2?: Point2D;
  /** Curve orientation hint when cp1/cp2 are omitted. Default 'horizontal'. */
  readonly orientation?: 'horizontal' | 'vertical';
  readonly color?: string;
  readonly strokeWidth?: number;
  /** Dashed stroke for exception/blocked/detect-only branches. */
  readonly dashed?: boolean;
  readonly dashPattern?: string;
  readonly delay?: number;
  readonly duration?: number;
  readonly exitFrame?: number;
  readonly exitDuration?: number;
  /** Optional pulsing dot gliding cleanly along the curve after draw-in. */
  readonly showTravelDot?: boolean;
  readonly travelDotRadius?: number;
  /** Travel cycle duration in frames. Default 48. */
  readonly travelPeriod?: number;
  readonly showEndpoints?: boolean;
  readonly arrowHead?: boolean;
  readonly opacity?: number;
  readonly svgWidth?: number;
  readonly svgHeight?: number;
  readonly style?: React.CSSProperties;
}

function cubicBezierPoint(p0: Point2D, p1: Point2D, p2: Point2D, p3: Point2D, t: number): Point2D {
  const mt = 1 - t;
  const mt2 = mt * mt;
  const t2 = t * t;
  return {
    x: mt2 * mt * p0.x + 3 * mt2 * t * p1.x + 3 * mt * t2 * p2.x + t2 * t * p3.x,
    y: mt2 * mt * p0.y + 3 * mt2 * t * p1.y + 3 * mt * t2 * p2.y + t2 * t * p3.y,
  };
}

function cubicBezierTangentAngle(
  p0: Point2D,
  p1: Point2D,
  p2: Point2D,
  p3: Point2D,
  t: number,
): number {
  const mt = 1 - t;
  const dx =
    3 * mt * mt * (p1.x - p0.x) + 6 * mt * t * (p2.x - p1.x) + 3 * t * t * (p3.x - p2.x);
  const dy =
    3 * mt * mt * (p1.y - p0.y) + 6 * mt * t * (p2.y - p1.y) + 3 * t * t * (p3.y - p2.y);
  return Math.atan2(dy, dx);
}

/** Approximate arc length via polyline sampling (avoids relying on DOM getTotalLength). */
function approxCubicLength(p0: Point2D, p1: Point2D, p2: Point2D, p3: Point2D): number {
  const steps = 40;
  let length = 0;
  let prev = p0;
  for (let i = 1; i <= steps; i += 1) {
    const pt = cubicBezierPoint(p0, p1, p2, p3, i / steps);
    length += Math.hypot(pt.x - prev.x, pt.y - prev.y);
    prev = pt;
  }
  return length;
}

/**
 * Animated SVG cubic Bezier connector matching the reference video's sleek flow curves.
 * Uses pure deterministic math for stroke draw-in, arrowhead placement, and travel dot.
 */
export const SplineConnector: React.FC<SplineConnectorProps> = ({
  from,
  to,
  cp1,
  cp2,
  orientation = 'horizontal',
  color = UNSWAP_TONE.safe,
  strokeWidth = 2.5,
  dashed = false,
  dashPattern = '7 7',
  delay = 0,
  duration = MOTION.frames.splineDraw,
  exitFrame,
  exitDuration = 10,
  showTravelDot = false,
  travelDotRadius = 4.5,
  travelPeriod = 54,
  showEndpoints = true,
  arrowHead = false,
  opacity = 1,
  svgWidth = LAYOUT.width,
  svgHeight = LAYOUT.height,
  style,
}) => {
  const frame = useCurrentFrame();
  const clipMaskId = `spline-reveal-${useId().replace(/:/g, '')}`;

  const resolvedCp1: Point2D =
    cp1 ??
    (orientation === 'horizontal'
      ? { x: from.x + (to.x - from.x) * 0.5, y: from.y }
      : { x: from.x, y: from.y + (to.y - from.y) * 0.5 });

  const resolvedCp2: Point2D =
    cp2 ??
    (orientation === 'horizontal'
      ? { x: from.x + (to.x - from.x) * 0.5, y: to.y }
      : { x: to.x, y: from.y + (to.y - from.y) * 0.5 });

  const drawProgress = interpolate(frame, [delay, delay + duration], [0, 1], {
    easing: Easing.bezier(...MOTION.easeOut),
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

  const finalOpacity = opacity * exitProgress;
  if (drawProgress <= 0.001 || finalOpacity <= 0.001) {
    return null;
  }

  const d = `M ${from.x} ${from.y} C ${resolvedCp1.x} ${resolvedCp1.y}, ${resolvedCp2.x} ${resolvedCp2.y}, ${to.x} ${to.y}`;
  const pathLength = approxCubicLength(from, resolvedCp1, resolvedCp2, to);

  // Use clip-path length mask when dashed so dashes stay intact while drawing in cleanly
  const dashOffset = pathLength * (1 - drawProgress);

  const endAngleDeg =
    (cubicBezierTangentAngle(from, resolvedCp1, resolvedCp2, to, 1) * 180) / Math.PI;

  const dotActive = showTravelDot && frame >= delay + duration;
  const dotPhase = dotActive ? ((frame - (delay + duration)) % travelPeriod) / travelPeriod : 0;
  const dotPt = cubicBezierPoint(from, resolvedCp1, resolvedCp2, to, dotPhase);
  const dotAlpha = Math.sin(dotPhase * Math.PI);

  return (
    <svg
      width={svgWidth}
      height={svgHeight}
      viewBox={`0 0 ${svgWidth} ${svgHeight}`}
      style={{
        position: 'absolute',
        inset: 0,
        width: '100%',
        height: '100%',
        pointerEvents: 'none',
        overflow: 'visible',
        opacity: finalOpacity,
        ...style,
      }}
    >
      {dashed ? (
        <defs>
          <mask id={clipMaskId}>
            <path
              d={d}
              fill="none"
              stroke="#FFFFFF"
              strokeWidth={strokeWidth + 6}
              strokeDasharray={pathLength}
              strokeDashoffset={dashOffset}
              strokeLinecap="round"
            />
          </mask>
        </defs>
      ) : null}

      <path
        d={d}
        fill="none"
        stroke={color}
        strokeWidth={strokeWidth}
        strokeLinecap="round"
        strokeDasharray={dashed ? dashPattern : pathLength}
        strokeDashoffset={dashed ? 0 : dashOffset}
        mask={dashed ? `url(#${clipMaskId})` : undefined}
      />

      {showEndpoints ? (
        <circle cx={from.x} cy={from.y} r={strokeWidth + 1.5} fill={color} opacity={drawProgress} />
      ) : null}

      {showEndpoints && drawProgress > 0.92 && !arrowHead ? (
        <circle
          cx={to.x}
          cy={to.y}
          r={strokeWidth + 1.5}
          fill={color}
          opacity={interpolate(drawProgress, [0.92, 1], [0, 1], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
          })}
        />
      ) : null}

      {arrowHead && drawProgress > 0.85 ? (
        <g
          transform={`translate(${to.x}, ${to.y}) rotate(${endAngleDeg})`}
          opacity={interpolate(drawProgress, [0.85, 1], [0, 1], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
          })}
        >
          <path
            d={`M ${-strokeWidth * 4.2} ${-strokeWidth * 2.5} L 1 0 L ${-strokeWidth * 4.2} ${strokeWidth * 2.5}`}
            fill="none"
            stroke={color}
            strokeWidth={strokeWidth}
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </g>
      ) : null}

      {dotActive ? (
        <g opacity={dotAlpha * 0.95}>
          <circle cx={dotPt.x} cy={dotPt.y} r={travelDotRadius * 2.2} fill={color} opacity={0.28} />
          <circle cx={dotPt.x} cy={dotPt.y} r={travelDotRadius} fill={color} />
        </g>
      ) : null}
    </svg>
  );
};
