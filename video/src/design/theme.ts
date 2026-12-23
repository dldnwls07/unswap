/**
 * Unswap v0.6.2 Explainer Video — Design System Tokens
 *
 * Fuses:
 * 1. Reference visual grammar: #000000 animated white halftone dot-matrix stage,
 *    alternating dark/light rounded cards, Bezier splines, cursor->ripple->focus rings.
 * 2. Unswap Calm Design palette (App/DesignTokens.swift & docs/design-system.md):
 *    no harsh primaries, no blinking alarms, damped ease-out motion only.
 */

export const STAGE = {
  /** Pitch-black canvas behind the animated white halftone dot-matrix wave. */
  background: '#000000',
  backgroundDeep: '#020202',
  /** Signature animated halftone dot color. */
  halftoneDot: '#FFFFFF',
  /** Vignette edges keep attention centered on hero cards. */
  vignetteColor: 'rgba(0, 0, 0, 0.72)',

  /** Alternating dark card surfaces (match macOS dark mode + reference rhythm). */
  darkSurface: '#0E0E10',
  darkSurfaceElevated: '#131315',
  darkSidebar: '#18171C',
  darkInput: '#201F24',
  darkTile: '#262629',
  darkBorder: 'rgba(255, 255, 255, 0.12)',
  darkBorderSubtle: 'rgba(255, 255, 255, 0.08)',

  /** Contrasting light card surfaces for diagrams & conceptual contrast. */
  lightSurface: '#FFFFFF',
  lightSurfaceSoft: '#F3F3F1',
  lightChip: '#E6E6E9',
  lightBorder: 'rgba(0, 0, 0, 0.10)',
  lightTextPrimary: '#111113',
  lightTextSecondary: '#4A4A52',

  /** Showcase ambient radial glow frames (calm emerald primary, slate-blue secondary). */
  emeraldGlowInner: '#0C3B28',
  emeraldGlowMid: '#07241A',
  emeraldGlowEdge: '#04120D',
  emeraldRim: 'rgba(102, 217, 143, 0.28)',

  slateBlueGlowInner: '#0B2B5C',
  slateBlueGlowMid: '#071B3B',
  slateBlueGlowEdge: '#040E1F',
  slateBlueRim: 'rgba(133, 189, 255, 0.26)',

  /** Text hierarchy on dark surfaces. */
  textPrimary: '#FFFFFF',
  textSecondary: 'rgba(255, 255, 255, 0.74)',
  textMuted: 'rgba(255, 255, 255, 0.50)',

  /** Bottom single-line caption pill (high legibility across black or white cards). */
  captionBg: 'rgba(0, 0, 0, 0.78)',
  captionBorder: 'rgba(255, 255, 255, 0.10)',
} as const;

/** Exact dark-mode hex colors from App/DesignTokens.swift. */
export const UNSWAP_TONE = {
  safe: '#66D98F',
  caution: '#FAB852',
  critical: '#FF807A',
  protected: '#85BDFF',
  neutral: 'rgba(255, 255, 255, 0.62)',
} as const;

/** Exact light-mode hex colors from App/DesignTokens.swift (for light diagram cards). */
export const UNSWAP_TONE_LIGHT = {
  safe: '#14733D',
  caution: '#995700',
  critical: '#AD2429',
  protected: '#2461B8',
  neutral: '#5A5A63',
} as const;

/** Exact MemoryPalette colors from App/DesignTokens.swift (dark & light). */
export const MEMORY_PALETTE = {
  dark: {
    app: '#5CCCF0',
    wired: '#FAA847',
    compressed: '#C28AF5',
    available: '#7A7A7A',
  },
  light: {
    app: '#007AAD',
    wired: '#B86100',
    compressed: '#7538BD',
    available: '#808080',
  },
} as const;

/** Pressure status palette (paired with shape: circle / triangle / diamond). */
export const PRESSURE_COLOR = {
  dark: {
    normal: '#78E3A6',
    warning: '#F5D66B',
    critical: '#FF9694',
  },
  light: {
    normal: '#17663D',
    warning: '#785400',
    critical: '#9E2B33',
  },
} as const;

/** Derived translucent surface opacities matching docs/design-system.md. */
export const SURFACE_ALPHA = {
  calloutFill: 0.08,
  badgeFill: 0.14,
  borderTint: 0.18,
  focusRingGlow: 0.24,
} as const;

