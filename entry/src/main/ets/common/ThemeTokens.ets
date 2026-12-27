/**
 * Authentic T3 Code Design System & Liquid-Glass Tokens for HarmonyOS.
 * Matches pingdotgg/t3code's generated-uniwind-default-theme-variables.json verbatim:
 * - Monochrome high-contrast editorial canvas (#FCFCFC light / #0A0A0A dark)
 * - Surgical T3 Electric Blue (#1B4ED8 / #346BF1) accent, with optional Molly Indigo & Jasmine presets
 * - Prominent neutral action pills (#27272A light / #F5F5F5 dark)
 * - Native HarmonyOS Liquid Glass surfaces for floating tabs, sheets, and rails
 */

export type AccentPreset = 't3blue' | 'indigo' | 'jasmine';

export class ThemeTokens {
  // Radii (matched to T3 Code mobile)
  static readonly RADIUS_XS: number = 8;
  static readonly RADIUS_SM: number = 12;
  static readonly RADIUS_MD: number = 16;
  static readonly RADIUS_XL: number = 24;
  static readonly RADIUS_PILL: number = 999;

  // Exact T3 Code Surfaces (from generated-uniwind-default-theme-variables.json)
  static screenBg(isDark: boolean): string {
    return isDark ? '#0A0A0A' : '#FCFCFC';
  }

  static drawerBg(isDark: boolean): string {
    return isDark ? '#000000' : '#FAFAFA';
  }

  static cardBg(isDark: boolean): string {
    return isDark ? '#111111' : '#FFFFFF';
  }

  static groupedCardBg(isDark: boolean): string {
    return isDark ? '#1A1B1B' : '#F4F4F5';
  }

  static threadSelectedBg(isDark: boolean): string {
    return isDark ? '#1A1B1B' : '#FFFFFF';
  }

  static composerSurfaceBg(isDark: boolean): string {
    return isDark ? '#1A1B1B' : '#F4F4F5';
  }

  static userBubbleBg(isDark: boolean): string {
    return isDark ? '#161616' : '#EFEFF1';
  }

  static codeBlockBg(isDark: boolean): string {
    return isDark ? '#111215' : '#F5F6F8';
  }

  static codeHeaderBg(isDark: boolean): string {
    return isDark ? '#191B20' : '#EBEEF3';
  }

  static inlineCodeBg(isDark: boolean): string {
    return isDark ? '#232734' : '#E9EEF6';
  }

  static inlineCodeText(isDark: boolean): string {
    return isDark ? '#DCE7FF' : '#1E293B';
  }

  static quoteBg(isDark: boolean): string {
    return isDark ? '#141518' : '#F5F6F8';
  }

  static quoteBarColor(isDark: boolean): string {
    return isDark ? '#3F434D' : '#C4C9D4';
  }

  static borderColor(isDark: boolean): string {
    return isDark ? '#1E1E20' : '#E4E4E7';
  }

  static borderSubtle(isDark: boolean): string {
    return isDark ? '#161618' : '#ECECEF';
  }

  static separatorColor(isDark: boolean): string {
    return isDark ? '#1B1B1D' : '#EAEAEF';
  }

  // Exact T3 Code Foregrounds
  static textPrimary(isDark: boolean): string {
    return isDark ? '#F5F5F5' : '#27272A';
  }

  static textSecondary(isDark: boolean): string {
    return isDark ? '#838383' : '#6F6F79';
  }

  static textTertiary(isDark: boolean): string {
    return isDark ? '#66666B' : '#8E8E98';
  }

  static placeholderColor(isDark: boolean): string {
    return isDark ? '#6E6E73' : '#8E8E98';
  }

  // Surgical Brand Accent (default: authentic T3 Code Blue #1B4ED8 / #346BF1)
  static accentColor(isDark: boolean, preset: AccentPreset = 't3blue'): string {
    if (preset === 'indigo') {
      return isDark ? '#7C7FF5' : '#4F46E5';
    }
    if (preset === 'jasmine') {
      return isDark ? '#34D399' : '#15803D';
    }
    return isDark ? '#346BF1' : '#1B4ED8';
  }

  static accentText(isDark: boolean, preset: AccentPreset = 't3blue'): string {
    if (preset === 'indigo') {
      return isDark ? '#9B9DF8' : '#4F46E5';
    }
    if (preset === 'jasmine') {
      return isDark ? '#4CE09B' : '#15803D';
    }
    return isDark ? '#4B7CF3' : '#1B4ED8';
  }

  static accentSoftBg(isDark: boolean, preset: AccentPreset = 't3blue'): string {
    if (preset === 'indigo') {
      return isDark ? '#207C7FF5' : '#144F46E5';
    }
    if (preset === 'jasmine') {
      return isDark ? '#1F34D399' : '#1415803D';
    }
    return isDark ? '#20346BF1' : '#121B4ED8';
  }

  static accentBorderColor(isDark: boolean, preset: AccentPreset = 't3blue'): string {
    if (preset === 'indigo') {
      return isDark ? '#487C7FF5' : '#334F46E5';
    }
    if (preset === 'jasmine') {
      return isDark ? '#4534D399' : '#3315803D';
    }
    return isDark ? '#48346BF1' : '#331B4ED8';
  }

