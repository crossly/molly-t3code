import { i18n } from '@kit.LocalizationKit';

export type AppLanguage = 'zh' | 'en';
export type LanguagePreference = 'system' | 'zh' | 'en';

@ObservedV2
class I18nState {
  @Trace currentLang: AppLanguage = 'zh';
  @Trace preference: LanguagePreference = 'system';
}

export class I18n {
  private static readonly state: I18nState = new I18nState();

  static init(pref: LanguagePreference): void {
    I18n.setLanguage(pref);
  }

  static setLanguage(pref: LanguagePreference): void {
    I18n.state.preference = pref;
    if (pref === 'zh' || pref === 'en') {
      I18n.state.currentLang = pref;
      return;
    }
    try {
      const sys = i18n.System.getSystemLanguage().toLowerCase();
      I18n.state.currentLang = sys.startsWith('zh') ? 'zh' : 'en';
    } catch (_e) {
      I18n.state.currentLang = 'zh';
    }
  }

  static language(): AppLanguage {
    return I18n.state.currentLang;
  }

  static text(zh: string, en: string): string {
    return I18n.state.currentLang === 'zh' ? zh : en;
  }
}
