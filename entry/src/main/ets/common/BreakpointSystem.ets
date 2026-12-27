/**
 * Responsive breakpoint & HarmonyOS multi-device form-factor system for Molly T3.
 * Adapted from Molly Browser / Molly Music and T3 Code Android's AdaptiveWorkspaceLayout:
 * - 'phone'     : Standard narrow bar phones & folded outer screens (< 600vp, narrow aspect)
 * - 'widePhone' : 16:10 wide-straight / Pura X inner portrait (~430-599vp, aspect >= 0.54)
 * - 'foldable'  : Unfolded foldables (Mate X series ~600-839vp) & wide-phone landscape
 * - 'tablet'    : Wide tablets & 2-in-1 HarmonyOS PCs (>= 840vp)
 */

export type BreakpointName = 'sm' | 'md' | 'lg';

export type LayoutFormFactor = 'phone' | 'widePhone' | 'foldable' | 'tablet';

export type FoldStatusName = 'unknown' | 'folded' | 'expanded' | 'halfFolded';

export class BreakpointSystem {
  static readonly RAIL_WIDTH: number = 72;
  static readonly SIDEBAR_WIDTH_FOLDABLE: number = 220;
  static readonly SIDEBAR_WIDTH_TABLET: number = 248;
  static readonly LIST_PANE_WIDTH_TABLET: number = 336;
  static readonly INSPECTOR_WIDTH_TABLET: number = 360;

  static classify(widthVp: number): BreakpointName {
    if (widthVp >= 840) {
      return 'lg';
    }
    if (widthVp >= 600) {
      return 'md';
    }
    return 'sm';
  }

  static classifyFormFactor(widthVp: number, heightVp: number, foldStatus: FoldStatusName): LayoutFormFactor {
    const isVeryShort = heightVp > 0 && heightVp < 360;
    if (widthVp >= 840 && !isVeryShort) {
      return 'tablet';
    }
    if (widthVp >= 600) {
      return 'foldable';
    }
    const aspect = heightVp > 0 ? widthVp / heightVp : 0.46;
    const isExpandedFold = foldStatus === 'expanded' || foldStatus === 'halfFolded';
    if ((widthVp >= 430 && aspect >= 0.54) || (isExpandedFold && widthVp >= 420)) {
      return 'widePhone';
    }
    return 'phone';
  }

  /**
   * True when the device uses the Android/HarmonyOS Navigation Rail or Expanded Sidebar
   * instead of the narrow phone bottom workspace tab bar.
   */
  static usesSideNav(ff: LayoutFormFactor): boolean {
    return ff !== 'phone';
  }

  /**
   * True when Master-Detail split view (Thread/PR/Issue List + Active Detail side-by-side) is active.
   */
  static usesSplitView(widthVp: number, heightVp: number): boolean {
    if (widthVp >= 680 && heightVp >= 420) {
      return true;
    }
    return widthVp >= 620 && widthVp > heightVp;
  }

  /**
   * True when the right-hand Inspector column (Files / Diffs / Git / Terminal / Preview)
   * can be docked inline beside the Thread detail instead of opening as a modal sheet.
   */
  static supportsDockedInspector(widthVp: number): boolean {
    return widthVp >= 1060;
  }

  /**
   * True when the window is wide enough to safely expand the Navigation Rail into a full text Sidebar
   * without starving the detail/chat pane (prevents <240vp squeeze on Pura X widePhone or narrow foldables).
   */
  static canExpandSidebar(ff: LayoutFormFactor, widthVp: number, usesSplit: boolean): boolean {
    if (!BreakpointSystem.usesSideNav(ff)) {
      return false;
    }
    return usesSplit ? widthVp >= 840 : widthVp >= 600;
  }

  /**
   * Single source of truth for the live width of SideWorkspaceRail, shared between
   * SideWorkspaceRail and ThreadComposer.composerPaneWidthVp().
   */
  static activeRailWidth(
    ff: LayoutFormFactor,
    widthVp: number,
    usesSplit: boolean,
    sidebarExpanded: boolean
  ): number {
    if (!BreakpointSystem.usesSideNav(ff)) {
      return 0;
    }
    if (!sidebarExpanded || !BreakpointSystem.canExpandSidebar(ff, widthVp, usesSplit)) {
      return BreakpointSystem.RAIL_WIDTH;
    }
    return ff === 'tablet'
      ? BreakpointSystem.SIDEBAR_WIDTH_TABLET
      : BreakpointSystem.SIDEBAR_WIDTH_FOLDABLE;
  }

  static listPaneWidth(widthVp: number): number {
    if (widthVp >= 1060) {
      return BreakpointSystem.LIST_PANE_WIDTH_TABLET;
    }
    if (widthVp >= 760) {
      return 312;
    }
    return Math.max(256, Math.round(widthVp * 0.39));
  }
}