  // Neutral active indicator for monochrome tabs & chips (original T3 Code style)
  static navIndicatorBg(isDark: boolean): string {
    return isDark ? '#27282B' : '#E9E9EE';
  }

  static prominentActionBg(isDark: boolean): string {
    return isDark ? '#F5F5F5' : '#27272A';
  }

  static prominentActionFg(isDark: boolean): string {
    return isDark ? '#0A0A0A' : '#FCFCFC';
  }

  // Semantic statuses (matched to T3 Code warning/danger/success tokens)
  static successText(isDark: boolean): string {
    return isDark ? '#4CE09B' : '#15803D';
  }

  static successBg(isDark: boolean): string {
    return isDark ? '#1E2EC27E' : '#1415803D';
  }

  static warningText(isDark: boolean): string {
    return isDark ? '#FFB900' : '#BB4D00';
  }

  static warningBg(isDark: boolean): string {
    return isDark ? '#312108' : '#FCF4E8';
  }

  static warningBorder(isDark: boolean): string {
    return isDark ? '#52FE9A00' : '#52FE9A00';
  }

  static warningSolidBg(isDark: boolean): string {
    return isDark ? '#F59E0B' : '#B45309';
  }

  static warningSolidFg(isDark: boolean): string {
    return isDark ? '#171100' : '#FFFFFF';
  }

  static dangerText(isDark: boolean): string {
    return isDark ? '#FF6467' : '#C10007';
  }

  static dangerBg(isDark: boolean): string {
    return isDark ? '#301214' : '#FCEBEC';
  }

  static purpleText(isDark: boolean): string {
    return isDark ? '#C084FC' : '#7E22CE';
  }

  static purpleBg(isDark: boolean): string {
    return isDark ? '#1FA855F7' : '#149333EA';
  }

  // Distinct teal/cyan-green tint for inline linked-thread references (matches T3 Code desktop)
  static threadLinkColor(isDark: boolean): string {
    return isDark ? '#38B2AC' : '#0F766E';
  }

  // Diff line highlights
  static diffAddBg(isDark: boolean): string {
    return isDark ? '#1C16A34A' : '#1422C55E';
  }

  static diffAddText(isDark: boolean): string {
    return isDark ? '#86EFAC' : '#166534';
  }

  static diffDelBg(isDark: boolean): string {
    return isDark ? '#20DC2626' : '#14EF4444';
  }

  static diffDelText(isDark: boolean): string {
    return isDark ? '#FCA5A5' : '#991B1B';
  }

  static diffHunkBg(isDark: boolean): string {
    return isDark ? '#18346BF1' : '#101B4ED8';
  }

  static diffHunkText(isDark: boolean): string {
    return isDark ? '#93C5FD' : '#1D4ED8';
  }

  // Subtle controls & backdrops
  static surfaceControlBg(isDark: boolean): string {
    return isDark ? '#14FFFFFF' : '#0818181B';
  }

  static modalBackdropColor(isDark: boolean): string {
    return isDark ? '#7A000000' : '#38000000';
  }

  // HarmonyOS Native Liquid Glass Effect Factories (subtle neutral frosted T3 aesthetic)
  static glassSurface(isDark: boolean): BackgroundEffectOptions {
    return {
      radius: 32,
      saturation: isDark ? 1.35 : 1.5,
      brightness: isDark ? 0.92 : 1.03,
      color: isDark ? '#E0111113' : '#EBFCFCFC'
    };
  }

  static glassPill(isDark: boolean): BackgroundEffectOptions {
    return {
      radius: 38,
      saturation: isDark ? 1.45 : 1.6,
      brightness: isDark ? 0.94 : 1.04,
      color: isDark ? '#E81A1B1C' : '#F2FAFAFA'
    };
  }

  static glassSheet(isDark: boolean): BackgroundEffectOptions {
    return {
      radius: 40,
      saturation: isDark ? 1.3 : 1.45,
      brightness: isDark ? 0.90 : 1.02,
      color: isDark ? '#F50E0E10' : '#F7FCFCFC'
    };
  }

  // Translucent Liquid Glass Composer fallback (API 12-25) & native ImmersiveMaterial tint (API 26+)
  static liquidGlassComposer(isDark: boolean, isPlan: boolean): BackgroundEffectOptions {
    let tint = isDark ? '#9E14161B' : '#B5FFFFFF';
    if (isPlan) {
      tint = isDark ? '#A6111F36' : '#C2EBF4FF';
    }
    return {
      radius: 36,
      saturation: isDark ? 1.55 : 1.7,
      brightness: isDark ? 0.96 : 1.04,
      color: tint
    };
  }

  static liquidGlassComposerTint(isDark: boolean, isPlan: boolean): string {
    if (isPlan) {
      return isDark ? '#5812243E' : '#80E6F2FF';
    }
    return isDark ? '#4E17191F' : '#72FFFFFF';
  }

  static liquidGlassRimColor(isDark: boolean, isPlan: boolean, accent: AccentPreset = 't3blue'): string {
    if (isPlan) {
      return ThemeTokens.accentBorderColor(isDark, accent);
    }
    return isDark ? '#30FFFFFF' : '#CCFFFFFF';
  }

  static glassChipBg(isDark: boolean): string {
    return isDark ? '#1DFFFFFF' : '#1109090B';
  }
}
