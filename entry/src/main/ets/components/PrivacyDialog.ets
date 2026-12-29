import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

export const PRIVACY_POLICY_VERSION = '1.1.0';
export const PRIVACY_UPDATED_DATE = '2026-12-29';
export const PRIVACY_DEVELOPER_NAME = 'Molly Studio (Ricky)';
export const PRIVACY_CONTACT_EMAIL = 'pub2free@gmail.com';
export const PRIVACY_BUNDLE_NAME = 'dev.mollystudio.t3code';
export const PRIVACY_POLICY_URL_EN = 'https://crossly.github.io/molly-t3code/privacy-policy-en.html';
export const PRIVACY_POLICY_URL_ZH = 'https://crossly.github.io/molly-t3code/privacy-policy.html';

/**
 * HarmonyOS AppGallery (Global / EU GDPR / CCPA) Compliant Privacy Policy Dialog for Molly T3Code:
 * - First-launch consent gate (blocks all network/LAN/sensor/background initialization until agreed)
 * - Offline-complete bilingual privacy statement & permission matrix + live HTTPS policy link
 * - Zero dangerous runtime permissions (no microphone, camera, contacts, or location)
 * - Accessible anytime from Settings with 2-step consent withdrawal
 */
@ComponentV2
export struct PrivacyDialog {
  @Param store: T3AppStore = T3AppStore.instance();
  @Param insets: WindowInsets = WindowInsets.connect();
  @Param isFirstLaunch: boolean = true;

  @Local showFullList: boolean = false;
  @Local confirmingWithdraw: boolean = false;

  aboutToAppear(): void {
    this.showFullList = false;
    this.confirmingWithdraw = false;
  }

  private scrollMaxHeightVp(): number {
    if (this.insets.heightVp > 0) {
      return Math.max(180, Math.min(360, Math.round(this.insets.heightVp * 0.48)));
    }
    return 300;
  }

  private openOnlinePrivacyPolicy(): void {
    this.store.openExternalUrl(I18n.language() === 'zh' ? PRIVACY_POLICY_URL_ZH : PRIVACY_POLICY_URL_EN);
  }

