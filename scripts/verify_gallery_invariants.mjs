#!/usr/bin/env node
/**
 * Gallery Lightbox anti-regression check.
 * Verifies the HarmonyOS ArkUI hit-testing, gesture-arena, and Frame-0 gallery hydration
 * invariants so horizontal swipe image-switching in ImageLightbox never regresses.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const lightboxPath = path.join(root, 'entry/src/main/ets/components/ImageLightbox.ets');
const storePath = path.join(root, 'entry/src/main/ets/store/T3AppStore.ets');

const lightbox = fs.readFileSync(lightboxPath, 'utf8');
const lightboxCodeOnly = lightbox
  .replace(/\/\*[\s\S]*?\*\//g, '')
  .replace(/\/\/[^\n]*/g, '');
const store = fs.readFileSync(storePath, 'utf8');

const failures = [];

function mustMatch(source, label, pattern) {
  if (!pattern.test(source)) {
    failures.push(`MISSING invariant: ${label}`);
  }
}

function mustNotMatch(source, label, pattern) {
  if (pattern.test(source)) {
    failures.push(`FORBIDDEN regression pattern: ${label}`);
  }
}

// 1. No Blank() inside ImageLightbox (Blank swallows touches above Swiper even under HitTestMode.None)
mustNotMatch(lightboxCodeOnly, 'Blank() node inside ImageLightbox.ets', /\bBlank\s*\(/);

// 2. Top and Bottom HUD bars are independently positioned siblings
mustMatch(lightbox, 'Independent top HUD .position({ left: 0, right: 0, top: 0 })', /\.position\(\{\s*left:\s*0,\s*right:\s*0,\s*top:\s*0\s*\}\)/);
mustMatch(lightbox, 'Independent bottom HUD .position({ left: 0, right: 0, bottom: 0 })', /\.position\(\{\s*left:\s*0,\s*right:\s*0,\s*bottom:\s*0\s*\}\)/);

// 3. Tap & Pinch gestures live on .parallelGesture(...)
mustMatch(lightbox, 'Tap & Pinch attached via .parallelGesture(...)', /\.parallelGesture\([\s\S]*?TapGesture[\s\S]*?PinchGesture/);

// 4. One-finger PanGesture is rejected at 1x zoom via onGestureJudgeBegin
mustMatch(lightbox, 'onGestureJudgeBegin rejects custom PAN_GESTURE when !isZoomed()', /\.onGestureJudgeBegin\([\s\S]*?PAN_GESTURE[\s\S]*?!this\.isZoomed\(\)[\s\S]*?GestureJudgeResult\.REJECT/);

// 5. Swiper disables swipe only when zoomed
mustMatch(lightbox, 'Swiper .disableSwipe(this.isZoomed())', /\.disableSwipe\(this\.isZoomed\(\)\)/);

// 6. Async gallery hydration keeps Swiper index synced via @Monitor
mustMatch(lightbox, '@Monitor(\'store.lightboxImages\') syncs swiperController.changeIndex', /@Monitor\('store\.lightboxImages'\)[\s\S]*?swiperController\.changeIndex/);

// 7. Frame-0 synchronous gallery collection in T3AppStore
mustMatch(store, 'openThreadImageGallery collects cached/direct images synchronously on Frame 0', /openThreadImageGallery[\s\S]*?collectThreadGalleryCandidates[\s\S]*?peekCandidateReadyUrl/);

// 8. Global Floating Toast in Index.ets MUST NOT use a full-screen Blank() overlay (swallows composer taps!)
const indexPath = path.join(root, 'entry/src/main/ets/pages/Index.ets');
const indexSrc = fs.readFileSync(indexPath, 'utf8');
const toastSliceIdx = indexSrc.indexOf('this.store.toastMessage.length > 0');
const toastSlice = toastSliceIdx >= 0 ? indexSrc.slice(toastSliceIdx) : '';
mustNotMatch(toastSlice, 'Full-screen Blank() inside Index.ets Floating Toast', /\bBlank\s*\(/);

// 9. Clerk OAuth rotating_token_nonce MUST use GET reload, never POST /v1/client/sign_ins
const cloudClientPath = path.join(root, 'entry/src/main/ets/protocol/T3CloudClient.ets');
const cloudClientSrc = fs.readFileSync(cloudClientPath, 'utf8');
mustNotMatch(
  cloudClientSrc,
  'POST /v1/client/sign_ins with rotating_token_nonce (overwrites client with empty session)',
  /\/v1\/client\/sign_ins\?_is_native=true[\s\S]{0,120}POST[\s\S]{0,120}rotating_token_nonce=/
);

// 10. NewThreadSheet "+ 新建" capsule inside clickable Project row MUST block touch bubbling
const newThreadSheetPath = path.join(root, 'entry/src/main/ets/components/NewThreadSheet.ets');
const newThreadSheetSrc = fs.readFileSync(newThreadSheetPath, 'utf8');
mustMatch(
  newThreadSheetSrc,
  'HitTestMode.Block on nested "+ 新建" pill inside NewThreadSheet Project row',
  /\.hitTestBehavior\(HitTestMode\.Block\)\s*\.onClick\(\(\)\s*=>\s*\{\s*this\.openNewProjectMode\('create'\)/
);

// 11. T3AppStore MUST use dynamic reasoningOptionId + '\\0' modelsByProvAndId key (never '::' or hardcoded id='effort')
mustNotMatch(
  store,
  'Broken "::" separator on modelsByProvAndId.get(...)',
  /modelsByProvAndId\.get\([^)]*::/
);
mustMatch(
  store,
  'Dynamic buildWireReasoningOptions using ModelOption.reasoningOptionId',
  /buildWireReasoningOptions[\s\S]*?meta\.reasoningOptionId/
);

// 12. ModelPickerSheet MUST hide bottom execution policy block while soft keyboard is open so List never collapses
const modelPickerPath = path.join(root, 'entry/src/main/ets/components/ModelPickerSheet.ets');
const modelPickerSrc = fs.readFileSync(modelPickerPath, 'utf8');
mustMatch(
  modelPickerSrc,
  'ModelPickerSheet hides bottom policy block when soft keyboard opens (!this.isKeyboardOpen())',
  /if\s*\(!this\.isKeyboardOpen\(\)\)\s*\{[\s\S]*?RuntimeModePicker\(/
);

// 13. Index.ets modal wrapper Columns MUST NOT set HitTestMode.Block (in ArkUI, Block disables ALL descendant hits!)
mustNotMatch(
  indexSrc,
  'HitTestMode.Block on modal wrapper Column in Index.ets (blocks all buttons/inputs inside sheet!)',
  /(?:T3AccountSheet|ConnectionsSheet|NewThreadSheet|ModelPickerSheet|QueueSheet|DiagnosticsSheet)\([\s\S]{0,420}\.hitTestBehavior\(HitTestMode\.Block\)/
);

// 14. Index.ets compact branch MUST guard inner sideRail with !this.showSplitSideRail() so Settings/Usage never mount double rails on Foldable/Tablet
mustMatch(
  indexSrc,
  'Index.ets guards compact inner SideWorkspaceRail with !this.showSplitSideRail()',
  /BreakpointSystem\.usesSideNav\(this\.insets\.formFactor\)\s*&&\s*!this\.showSplitSideRail\(\)\s*&&\s*this\.insets\.sideNavEdge\s*===\s*'left'/
);

if (failures.length > 0) {
  console.error('Anti-regression check FAILED:');
  for (const f of failures) {
    console.error(`  - ${f}`);
  }
  process.exit(1);
}

console.log('Anti-regression invariants PASSED (14/14 checks).');
