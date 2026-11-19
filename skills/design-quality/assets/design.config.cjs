// Single source of truth for design checks. Copy to the project root and replace every example value
// with the project's real tokens, components, screens, and states (see project-design-contract.md).
module.exports = {
  // 'web' or 'react-native'. Decides which case shape is required below.
  platform: 'web',

  tokens: {
    // Files that define raw design values. Only these may contain literals for protected properties.
    sources: ['src/presentation/theme/**'],
    // Style properties that must come from tokens. '*' matches any suffix (margin* -> marginTop, ...).
    protectedProperties: [
      'color', 'backgroundColor', 'borderColor', 'fontSize', 'fontFamily', 'fontWeight', 'lineHeight',
      'margin*', 'padding*', 'gap', 'rowGap', 'columnGap', 'borderRadius', 'boxShadow', 'shadowColor', 'zIndex',
    ],
    // Literal values that are legitimate without a token.
    allowedLiterals: [0, 'auto', 'transparent', 'inherit', 'currentColor', '100%'],
    // Reject Tailwind-style arbitrary values such as p-[13px] in className strings.
    forbidArbitraryUtilities: true,
  },

  components: {
    // Directory that owns the shared components; it may use the restricted primitives directly.
    library: ['src/presentation/ui/**'],
    // Primitives the rest of the app must not use directly.
    restrictedImports: [
      // { name: 'react-native', importNames: ['Button', 'TouchableOpacity'], message: 'Use @/presentation/ui' },
    ],
  },

  // platform: 'web' -> each case is a URL rendered per viewport x theme.
  web: {
    viewports: { mobile: { width: 375, height: 812 }, desktop: { width: 1280, height: 800 } },
    themes: ['light', 'dark'],
    cases: [
      // { id: 'home-default', url: '/', ready: 'main h1', viewports: ['mobile', 'desktop'], themes: ['light', 'dark'] },
    ],
  },

  // platform: 'react-native' -> each case is a component rendered per state with a project fixture.
  reactNative: {
    cases: [
      // { id: 'primary-button', states: ['default', 'disabled', 'loading'] },
    ],
  },
};
