import React from 'react';
import { AbsoluteFill } from 'remotion';
import { linearTiming, TransitionSeries } from '@remotion/transitions';
import { fade } from '@remotion/transitions/fade';
import { BackgroundStage, CaptionBar } from './components';
import { AudioTrack } from './components/AudioTrack';
import { SCENES, TRANSITION_FRAMES, type SceneComponentName } from './config/timeline';
import {
  Scene01Hook,
  Scene02MeetUnswap,
  Scene03ProcessGuardian,
  Scene04SafetyPipeline,
  Scene05CachesAndMemory,
  Scene06CliAndOutro,
} from './scenes';

const SCENE_COMPONENTS: Record<SceneComponentName, React.FC<{ includeBackground?: boolean }>> = {
  Scene01Hook,
  Scene02MeetUnswap,
  Scene03ProcessGuardian,
  Scene04SafetyPipeline,
  Scene05CachesAndMemory,
  Scene06CliAndOutro,
};

/**
 * Master Unswap v0.6.2 explainer composition (1920x1080 @ 30fps, 2280 frames / 76.00s).
 *
 * One shared <BackgroundStage> keeps the animated white halftone dot-matrix wave
 * seamless across every TransitionSeries fade while each scene receives includeBackground={false}.
 * <CaptionBar /> and <AudioTrack /> sit above TransitionSeries so captions and audio stay crisp.
 */
export const UnswapExplainer: React.FC = () => {
  return (
    <AbsoluteFill>
      <BackgroundStage
        ambientGlow="radial-gradient(ellipse 68% 60% at 50% 48%, rgba(12, 59, 40, 0.16) 0%, rgba(0, 0, 0, 0) 72%)"
      >
        <TransitionSeries>
          {SCENES.map((scene, index) => {
            const SceneComponent = SCENE_COMPONENTS[scene.componentName];
            return (
              <React.Fragment key={scene.id}>
                <TransitionSeries.Sequence durationInFrames={scene.durationInFrames}>
                  <SceneComponent includeBackground={false} />
                </TransitionSeries.Sequence>
                {index < SCENES.length - 1 ? (
                  <TransitionSeries.Transition
                    presentation={fade()}
                    timing={linearTiming({ durationInFrames: TRANSITION_FRAMES })}
                  />
                ) : null}
              </React.Fragment>
            );
          })}
        </TransitionSeries>

        <CaptionBar />
        <AudioTrack />
      </BackgroundStage>
    </AbsoluteFill>
  );
};
