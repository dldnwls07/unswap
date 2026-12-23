import React from 'react';
import { Audio, Sequence, staticFile } from 'remotion';
import { SFX_CUES, TOTAL_FRAMES, type SfxCue, type SfxType } from '../config/timeline';

export const BGM_VOLUME = 0.72;

const SFX_SRC: Record<SfxType, string> = {
  whoosh: 'audio/sfx-whoosh.wav',
  click: 'audio/sfx-click.wav',
  pop: 'audio/sfx-pop.wav',
  chime: 'audio/sfx-chime.wav',
  tick: 'audio/sfx-tick.wav',
};

/** Exact sequence lengths in frames (@ 30fps) so synthesized tails never clip early. */
const SFX_DURATION_FRAMES: Record<SfxType, number> = {
  whoosh: 12, // 0.34s stem -> 0.40s slot
  click: 4,   // 0.07s stem -> 0.13s slot
  pop: 5,     // 0.11s stem -> 0.17s slot
  chime: 34,  // 1.05s stem -> 1.13s slot
  tick: 3,    // 0.045s stem -> 0.10s slot
};

function dbToLinear(db: number): number {
  return 10 ** (db / 20);
}

function clamp01(value: number): number {
  if (value < 0) return 0;
  if (value > 1) return 1;
  return value;
}

/**
 * Computes calm stereo bed gain with gentle cosine ducking around chimes (-2.6 dB)
 * and transition whooshes (-1.8 dB) so SFX sit cleanly without harsh pumping.
 * Matches bgm_duck_gain_at_frame() in scripts/generate_audio.py.
 */
function getBgmVolumeAtFrame(
  frame: number,
  baseVolume: number,
  cues: readonly SfxCue[],
): number {
  let duckDb = 0;

  for (const cue of cues) {
    let depth = 0;
    let attack = 0;
    let hold = 0;
    let release = 0;

    if (cue.type === 'chime') {
      depth = -2.6;
      attack = 4;
      hold = 16;
      release = 26;
    } else if (cue.type === 'whoosh') {
      depth = -1.8;
      attack = 3;
      hold = 6;
      release = 14;
    } else {
      continue;
    }

    const df = frame - cue.frame;
    if (df >= -attack && df <= hold + release) {
      let weight: number;
      if (df < 0) {
        weight = (df + attack) / attack;
      } else if (df <= hold) {
        weight = 1;
      } else {
        weight = 1 - (df - hold) / release;
      }
      const smoothed = 0.5 - 0.5 * Math.cos(Math.PI * clamp01(weight));
      duckDb = Math.min(duckDb, depth * smoothed);
    }
  }

  return baseVolume * dbToLinear(duckDb);
}

export interface AudioTrackProps {
  /** Override BGM bed volume multiplier (defaults to BGM_VOLUME = 0.72). */
  readonly bgmVolume?: number;
  /** Override SFX cue list (defaults to master SFX_CUES from timeline.ts). */
  readonly cues?: readonly SfxCue[];
  /** Disable all audio playback when true. */
  readonly muted?: boolean;
}

/**
 * Calm Design procedural audio bed + frame-accurate SFX cues for Unswap v0.6.2.
 * All WAV stems live under public/audio/ and are generated deterministically by
 * scripts/generate_audio.py (48 kHz, 16-bit stereo PCM).
 */
export const AudioTrack: React.FC<AudioTrackProps> = ({
  bgmVolume = BGM_VOLUME,
  cues = SFX_CUES,
  muted = false,
}) => {
  if (muted) {
    return null;
  }

  return (
    <>
      <Audio
        src={staticFile('audio/bgm-bed.wav')}
        volume={(frame) => getBgmVolumeAtFrame(frame, bgmVolume, cues)}
      />
      {cues.map((cue) => {
        const remaining = TOTAL_FRAMES - cue.frame;
        if (remaining <= 0) {
          return null;
        }
        const durationInFrames = Math.min(SFX_DURATION_FRAMES[cue.type], remaining);
        return (
          <Sequence
            key={`${cue.type}-${cue.frame}`}
            from={cue.frame}
            durationInFrames={durationInFrames}
            layout="none"
          >
            <Audio src={staticFile(SFX_SRC[cue.type])} volume={cue.volume} />
          </Sequence>
        );
      })}
    </>
  );
};