  @Builder
  private policyBullet(title: string, body: string) {
    Column({ space: 3 }) {
      Text(title)
        .fontSize(13)
        .fontWeight(600)
        .fontColor(ThemeTokens.textPrimary(this.store.isDark))
      Text(body)
        .fontSize(12)
        .lineHeight(18)
        .fontColor(ThemeTokens.textSecondary(this.store.isDark))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Backdrop (non-dismissible on first-launch consent gate)
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(ThemeTokens.modalBackdropColor(this.store.isDark))
        .onClick(() => {
          if (!this.isFirstLaunch) {
            this.confirmingWithdraw = false;
            this.store.showPrivacyDialog = false;
          }
        })

      Column({ space: 14 }) {
        // Brand Header (reuses authentic Molly T3Code 1024px layered icon)
        Row({ space: 12 }) {
          Stack() {
            Image($r('app.media.background'))
              .width(44)
              .height(44)
              .objectFit(ImageFit.Cover)
            Image($r('app.media.foreground'))
              .width(44)
              .height(44)
              .objectFit(ImageFit.Cover)
          }
          .width(44)
          .height(44)
          .borderRadius(12)
          .clip(true)
          .border({ width: 0.6, color: ThemeTokens.borderColor(this.store.isDark) })

          Column({ space: 2 }) {
            Text(I18n.text('茉莉 T3Code 隐私声明', 'Molly T3Code Privacy Policy'))
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(
              I18n.text(
                `本地优先 · 零追踪 SDK · v${PRIVACY_POLICY_VERSION}`,
                `Local-first · Zero Tracking SDKs · v${PRIVACY_POLICY_VERSION}`
              )
            )
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (!this.isFirstLaunch) {
            Row() {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(13.5)
                .fontColor([ThemeTokens.textSecondary(this.store.isDark)])
            }
            .width(30)
            .height(30)
            .borderRadius(99)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .onClick(() => {
              this.confirmingWithdraw = false;
              this.store.showPrivacyDialog = false;
            })
          }
        }
        .width('100%')

        // Scrollable Policy Core Summary & Expandable Offline Complete Matrix
        Scroll() {
          Column({ space: 11 }) {
            Text(
              I18n.text(
                `欢迎使用茉莉 T3Code（Molly T3Code · ${PRIVACY_BUNDLE_NAME}）。数据控制者 / 开发者：${PRIVACY_DEVELOPER_NAME}（联系邮箱：${PRIVACY_CONTACT_EMAIL}）。生效与更新日期：${PRIVACY_UPDATED_DATE}。请阅读以下隐私保护说明：`,
                `Welcome to Molly T3Code (${PRIVACY_BUNDLE_NAME}). Data Controller / Developer: ${PRIVACY_DEVELOPER_NAME} (Contact: ${PRIVACY_CONTACT_EMAIL}). Effective & Updated: ${PRIVACY_UPDATED_DATE}. Please review how we protect your privacy:`
              )
            )
              .fontSize(12.5)
              .lineHeight(18.5)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .width('100%')

            this.policyBullet(
              I18n.text('1. 本地优先与直连架构', '1. Local-First Direct Architecture'),
              I18n.text(
                '对话内容、代码改动与命令输出均直接与您自行连接的 T3 Code 主机通信，本应用不设独立云端内容数据库；应用设置、配对凭证、离线缓存与诊断日志均仅保存在本机鸿蒙应用私有沙盒中，直到您删除主机、清除数据或卸载应用。',
                'Messages, diffs, and terminal output communicate directly with your own T3 Code hosts. We operate no developer content database; settings, pairing credentials, offline caches, and diagnostics stay strictly inside your device sandbox until you remove hosts, clear data, or uninstall the app.'
              )
            )

            this.policyBullet(
              I18n.text('2. 同意前零联网与零追踪 SDK', '2. Zero Network Activity Before Consent & Zero Tracking'),
              I18n.text(
                '在您同意本声明前，应用不会发起任何网络扫描、主机连接或传感器监听；未集成任何第三方广告、统计分析、行为追踪或崩溃上报 SDK。',
                'Before you agree, the app initializes zero network connections, LAN scans, or motion sensors. Zero advertising, analytics, telemetry, or crash-reporting SDKs are integrated.'
              )
            )

            this.policyBullet(
              I18n.text('3. 可选的 T3 账号、跨境传输与账号注销', '3. Optional T3 Account, Transfers & Account Deletion'),
              I18n.text(
                '您可完全不登录账号，通过局域网或 Tailscale 直连使用。仅在您主动登录 T3 账号时（基于您对契约履行/明确同意的合法性基础），才会访问位于美国/境外的身份认证与中继服务（clerk.t3.codes、relay.t3.codes、app.t3.codes）及您选择的 Google / Apple / GitHub / Microsoft 系统浏览器授权页，并在本机生成 RFC 9449 DPoP 密钥对。退出登录仅清除本机令牌；如需永久删除账号，可在「T3 账号 → 注销并永久删除账号」中一键完成。',
                'No account is required for LAN or Tailscale use. Only if you choose to sign in (lawful basis: contract / explicit consent) will the app contact US/international services (clerk.t3.codes, relay.t3.codes, app.t3.codes) and your chosen Google, Apple, GitHub, or Microsoft OAuth provider in the system browser, generating a local RFC 9449 DPoP keypair. Sign Out clears local tokens; you can permanently erase your T3 Account anytime in T3 Account -> Delete T3 Account.'
              )
            )

            this.policyBullet(
              I18n.text('4. 极简权限与按需能力', '4. Minimal Permissions & On-Demand Capabilities'),
              I18n.text(
                '• 零敏感运行时权限：不申请麦克风、相机、定位、通讯录或存储读写权限。\n• 图片与文件：通过鸿蒙零权限系统选择器按需读取您明确勾选的附件并发送至您的主机。\n• 通知与按需后台保活（KEEP_BACKGROUND_RUNNING）：仅在您主动开启且存在运行中任务或克隆时生效，任务空闲即自动释放。',
                '• Zero dangerous runtime permissions: We never request Microphone, Camera, Location, Contacts, or Storage permissions.\n• Photos & Files: Uses HarmonyOS zero-permission system pickers to read only items you explicitly select.\n• Notifications & On-Demand Background Keep-Alive (KEEP_BACKGROUND_RUNNING): Activates only when enabled by you AND active tasks/clones are running; releases automatically when idle.'
              )
            )

            this.policyBullet(
              I18n.text('5. 端侧智感握持单手适配', '5. On-Device Holding-Hand Adaptation'),
              I18n.text(
                '若您开启单手智感适配（DETECT_GESTURE），握持状态仅在本机端侧实时计算以调整按钮与侧栏方向，绝不记录或上传任何传感器数据。',
                'When one-handed adaptation (DETECT_GESTURE) is enabled, holding-hand status is processed strictly on-device to adjust button alignment and is never logged or transmitted.'
              )
            )

            this.policyBullet(
              I18n.text('6. 您的权利（GDPR / CCPA）与撤回同意', '6. Your Rights (GDPR / CCPA) & Withdrawing Consent'),
              I18n.text(
                `您享有访问、更正、删除、限制处理、数据可携带、撤回同意及向当地数据保护监管机构（DPA）投诉的权利。您可随时在「设置 → 隐私声明与权限说明」中查看条款、撤回同意，或在「T3 账号」中永久注销账号。联系邮箱：${PRIVACY_CONTACT_EMAIL}。`,
                `Under GDPR and applicable laws, you have the right to access, rectify, erase, restrict processing, data portability, withdraw consent, and lodge a complaint with a supervisory authority (DPA). Review this policy or withdraw consent anytime in Settings -> Privacy Policy & Permissions, or contact ${PRIVACY_CONTACT_EMAIL}.`
              )
            )

            // Clickable Online HTTPS Privacy Policy Link (accessible even before first-launch consent!)
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.link'))
                .fontSize(13.5)
                .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
              Text(I18n.text('在浏览器中查看完整在线隐私政策 (HTTPS)', 'Read Full Online Privacy Policy (HTTPS)'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12)
                .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(12)
            .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
            .border({ width: 0.6, color: ThemeTokens.borderSubtle(this.store.isDark) })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.openOnlinePrivacyPolicy();
            })

            // Expandable Offline Full Permission & Compliance Sheet
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.doc_text'))
                .fontSize(13.5)
                .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
              Text(
                this.showFullList
                  ? I18n.text('收起完整权限与合规清单', 'Hide Complete Permissions & Details')
                  : I18n.text('查看完整权限与数据处理清单（离线可读）', 'View Complete Permissions & Data Matrix (Offline)')
              )
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.accentText(this.store.isDark, this.store.settings.accent))
                .layoutWeight(1)
              SymbolGlyph(this.showFullList ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(12)
                .fontColor([ThemeTokens.accentText(this.store.isDark, this.store.settings.accent)])
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(12)
            .backgroundColor(ThemeTokens.accentSoftBg(this.store.isDark, this.store.settings.accent))
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                this.showFullList = !this.showFullList;
              });
            })

            if (this.showFullList) {
              Column({ space: 6 }) {
                Text(
                  I18n.text(
                    '声明权限完整清单（对应 module.json5，零危险运行时权限）：\n' +
                    '• ohos.permission.INTERNET / GET_NETWORK_INFO：连接您配置的主机、检测网络切换与局域网发现。\n' +
                    '• ohos.permission.KEEP_BACKGROUND_RUNNING：可选按需后台数据传输保活，仅在设置开启且有运行中任务/克隆时启用。\n' +
                    '• ohos.permission.DETECT_GESTURE：可选端侧左右手握持感知，不上传数据。\n' +
                    '• 第三方服务与跨境传输：仅在您主动启用 T3 账号或云端中继时涉及 Clerk（clerk.t3.codes）、T3 Connect（relay.t3.codes / app.t3.codes）及您主动选择的第三方登录提供商（Google / Apple / GitHub / Microsoft，位于 EEA 以外地区）。\n' +
                    '• 保留期限与删除：本地数据保留至您主动删除或卸载；云端账号可随时在应用内「注销并永久删除账号」彻底抹除。\n' +
                    '• 未成年人保护：本应用面向开发者效率工具场景，不面向 16 岁以下儿童，也不主动收集未成年人个人信息。',
                    'Declared Permissions Matrix (matching module.json5; zero dangerous runtime permissions):\n' +
                    '• INTERNET / GET_NETWORK_INFO: Connect to your configured hosts, monitor network transitions, and discover LAN hosts.\n' +
                    '• KEEP_BACKGROUND_RUNNING: Optional on-demand background data-transfer keep-alive; activates only when enabled in Settings AND tasks/clones are running.\n' +
                    '• DETECT_GESTURE: Optional on-device holding-hand awareness; never transmitted.\n' +
                    '• Third-Party Services & International Transfers: Clerk (clerk.t3.codes), T3 Connect relay (relay.t3.codes / app.t3.codes), and your chosen OAuth provider (Google, Apple, GitHub, Microsoft — located in the US / outside the EEA) are contacted only if you choose to sign in.\n' +
                    '• Retention & Erasure: Local sandbox data stays until you remove hosts, clear data, or uninstall. Delete your cloud account anytime in-app via T3 Account -> Delete T3 Account.\n' +
                    '• Children’s Privacy: This developer tool is not directed to children under 16 and does not knowingly collect children’s personal data.'
                  )
                )
                  .fontSize(11.5)
                  .lineHeight(17.5)
                  .fontColor(ThemeTokens.textSecondary(this.store.isDark))
                  .width('100%')
              }
              .width('100%')
              .padding(11)
              .borderRadius(12)
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .border({ width: 0.5, color: ThemeTokens.borderSubtle(this.store.isDark) })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .constraintSize({ maxHeight: this.scrollMaxHeightVp() })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        .scrollBar(BarState.Off)

        // Action Buttons
        if (this.isFirstLaunch) {
          Row({ space: 10 }) {
            Button(I18n.text('不同意并退出', 'Decline & Exit'))
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .backgroundColor(ThemeTokens.groupedCardBg(this.store.isDark))
              .borderRadius(13)
              .onClick(() => {
                this.store.declinePrivacyPolicy();
              })

            Button(I18n.text('同意并继续', 'Agree & Continue'))
              .layoutWeight(1)
              .height(42)
              .fontSize(14)
              .fontWeight(600)
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .borderRadius(13)
              .onClick(() => {
                this.store.acceptPrivacyPolicy();
              })
          }
          .width('100%')
          .padding({ top: 2 })
        } else if (this.confirmingWithdraw) {
          Column({ space: 9 }) {
            Text(
              I18n.text(
                '确认撤回隐私声明同意？撤回后将立即断开当前主机连接、中止局域网扫描、停止后台保活与传感器监听，并返回首次授权确认界面。',
                'Withdraw privacy consent? Active host connections, LAN scans, background keep-alive, and sensors will stop immediately and return to the consent prompt.'
              )
            )
              .fontSize(12)
              .lineHeight(17.5)
              .fontColor(ThemeTokens.dangerText(this.store.isDark))
              .width('100%')

            Row({ space: 10 }) {
              Button(I18n.text('取消', 'Cancel'))
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(ThemeTokens.textPrimary(this.store.isDark))
                .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
                .borderRadius(12)
                .onClick(() => {
                  MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                    this.confirmingWithdraw = false;
                  });
                })

              Button(I18n.text('确认撤回', 'Confirm Withdraw'))
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .fontWeight(600)
                .fontColor('#FFFFFF')
                .backgroundColor(ThemeTokens.dangerText(this.store.isDark))
                .borderRadius(12)
                .onClick(() => {
                  this.confirmingWithdraw = false;
                  this.store.withdrawPrivacyConsent();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(14)
          .backgroundColor(ThemeTokens.dangerBg(this.store.isDark))
          .border({ width: 0.7, color: ThemeTokens.dangerText(this.store.isDark) })
        } else {
          Column({ space: 6 }) {
            Button(I18n.text('我知道了', 'Got It'))
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontWeight(600)
              .fontColor(ThemeTokens.prominentActionFg(this.store.isDark))
              .backgroundColor(ThemeTokens.prominentActionBg(this.store.isDark))
              .borderRadius(13)
              .onClick(() => {
                this.store.showPrivacyDialog = false;
              })

            Button(I18n.text('撤回隐私声明同意', 'Withdraw Privacy Consent'))
              .width('100%')
              .height(34)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeTokens.dangerText(this.store.isDark))
              .backgroundColor(Color.Transparent)
              .borderRadius(12)
              .onClick(() => {
                MotionTokens.animateSnappy(this.store.settings.reduceMotion, () => {
                  this.confirmingWithdraw = true;
                });
              })
          }
          .width('100%')
        }
      }
      .width('90%')
      .constraintSize({ maxWidth: 420 })
      .padding(18)
      .borderRadius(22)
      .backgroundColor(ThemeTokens.cardBg(this.store.isDark))
      .border({ width: 0.7, color: ThemeTokens.borderColor(this.store.isDark) })
      .shadow({ radius: 28, color: '#48000000', offsetX: 0, offsetY: 10 })
    }
    .width('100%')
    .height('100%')
  }
}
