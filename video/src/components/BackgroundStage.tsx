import React, { useLayoutEffect, useRef } from 'react';
import { AbsoluteFill, useCurrentFrame, useVideoConfig } from 'remotion';
import { STAGE } from '../design/theme';

export interface BackgroundStageProps {
  /** Spacing between halftone grid dots in pixels. Default 28. */
  readonly pitch?: number;
  /** Maximum radius of bright wave-crest dots in pixels. Default 4.2. */
  readonly maxRadius?: number;
  /** Overall opacity multiplier for the halftone dot matrix (0..1). Default 0.92. */
  readonly dotOpacity?: number;
  /** Wave animation speed multiplier. Default 1.0. */
  readonly speed?: number;
  /** Accent tint for the brightest wave crests (defaults to pure white halftone). */
  readonly dotColor?: string;
  /** Subtle radial vignette intensity (0..1). Default 0.72. */
  readonly vignette?: number;
  /** Optional subtle center ambient tint (e.g. calm emerald wash behind hero cards). */
  readonly ambientGlow?: string;
  /**
   * Optional exact loop duration in frames. When provided, all wave oscillation
   * terms use integer harmonics of 2π * (frame / loopFrames) so frame 0 === frame loopFrames.
   */
  readonly loopFrames?: number;
  readonly children?: React.ReactNode;
}

/**
 * Pitch-black stage with live-animated variable-radius white halftone dot-matrix wave.
 * Rendered deterministically via HTML5 Canvas per Remotion frame to match the reference
 * video's organic drifting vertical wave bands & dark voids at high speed with crisp dots.
 */
export const BackgroundStage: React.FC<BackgroundStageProps> = ({
  pitch = 26,
  maxRadius = 4.6,
  dotOpacity = 1,
  speed = 1,
  dotColor = STAGE.halftoneDot,
  vignette = 0.34,
  ambientGlow,
  loopFrames,
  children,
}) => {
  const frame = useCurrentFrame();
  const { width, height, fps } = useVideoConfig();
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useLayoutEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) {
      return;
    }
    const ctx = canvas.getContext('2d');
    if (!ctx) {
      return;
    }

    ctx.clearRect(0, 0, width, height);
    ctx.fillStyle = STAGE.background;
    ctx.fillRect(0, 0, width, height);

    const useLoop = loopFrames !== undefined && loopFrames > 0;
    const harmonicScale = Math.max(1, Math.round(speed));
    const phase = useLoop ? Math.PI * 2 * (frame / loopFrames) * harmonicScale : 0;
    const t = useLoop ? 0 : (frame / fps) * speed;
    const cols = Math.ceil(width / pitch) + 1;
    const rows = Math.ceil(height / pitch) + 1;
    const offsetX = ((width - (cols - 1) * pitch) / 2);
    const offsetY = ((height - (rows - 1) * pitch) / 2);

    ctx.fillStyle = dotColor;

    for (let c = 0; c < cols; c += 1) {
      const x = offsetX + c * pitch;
      const nx = x / width; // 0..1

      // Vertical column bands drift smoothly sideways like the reference dot-matrix wave
      const bandA = Math.sin(nx * 29.0 + (useLoop ? phase : t * 0.45));
      const bandB = Math.sin(nx * 14.5 + (useLoop ? -phase : -t * 0.31) + 2.1);
      const bandC = Math.cos(nx * 47.0 + (useLoop ? phase : t * 0.21) + 0.7);
      const colStrength = (bandA * 0.46 + bandB * 0.34 + bandC * 0.20 + 1) * 0.5;

      for (let r = 0; r < rows; r += 1) {
        const y = offsetY + r * pitch;
        const ny = y / height; // 0..1

        // Slow vertical/diagonal swell splits columns into organic drifting clusters & voids
        const waveY = Math.sin(ny * 9.2 + (useLoop ? -phase : -t * 0.56) + nx * 6.8) * 0.5 + 0.5;
        const waveDiag = Math.sin((nx * 5.8 + ny * 6.2) + (useLoop ? phase : t * 0.36)) * 0.5 + 0.5;
        const ripple = Math.sin(ny * 19.0 + c * 0.76 + (useLoop ? -phase * 2 : -t * 0.90)) * 0.5 + 0.5;

        const raw = colStrength * 0.54 + waveY * 0.26 + waveDiag * 0.12 + ripple * 0.08;

        // Crisp threshold leaves clean empty pitch-black corridors between bright wave clusters
        const edge0 = 0.51;
        const edge1 = 0.82;
        if (raw <= edge0) {
          continue;
        }
        const u = Math.min(1, (raw - edge0) / (edge1 - edge0));
        const eased = u * u * (3 - 2 * u);

        // Gently lift perimeter brightness while keeping center readable under dark/light cards
        const dx = nx - 0.5;
        const dy = ny - 0.5;
        const distFromCenter = Math.sqrt(dx * dx + dy * dy);
        const edgeLift = 0.70 + Math.min(0.30, distFromCenter * 0.62);

        const radius = Math.max(0.9, eased * maxRadius * edgeLift);
        const alpha = Math.min(1, (0.36 + eased * 0.64) * dotOpacity * edgeLift);

        ctx.globalAlpha = alpha;
        ctx.beginPath();
        ctx.arc(x, y, radius, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    ctx.globalAlpha = 1;
  }, [frame, width, height, fps, pitch, maxRadius, dotOpacity, speed, dotColor, loopFrames]);

  return (
    <AbsoluteFill style={{ backgroundColor: STAGE.background, overflow: 'hidden' }}>
      <canvas
        ref={canvasRef}
        width={width}
        height={height}
        style={{
          position: 'absolute',
          inset: 0,
          width: '100%',
          height: '100%',
          display: 'block',
        }}
      />

      {ambientGlow ? (
        <AbsoluteFill
          style={{
            background: ambientGlow,
            pointerEvents: 'none',
          }}
        />
      ) : null}

      {vignette > 0 ? (
        <AbsoluteFill
          style={{
            background: `radial-gradient(ellipse 76% 74% at 50% 48%, rgba(0,0,0,0) 42%, rgba(0,0,0,${vignette}) 100%)`,
            pointerEvents: 'none',
          }}
        />
      ) : null}

      {children}
    </AbsoluteFill>
  );
};
