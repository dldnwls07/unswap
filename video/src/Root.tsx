import React from 'react';
import { Composition } from 'remotion';
import { FPS, HEIGHT, TOTAL_FRAMES, WIDTH } from './config/timeline';
import { UnswapExplainer } from './UnswapExplainer';
import {
  README_LOOP_FPS,
  README_LOOP_FRAMES,
  README_LOOP_HEIGHT,
  README_LOOP_WIDTH,
  UnswapReadmeLoop,
} from './UnswapReadmeLoop';

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition
        id="UnswapExplainer"
        component={UnswapExplainer}
        durationInFrames={TOTAL_FRAMES}
        fps={FPS}
        width={WIDTH}
        height={HEIGHT}
      />
      <Composition
        id="UnswapReadmeLoopKo"
        component={UnswapReadmeLoop}
        durationInFrames={README_LOOP_FRAMES}
        fps={README_LOOP_FPS}
        width={README_LOOP_WIDTH}
        height={README_LOOP_HEIGHT}
        defaultProps={{ locale: 'ko' as const }}
      />
      <Composition
        id="UnswapReadmeLoopEn"
        component={UnswapReadmeLoop}
        durationInFrames={README_LOOP_FRAMES}
        fps={README_LOOP_FPS}
        width={README_LOOP_WIDTH}
        height={README_LOOP_HEIGHT}
        defaultProps={{ locale: 'en' as const }}
      />
    </>
  );
};
