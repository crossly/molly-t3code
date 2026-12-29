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
mustMatch(lightboxCodeOnly, 'Independent top HUD .position({ left: 0, top: 0 })', /\.position\(\{\s*left:\s*0,\s*(?:right:\s*0,\s*)?top:\s*0\s*\}\)/);
mustMatch(lightboxCodeOnly, 'Independent bottom HUD .position({ left: 0, bottom: 0 })', /\.position\(\{\s*left:\s*0,\s*(?:right:\s*0,\s*)?bottom:\s*0\s*\}\)/);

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

// 8. App feedback Toast uses HarmonyOS native PromptAction.showToast (comment-stripped; no custom toast overlay or Blank() inside In-App Banner)
const indexPath = path.join(root, 'entry/src/main/ets/pages/Index.ets');
const indexSrc = fs.readFileSync(indexPath, 'utf8');
const indexCodeOnly = indexSrc.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
const storeCodeOnly = store.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
mustMatch(
  indexCodeOnly,
  'Index.ets delegates showToast to native UIContext.getPromptAction().showToast',
  /getUIContext\(\)\.getPromptAction\(\)\.showToast\(/
);
mustNotMatch(indexCodeOnly, 'Legacy custom toastMessage overlay in Index.ets', /\btoastMessage\b/);
mustNotMatch(storeCodeOnly, 'Legacy custom toast state in T3AppStore.ets', /\b(?:toastMessage|toastIsError|toastTimer)\b/);
const notifySliceIdx = indexCodeOnly.indexOf('this.store.inAppNotifyVisible');
const notifySlice = notifySliceIdx >= 0 ? indexCodeOnly.slice(notifySliceIdx) : '';
mustNotMatch(notifySlice, 'Full-screen Blank() inside Index.ets In-App Notification Banner', /\bBlank\s*\(/);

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
const modalNames = [
  'InspectorPanel',
  'T3AccountSheet',
  'ConnectionsSheet',
  'NewThreadSheet',
  'ModelPickerSheet',
  'QueueSheet',
  'DiagnosticsSheet',
  'SubagentsSheet',
  'PrivacyDialog'
];
for (const name of modalNames) {
  const idx = indexCodeOnly.indexOf(`${name}(`);
  if (idx >= 0) {
    // Inspect the modal block up to the next top-level sibling `if (this.store.` or `build()` end
    const tail = indexCodeOnly.slice(idx);
    const nextIf = tail.search(/\n\s*if\s*\(this\.store\./);
    const block = nextIf > 0 ? tail.slice(0, nextIf) : tail.slice(0, 1200);
    if (/\.hitTestBehavior\(\s*HitTestMode\.Block\s*\)/.test(block)) {
      failures.push(`Forbidden HitTestMode.Block inside ${name} modal wrapper in Index.ets`);
    }
  }
}

// 14. Index.ets workspaceStage() compact branch MUST guard BOTH left & right sideRail() mounts with !this.showSplitSideRail()
const stageStart = indexCodeOnly.indexOf('private workspaceStage()');
const stageEnd = indexCodeOnly.indexOf('private sideRail()', stageStart);
if (stageStart < 0 || stageEnd <= stageStart) {
  failures.push('Could not locate workspaceStage() body in Index.ets');
} else {
  const stageBody = indexCodeOnly.slice(stageStart, stageEnd);
  const railCalls = (stageBody.match(/this\.sideRail\(\)/g) || []).length;
  const guardCalls = (stageBody.match(/!this\.showSplitSideRail\(\)/g) || []).length;
  if (railCalls !== 2 || guardCalls !== 2) {
    failures.push(`Expected 2 guarded sideRail() mounts in workspaceStage() (left & right), found railCalls=${railCalls}, guards=${guardCalls}`);
  }
  mustMatch(
    stageBody,
    'Index.ets workspaceStage() guards left-hand SideWorkspaceRail with !this.showSplitSideRail()',
    /if\s*\([^\n]*!this\.showSplitSideRail\(\)[^\n]*===\s*'left'[^\n]*\)\s*\{\s*this\.sideRail\(\)/
  );
  mustMatch(
    stageBody,
    'Index.ets workspaceStage() guards right-hand SideWorkspaceRail with !this.showSplitSideRail()',
    /if\s*\([^\n]*!this\.showSplitSideRail\(\)[^\n]*!==\s*'left'[^\n]*\)\s*\{\s*this\.sideRail\(\)/
  );
}

// 15. NEVER pair left+right (or start+end) in ArkUI .position({ ... }) — Edges does NOT shrink width like CSS and overflows right edge!
const etsRoot = path.join(root, 'entry/src/main/ets');
const walkEts = (dir) => {
  const out = [];
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, ent.name);
    if (ent.isDirectory()) out.push(...walkEts(full));
    else if (ent.name.endsWith('.ets')) out.push(full);
  }
  return out;
};
for (const file of walkEts(etsRoot)) {
  const code = fs.readFileSync(file, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
  if (/\.position\(\s*\{[^}]*(?:\bleft\s*:[^}]*\bright\s*:|\bright\s*:[^}]*\bleft\s*:|\bstart\s*:[^}]*\bend\s*:|\bend\s*:[^}]*\bstart\s*:)/.test(code)) {
    failures.push(`ArkUI .position({ left/start + right/end }) dual-edge overflow risk in ${path.relative(root, file)}`);
  }
}

// 16. Composer Send button & T3AppStore.sendMessage MUST enforce rapid-tap dedup and dual-slot native TextArea reset
const composerPath = path.join(root, 'entry/src/main/ets/components/ThreadComposer.ets');
const composerCodeOnly = fs.readFileSync(composerPath, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
mustMatch(
  composerCodeOnly,
  'ThreadComposer enforces rapid-tap send cooldown + dual TextAreaController epoch reset',
  /lastSendClickMs[\s\S]*?stopEditing\(\)[\s\S]*?composerEpoch\+\+/
);
mustMatch(
  composerCodeOnly,
  'ThreadComposer enforces dual-slot TextArea epoch isolation & sendBusyLock guard',
  /this\.sendBusyLock\s*\|\|\s*slot\s*!==\s*\(this\.composerEpoch\s*%\s*2\)/
);
const sendStart = storeCodeOnly.indexOf('sendMessage(');
const sendEnd = storeCodeOnly.indexOf('private rollbackFailedSend(', sendStart);
if (sendStart < 0 || sendEnd <= sendStart) {
  failures.push('Could not locate sendMessage() body in T3AppStore.ets');
} else {
  const sendBody = storeCodeOnly.slice(sendStart, sendEnd);
  mustMatch(
    sendBody,
    'T3AppStore.sendMessage enforces identical-payload duplicate guard (lastSendFingerprint)',
    /\blastSendFingerprint\b/
  );
}

// 17. WebSocket & thread stream sync MUST propagate Exit frames, guard handshake timeouts/mutex, respect global sequence, and preserve old-snapshot protection
const rpcClientPath = path.join(root, 'entry/src/main/ets/protocol/T3RpcClient.ets');
const rpcClientCodeOnly = fs.readFileSync(rpcClientPath, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
mustMatch(
  rpcClientCodeOnly,
  'T3RpcClient propagates active stream Exit via onStreamExit',
  /wasActiveStream\s*&&\s*this\.callbacks\.onStreamExit/
);
mustMatch(
  rpcClientCodeOnly,
  'T3RpcClient enforces WS handshake timeout watchdog (connectWatchdogTimer)',
  /connectWatchdogTimer[\s\S]*?connect_timeout/
);
mustMatch(
  rpcClientCodeOnly,
  'T3RpcClient guards concurrent handshakes with connecting mutex in verifyAliveOrReconnect()',
  /verifyAliveOrReconnect\(\)[\s\S]*?if\s*\(this\.connecting\s*&&/
);
mustMatch(
  storeCodeOnly,
  'T3AppStore wires onStreamExit -> handleRemoteStreamExit',
  /onStreamExit:[\s\S]*?handleRemoteStreamExit\(/
);
mustMatch(
  storeCodeOnly,
  'T3AppStore reconciles stale active timeline against shell status & stream Exit',
  /handleRemoteStreamExit[\s\S]*?reconcileSelectedThreadIfStale|reconcileSelectedThreadIfStale[\s\S]*?handleRemoteStreamExit/
);
mustNotMatch(
  storeCodeOnly,
  'Global Protocol v2 sequence MUST NEVER be treated as per-thread +1 contiguous (seq > curSeq + 1)',
  /\bseq\s*>\s*curSeq\s*\+\s*1\b/
);
const snapStart = storeCodeOnly.indexOf('private applyThreadSnapshot(');
const snapDupIdx = storeCodeOnly.indexOf('incomingSeq === prevSeq', snapStart);
if (snapStart < 0 || snapDupIdx <= snapStart) {
  failures.push('Could not locate applyThreadSnapshot() stale-snapshot guard in T3AppStore.ets');
} else {
  const staleGuardSlice = storeCodeOnly.slice(snapStart, snapDupIdx);
  mustNotMatch(
    staleGuardSlice,
    'applyThreadSnapshot incomingSeq < prevSeq guard MUST NOT bypass via !forceApply',
    /!forceApply[\s\S]*?incomingSeq\s*<\s*prevSeq/
  );
}

// 18. Strict CalVer (https://calver.org/) & cross-file version consistency across AppScope/app.json5,
//     entry/oh-package.json5, entry/src/main/ets/common/AppVersion.ets, SettingsView.ets, T3AppStore.ets & CHANGELOG.md
const appJson5 = fs.readFileSync(path.join(root, 'AppScope/app.json5'), 'utf8');
const verMatch = appJson5.match(/"versionName"\s*:\s*"([^"]+)"/);
const codeMatch = appJson5.match(/"versionCode"\s*:\s*(\d+)/);
if (!verMatch || !codeMatch) {
  failures.push('Could not parse versionName / versionCode from AppScope/app.json5');
} else {
  const ver = verMatch[1];
  const vcode = Number(codeMatch[1]);
  const calverParts = /^(\d{4})\.(\d{2})\.(\d{2})\.(\d+)$/.exec(ver);
  if (!calverParts) {
    failures.push(`AppScope/app.json5 versionName "${ver}" MUST follow CalVer YYYY.0M.0D.MICRO (https://calver.org/)`);
  } else {
    const [, yyyy, mm, dd, micro] = calverParts;
    const expectedOhpmVer = `${yyyy}.${Number(mm)}.${Number(dd)}`;
    const expectedMinCode = Number(`${yyyy.slice(-2)}${mm}${dd}${String(Number(micro)).padStart(2, '0')}`);
    if (vcode < expectedMinCode || vcode > 2147483647) {
      failures.push(`AppScope/app.json5 versionCode (${vcode}) MUST follow monotonic YYMMDDNN >= ${expectedMinCode}`);
    }
    const entryPkg = fs.readFileSync(path.join(root, 'entry/oh-package.json5'), 'utf8');
    const appVersionEts = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/AppVersion.ets'), 'utf8');
    const settingsView = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/SettingsView.ets'), 'utf8');
    const changelog = fs.readFileSync(path.join(root, 'CHANGELOG.md'), 'utf8');
    if (!new RegExp(`"version"\\s*:\\s*"${expectedOhpmVer.replace(/\./g, '\\.')}"`).test(entryPkg)) {
      failures.push(`Version mismatch: entry/oh-package.json5 MUST be ohpm-compatible CalVer "${expectedOhpmVer}"`);
    }
    if (!appVersionEts.includes(`APP_VERSION_NAME: string = '${ver}'`)) {
      failures.push(`Version mismatch: AppVersion.ets APP_VERSION_NAME does not match "${ver}"`);
    }
    if (!appVersionEts.includes(`APP_VERSION_CODE: number = ${vcode}`)) {
      failures.push(`Version mismatch: AppVersion.ets APP_VERSION_CODE does not match ${vcode}`);
    }
    if (!settingsView.includes('APP_VERSION_NAME')) {
      failures.push('SettingsView.ets MUST reference APP_VERSION_NAME from AppVersion.ets (no hardcoded version)');
    }
    if (!store.includes('APP_VERSION_NAME')) {
      failures.push('T3AppStore.ets diagnostics header MUST reference APP_VERSION_NAME from AppVersion.ets');
    }
    if (!changelog.includes(`## v${ver}`)) {
      failures.push(`Version mismatch: CHANGELOG.md missing ## v${ver}`);
    }
  }
}

// 19. Overseas AppGallery Compliance: Zero MICROPHONE permission & zero VoiceInputManager residue
const moduleJson5 = fs.readFileSync(path.join(root, 'entry/src/main/module.json5'), 'utf8');
mustNotMatch(moduleJson5, 'ohos.permission.MICROPHONE in module.json5', /ohos\.permission\.MICROPHONE/);
if (fs.existsSync(path.join(root, 'entry/src/main/ets/protocol/VoiceInputManager.ets'))) {
  failures.push('FORBIDDEN legacy file: VoiceInputManager.ets must remain removed');
}
mustNotMatch(composerCodeOnly, 'VoiceInputManager reference in ThreadComposer.ets', /\bVoiceInputManager\b/);

// 20. Overseas AppGallery Compliance: No spoofed Android Chrome UA or MixedMode.Compatible in T3AccountSheet; Account Deletion present
const accountSheetSrc = fs.readFileSync(path.join(root, 'entry/src/main/ets/components/T3AccountSheet.ets'), 'utf8');
const accountSheetCodeOnly = accountSheetSrc.replace(/\/\*[\s\S]*?\*\//g, '').replace(/\/\/.*$/gm, '');
mustNotMatch(accountSheetCodeOnly, 'Spoofed MOBILE_CHROME_UA in T3AccountSheet.ets', /MOBILE_CHROME_UA|setCustomUserAgent/);
mustNotMatch(accountSheetCodeOnly, 'MixedMode.Compatible in T3AccountSheet.ets', /MixedMode\.Compatible/);
mustMatch(accountSheetCodeOnly, 'In-app Delete T3 Account action in T3AccountSheet.ets', /deleteCloudAccount\(/);
mustMatch(cloudClientSrc, 'Clerk DELETE /v1/me account deletion in T3CloudClient.ets', /\/v1\/me\?_is_native=true/);

// 21. Overseas AppGallery Compliance: 1024x1024 PNG layered icons & English-first GDPR privacy pages
const bgPngPath = path.join(root, 'AppScope/resources/base/media/background.png');
const fgPngPath = path.join(root, 'AppScope/resources/base/media/foreground.png');
for (const iconPath of [bgPngPath, fgPngPath]) {
  if (!fs.existsSync(iconPath)) {
    failures.push(`MISSING 1024x1024 PNG icon: ${path.relative(root, iconPath)}`);
  } else {
    const buf = fs.readFileSync(iconPath);
    const isPng = buf.length > 24 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
    const width = isPng ? buf.readUInt32BE(16) : 0;
    const height = isPng ? buf.readUInt32BE(20) : 0;
    if (!isPng || width !== 1024 || height !== 1024) {
      failures.push(`Icon ${path.relative(root, iconPath)} MUST be 1024x1024 PNG (got ${width}x${height})`);
    }
  }
}
const enPrivacyPath = path.join(root, 'docs/privacy-policy-en.html');
if (!fs.existsSync(enPrivacyPath)) {
  failures.push('MISSING standalone English GDPR privacy policy: docs/privacy-policy-en.html');
} else {
  const enPrivacy = fs.readFileSync(enPrivacyPath, 'utf8');
  mustMatch(enPrivacy, 'docs/privacy-policy-en.html declares <html lang="en">', /<html\s+lang="en"/);
  mustNotMatch(enPrivacy, 'MICROPHONE claim in docs/privacy-policy-en.html', /\bMICROPHONE\b/);
}

// 22. Overseas AppGallery Compliance: Zero hardcoded Chinese leaks & English fallback in I18n
const i18nSrc = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/I18n.ets'), 'utf8');
mustMatch(i18nSrc, 'I18n defaults currentLang to en', /currentLang:\s*AppLanguage\s*=\s*'en'/);
const workflowsSrc = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/WorkflowsUsageView.ets'), 'utf8');
mustNotMatch(workflowsSrc, 'Hardcoded "${this.row.records} 次" in WorkflowsUsageView.ets', /\$\{this\.row\.records\}\s*次`[\s\n]*:/);
const obfuscationRules = fs.readFileSync(path.join(root, 'entry/obfuscation-rules.txt'), 'utf8');
mustNotMatch(obfuscationRules, 'Unsafe -enable-property-obfuscation in entry/obfuscation-rules.txt', /^-enable-property-obfuscation\b/m);

if (failures.length > 0) {
  console.error('Anti-regression check FAILED:');
  for (const f of failures) {
    console.error(`  - ${f}`);
  }
  process.exit(1);
}

console.log('Anti-regression invariants PASSED (22/22 checks, comment-stripped, dual-edge & overseas AppGallery verified).');
