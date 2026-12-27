import { AppStorageV2 } from '@kit.ArkUI';
import {
  BreakpointName,
  BreakpointSystem,
  FoldStatusName,
  LayoutFormFactor
} from '../common/BreakpointSystem';

export type SideNavEdge = 'left' | 'right';
export type HoldingHandState = 'unknown' | 'none' | 'left' | 'right' | 'both';

/**
 * Reactive safe-area insets, HarmonyOS foldable state, physical hinge crease geometry,
 * keyboard height, holding-hand ergonomics, and form-factor metrics shared across all pages.
 */
@ObservedV2
export class WindowInsets {
  @Trace statusBarVp: number = 38;
  @Trace navBarVp: number = 24;
  @Trace leftInsetVp: number = 0;
  @Trace rightInsetVp: number = 0;
  @Trace keyboardHeightVp: number = 0;
  @Trace widthVp: number = 390;
  @Trace heightVp: number = 844;
  @Trace breakpoint: BreakpointName = 'sm';
  @Trace foldStatus: FoldStatusName = 'unknown';
  @Trace formFactor: LayoutFormFactor = 'phone';
  @Trace usesSplitView: boolean = false;
  @Trace supportsDockedInspector: boolean = false;

  // Physical fold hinge crease metrics (90-degree half-folded tabletop split)
  @Trace creaseTopVp: number = 0;
  @Trace creaseHeightVp: number = 0;
  @Trace isHorizontalCrease: boolean = false;
  @Trace isHoverTabletop: boolean = false;

  // Smart hand-holding gesture ergonomics
  @Trace sideNavEdge: SideNavEdge = 'left';
  @Trace preferredHandEdge: SideNavEdge = 'right';

  updateHoldingHand(hand: HoldingHandState): void {
    if (hand === 'left') {
      this.sideNavEdge = 'left';
      this.preferredHandEdge = 'left';
    } else if (hand === 'right') {
      this.sideNavEdge = 'right';
      this.preferredHandEdge = 'right';
    }
  }

  toggleSideNavEdge(): SideNavEdge {
    this.sideNavEdge = this.sideNavEdge === 'left' ? 'right' : 'left';
    this.preferredHandEdge = this.sideNavEdge;
    return this.sideNavEdge;
  }

  updateSize(widthVp: number, heightVp: number): void {
    if (widthVp > 0) {
      this.widthVp = widthVp;
      this.breakpoint = BreakpointSystem.classify(widthVp);
    }
    if (heightVp > 0) {
      this.heightVp = heightVp;
    }
    this.recomputeFormFactor();
  }

  updateFoldStatus(status: FoldStatusName): void {
    if (this.foldStatus !== status) {
      this.foldStatus = status;
      this.recomputeFormFactor();
    }
  }

  updateCreaseRegion(topVp: number, heightVp: number, isHorizontal: boolean): void {
    this.creaseTopVp = Math.max(0, topVp);
    this.creaseHeightVp = Math.max(0, heightVp);
    this.isHorizontalCrease = isHorizontal;
    this.recomputeFormFactor();
  }

  updateHorizontalCutouts(leftVp: number, rightVp: number): void {
    this.leftInsetVp = Math.max(0, leftVp);
    this.rightInsetVp = Math.max(0, rightVp);
  }

  updateKeyboardHeight(heightVp: number): void {
    this.keyboardHeightVp = Math.max(0, heightVp);
  }

  private recomputeFormFactor(): void {
    this.formFactor = BreakpointSystem.classifyFormFactor(this.widthVp, this.heightVp, this.foldStatus);
    this.usesSplitView = BreakpointSystem.usesSplitView(this.widthVp, this.heightVp);
    this.supportsDockedInspector = BreakpointSystem.supportsDockedInspector(this.widthVp);
    const hasSpace = this.heightVp >= 480 && this.widthVp >= 420;
    this.isHoverTabletop = this.foldStatus === 'halfFolded' && hasSpace && (this.isHorizontalCrease || this.widthVp >= 560);
  }

  hoverTopPaneHeightVp(): number {
    if (this.isHorizontalCrease && this.creaseTopVp >= 140 && this.creaseTopVp <= this.heightVp - 160) {
      return Math.floor(this.creaseTopVp);
    }
    return Math.round(this.heightVp * 0.46);
  }

  hoverCreaseGapVp(): number {
    if (this.isHorizontalCrease && this.creaseHeightVp >= 12 && this.creaseHeightVp <= this.heightVp * 0.45) {
      return Math.ceil(this.creaseHeightVp) + 4;
    }
    return 44;
  }

  static connect(): WindowInsets {
    const inst = AppStorageV2.connect(WindowInsets, 'molly_t3_window_insets', () => new WindowInsets());
    return inst !== undefined ? inst : new WindowInsets();
  }
}
