import { curves } from '@kit.ArkUI';

/**
 * Unified Apple-grade motion language for Molly T3.
 * Every state transition shares one spring physics family and honors system reduceMotion.
 */
export class MotionTokens {
  static readonly DURATION_FAST: number = 220;
  static readonly DURATION_STANDARD: number = 300;

  static snappyCurve(reduceMotion: boolean): ICurve {
    if (reduceMotion) {
      return curves.initCurve(Curve.EaseOut);
    }
    return curves.springMotion(0.30, 0.88);
  }

  static smoothCurve(reduceMotion: boolean): ICurve {
    if (reduceMotion) {
      return curves.initCurve(Curve.EaseOut);
    }
    return curves.springMotion(0.40, 0.92);
  }

  private static buildAnimateParam(reduceMotion: boolean, durationMs: number, curve: ICurve): AnimateParam {
    if (reduceMotion) {
      return { duration: Math.min(durationMs, 110), curve: curve };
    }
    if (durationMs > 0) {
      return { duration: durationMs, curve: curve };
    }
    return { curve: curve };
  }

  static animate(reduceMotion: boolean, durationMs: number, curve: ICurve, fn: () => void): void {
    animateTo(MotionTokens.buildAnimateParam(reduceMotion, durationMs, curve), fn);
  }

  static animateSnappy(reduceMotion: boolean, fn: () => void): void {
    const duration = reduceMotion ? MotionTokens.DURATION_FAST : 0;
    animateTo(MotionTokens.buildAnimateParam(reduceMotion, duration, MotionTokens.snappyCurve(reduceMotion)), fn);
  }

  static animateSmooth(reduceMotion: boolean, fn: () => void): void {
    const duration = reduceMotion ? MotionTokens.DURATION_STANDARD : 0;
    animateTo(MotionTokens.buildAnimateParam(reduceMotion, duration, MotionTokens.smoothCurve(reduceMotion)), fn);
  }
}