/** Converts a #RRGGBB hex string to rgba() at the given opacity. */
export function hexAlpha(hex: string, alpha: number): string {
  const clean = hex.replace('#', '');
  const r = parseInt(clean.slice(0, 2), 16);
  const g = parseInt(clean.slice(2, 4), 16);
  const b = parseInt(clean.slice(4, 6), 16);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

/**
 * Verified locally installed font stacks (macOS system + D2Coding).
 * Pretendard / Noto Sans KR / Inter / JetBrains Mono are NOT installed locally.
 */
export const FONTS = {
  sans: '-apple-system, "SF Pro Display", "Apple SD Gothic Neo", sans-serif',
  mono: '"D2Coding", "SF Mono", "Menlo", monospace',
  latinMono: 'ui-monospace, "SF Mono", "Menlo", "D2Coding", monospace',
} as const;

/** Typography scale tuned for 1920x1080 readability. */
export const TYPE = {
  heroTitle: { fontSize: 72, lineHeight: 1.12, fontWeight: 700, letterSpacing: '-0.03em' },
  sectionTitle: { fontSize: 48, lineHeight: 1.18, fontWeight: 700, letterSpacing: '-0.025em' },
  cardTitle: { fontSize: 28, lineHeight: 1.25, fontWeight: 700, letterSpacing: '-0.015em' },
  body: { fontSize: 22, lineHeight: 1.45, fontWeight: 500, letterSpacing: '-0.01em' },
  caption: { fontSize: 34, lineHeight: 1.22, fontWeight: 700, letterSpacing: '-0.02em' },
  badge: { fontSize: 16, lineHeight: 1.0, fontWeight: 600, letterSpacing: '0.01em' },
  monoCode: { fontSize: 17, lineHeight: 1.5, fontWeight: 500, letterSpacing: '0em' },
  monoMetric: { fontSize: 24, lineHeight: 1.2, fontWeight: 700, letterSpacing: '-0.01em' },
  chapterNumeral: { fontSize: 104, lineHeight: 1.0, fontWeight: 800, letterSpacing: '-0.04em' },
} as const;

/** Spacing & corner radii (generous reference card radii, crisp macOS geometry). */
export const RADII = {
  chart: 6,
  cardSmall: 10,
  tile: 14,
  card: 20,
  showcase: 26,
  captionPill: 10,
  pill: 999,
  /** Approximate macOS app icon squircle corner ratio (~22.37% of icon width). */
  iconSquircleRatio: 0.2237,
} as const;

export const LAYOUT = {
  width: 1920,
  height: 1080,
  safeMarginX: 96,
  safeMarginTop: 64,
  captionBottom: 58,
  /** Safe bottom reserve so hero cards never collide with centered captions. */
  stageBottomReserve: 126,
  screenshotNativeWidth: 870,
  screenshotNativeHeight: 774,
} as const;

/**
 * Calm motion curves & durations (no bouncy cartoon springs).
 * Cubic-bezier values mirror App/UnswapMotion.swift & reference 0.4-0.6s ease-out tempo.
 */
export const MOTION = {
  /** Primary smooth ease-out curve for card entrances and reveals. */
  easeOut: [0.16, 1, 0.3, 1] as readonly [number, number, number, number],
  /** Calm balanced ease-in-out curve for camera pans and cursor glides. */
  easeInOut: [0.42, 0, 0.22, 1] as readonly [number, number, number, number],
  /** Subtle damped spring config for Remotion spring() calls (zero bouncy overshoot). */
  calmSpring: {
    damping: 24,
    stiffness: 170,
    mass: 0.9,
  },
  /** Slightly crisper spring for chapter marker pops and badge arrivals. */
  snappySpring: {
    damping: 26,
    stiffness: 240,
    mass: 0.8,
  },
  /** Standard durations in frames @ 30fps. */
  frames: {
    press: 4,
    quick: 8,
    state: 12,
    reveal: 16,
    sceneEnter: 18,
    cursorGlide: 24,
    ripple: 18,
    chapterPopIn: 10,
    chapterHold: 44,
    chapterFadeOut: 12,
    splineDraw: 26,
  },
} as const;

export const PRODUCT = {
  name: 'Unswap',
  version: 'v0.6.2',
  taglineKo: '지금 쓰고 있는 맥의 메모리 여유 공간을 되찾으세요',
  taglineEn: 'Get your headroom back on the Mac you actually have.',
  platformLabel: 'macOS 15+ · arm64 · MIT · <80MB RAM',
  githubSlug: 'github.com/dldnwls07/unswap',
  cliInstall: 'unswap-cli',
  pluginAdd: 'claude plugin marketplace add dldnwls07/unswap',
  pluginInstall: 'claude plugin install unswap@unswap',
} as const;

/** Public asset paths relative to video/public/. */
export const ASSETS = {
  heroIcon: 'assets/unswap-icon.png',
  iconSmall: 'assets/app-icon-256.png',
  dashboardKo: 'assets/dashboard-ko.png',
  processesKo: 'assets/processes-ko.png',
  cachesKo: 'assets/caches-ko.png',
  memoryKo: 'assets/memory-ko.png',
} as const;
