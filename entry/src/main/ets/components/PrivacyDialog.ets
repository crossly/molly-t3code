import { I18n } from '../common/I18n';
import { MotionTokens } from '../common/MotionTokens';
import { ThemeTokens } from '../common/ThemeTokens';
import { T3AppStore } from '../store/T3AppStore';
import { WindowInsets } from './WindowInsets';

export const PRIVACY_POLICY_VERSION = '1.0.0';
export const PRIVACY_UPDATED_DATE = '2026-12-27';
export const PRIVACY_DEVELOPER_NAME = 'Ricky';
export const PRIVACY_CONTACT_EMAIL = 'pub2free@gmail.com';
export const PRIVACY_BUNDLE_NAME = 'dev.mollystudio.t3code';

/**
 * HarmonyOS AppGallery & GDPR/CCPA Compliant Privacy Policy Dialog for Molly T3Code:
 * - First-launch consent gate (blocks all network/LAN/sensor/background initialization until agreed)
 * - Offline-complete bilingual privacy statement & permission matrix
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
        // Brand Header (reuses authentic Molly T3Code layered icon)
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
                `欢迎使用茉莉 T3Code（Molly T3Code · ${PRIVACY_BUNDLE_NAME}）。开发者：${PRIVACY_DEVELOPER_NAME}（联系邮箱：${PRIVACY_CONTACT_EMAIL}）。生效与更新日期：${PRIVACY_UPDATED_DATE}。请阅读以下隐私保护说明：`,
                `Welcome to Molly T3Code (${PRIVACY_BUNDLE_NAME}). Developer: ${PRIVACY_DEVELOPER_NAME} (Contact: ${PRIVACY_CONTACT_EMAIL}). Effective & Updated: ${PRIVACY_UPDATED_DATE}. Please review how we protect your privacy:`
              )
            )
              .fontSize(12.5)
              .lineHeight(18.5)
              .fontColor(ThemeTokens.textPrimary(this.store.isDark))
              .width('100%')

            this.policyBullet(
              I18n.text('1. 本地优先与直连架构', '1. Local-First Direct Architecture'),
              I18n.text(
                '对话内容、代码改动与命令输出均直接与您自行连接的 T3 Code 主机通信，本应用不设独立云端内容数据库；应用设置、配对凭证、离线缓存与诊断日志均仅保存在本机鸿蒙应用私有沙盒中。',
                'Messages, diffs, and terminal output communicate directly with your own T3 Code hosts. We operate no content database; settings, pairing credentials, offline caches, and diagnostics stay strictly inside your device sandbox.'
              )
            )

            this.policyBullet(
              I18n.text('2. 网络访问与零追踪声明', '2. Network Access & Zero Tracking'),
              I18n.text(
                '在您同意本声明前，应用不会发起任何网络扫描、主机连接或传感器监听；未集成任何第三方广告、统计分析、行为追踪或崩溃上报 SDK。',
                'Before you agree, the app initializes zero network connections, LAN scans, or motion sensors. Zero advertising, analytics, telemetry, or crash-reporting SDKs are integrated.'
              )
            )

            this.policyBullet(
              I18n.text('3. 可选的 T3 账号与云端中继', '3. Optional T3 Account & Relay'),
              I18n.text(
                '您可完全不登录账号，通过局域网或 Tailscale 直连使用。仅在您主动登录 T3 账号时，才会访问身份认证服务（clerk.t3.codes）或您选择的 Google / Apple / GitHub / Microsoft 授权页，并在本机生成 RFC 9449 DPoP 密钥对用于安全握手。退出登录将立即清除本地会话令牌与内嵌网页 Cookie。',
                'No account is required for LAN or Tailscale use. Only when you sign in to a T3 Account will the app contact Clerk (clerk.t3.codes) or your chosen OAuth provider and generate a local RFC 9449 DPoP keypair. Signing out immediately clears local tokens and WebView cookies.'
              )
            )

            this.policyBullet(
              I18n.text('4. 按需权限说明（语音 / 附件 / 通知与保活）', '4. On-Demand Permissions'),
              I18n.text(
                '• 麦克风（MICROPHONE）：仅点击语音输入时申请，调用鸿蒙系统语音识别转文字，不保存或上传原始录音。\n• 图片与文件：通过鸿蒙零权限系统选择器按需读取您明确勾选的附件并发送至您的主机。\n• 通知与后台保活（KEEP_BACKGROUND_RUNNING）：仅在您主动开启时用于后台维持主机连接并推送任务完成或审批提醒。',
                '• Microphone: Requested only when you tap voice dictation; uses system speech-to-text without storing or uploading audio.\n• Photos & Files: Uses HarmonyOS zero-permission system pickers to read only items you explicitly select.\n• Notifications & Background Keep-Alive: Activated only when enabled by you to deliver task completion and approval alerts.'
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
              I18n.text('6. 您的权利与撤回同意', '6. Your Rights & Withdrawing Consent'),
              I18n.text(
                `您可随时在「设置 → 隐私声明与权限说明」中查看完整条款、撤回同意，或在设置中关闭各项开关、退出账号及解绑主机。如有任何隐私问题或权利诉求，请联系 ${PRIVACY_CONTACT_EMAIL}。`,
                `You may review this policy, withdraw consent, disable features, or sign out anytime in Settings -> Privacy Policy & Permissions. For any privacy inquiries (including GDPR/CCPA), contact ${PRIVACY_CONTACT_EMAIL}.`
              )
            )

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
                    '声明权限完整清单（对应 module.json5）：\n' +
                    '• ohos.permission.INTERNET / GET_NETWORK_INFO：连接您配置的主机、检测网络切换与局域网发现。\n' +
                    '• ohos.permission.MICROPHONE：可选语音输入，仅点击麦克风按钮时动态申请。\n' +
                    '• ohos.permission.KEEP_BACKGROUND_RUNNING：可选后台数据传输保活，仅在设置开启后启用。\n' +
                    '• ohos.permission.DETECT_GESTURE：可选端侧左右手握持感知，不上传数据。\n' +
                    '• 第三方服务：仅在您主动启用 T3 账号或云端中继时涉及 Clerk（身份认证）、T3 Connect（relay.t3.codes）及您主动选择的第三方登录提供商（Google / Apple / GitHub / Microsoft）。\n' +
                    '• 未成年人保护：本应用面向开发者效率工具场景，不主动收集未成年人个人信息。\n' +
                    '• 数据删除：退出登录、移除主机或卸载应用将清除对应本地沙盒数据。',
                    'Declared Permissions Matrix (matching module.json5):\n' +
                    '• INTERNET / GET_NETWORK_INFO: Connect to your configured hosts, monitor network transitions, and discover LAN hosts.\n' +
                    '• MICROPHONE: Optional voice dictation; requested dynamically only when tapping the mic button.\n' +
                    '• KEEP_BACKGROUND_RUNNING: Optional background data-transfer keep-alive; activated only when enabled in Settings.\n' +
                    '• DETECT_GESTURE: Optional on-device holding-hand awareness; never transmitted.\n' +
                    '• Third-Party Services: Clerk authentication, T3 Connect relay (relay.t3.codes), and your chosen OAuth provider (Google / Apple / GitHub / Microsoft) are contacted only if you choose to sign in.\n' +
                    '• Children’s Privacy: This developer tool does not knowingly collect personal data from children.\n' +
                    '• Deletion: Signing out, removing hosts, or uninstalling removes local sandbox data.'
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
                '确认撤回隐私声明同意？撤回后将立即断开当前主机连接、停止后台保活与传感器监听，并返回首次授权确认界面。',
                'Withdraw privacy consent? Active host connections, background keep-alive, and sensors will stop immediately and return to the consent prompt.'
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
