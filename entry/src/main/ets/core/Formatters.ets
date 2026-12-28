import { CustomTheme } from '@kit.ArkUI';
import { ProfileItem } from './ConcordTypes';
import { getThemeColorPreset } from './DashboardConfig';

/** Unified HarmonyOS press feedback timing (fast press-in + smooth fade-out). */
export const PRESS_TRANSITION_ANIM: AnimateParam = {
  duration: 150,
  curve: Curve.EaseOut,
};

/** Standard HarmonyOS pressed highlight for unselected cards and list rows. */
export const PRESS_BG_COLOR: ResourceColor = $r('sys.color.interactive_pressed');

/** Subtle micro-scale for clickable cards (Dashboard / Proxies / Profiles). */
export const CARD_CLICK_EFFECT: ClickEffect = {
  level: ClickEffectLevel.LIGHT,
  scale: 0.98,
};

/** Compact micro-scale for circular toolbar icon buttons. */
export const ICON_BTN_CLICK_EFFECT: ClickEffect = {
  level: ClickEffectLevel.LIGHT,
  scale: 0.94,
};

export function tr(appLanguage: string, zh: string, en: string): string {
  return appLanguage === 'zh' ? zh : en;
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  const kb = bytes / 1024;
  if (kb < 1024) {
    return `${kb.toFixed(1)} KB`;
  }
  const mb = kb / 1024;
  if (mb < 1024) {
    return `${mb.toFixed(1)} MB`;
  }
  const gb = mb / 1024;
  if (gb < 1024) {
    return `${gb.toFixed(2)} GB`;
  }
  return `${(gb / 1024).toFixed(2)} TB`;
}

export function formatProfileUsage(item: ProfileItem): string {
  if (item.total !== undefined && item.total > 0) {
    const used = (item.upload ?? 0) + (item.download ?? 0);
    return `${formatBytes(used)} / ${formatBytes(item.total)}`;
  }
  return item.url.length > 0 ? item.url : 'Local YAML';
}

export function formatRelativeTime(updatedAt: number, isZh: boolean): string {
  if (updatedAt <= 0) {
    return '';
  }
  const diffSec = Math.max(0, Math.floor((Date.now() - updatedAt) / 1000));
  if (diffSec < 60) {
    return isZh ? '刚刚' : 'Just now';
  }
  const mins = Math.floor(diffSec / 60);
  if (mins < 60) {
    return isZh ? `${mins} 分钟前` : `${mins}m ago`;
  }
  const hours = Math.floor(mins / 60);
  if (hours < 24) {
    return isZh ? `${hours} 小时前` : `${hours}h ago`;
  }
  const days = Math.floor(hours / 24);
  if (days < 30) {
    return isZh ? `${days} 天前` : `${days}d ago`;
  }
  const d = new Date(updatedAt);
  const mm = d.getMonth() + 1;
  const dd = d.getDate();
  return `${d.getFullYear()}-${mm < 10 ? '0' : ''}${mm}-${dd < 10 ? '0' : ''}${dd}`;
}

export function formatUptime(seconds: number): string {
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = seconds % 60;
  const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
  return `${pad(h)}:${pad(m)}:${pad(s)}`;
}

export function resolveAccentColor(themeColorId: string): ResourceColor {
  const preset = getThemeColorPreset(themeColorId);
  return preset.hex.length > 0 ? preset.hex : $r('sys.color.font_emphasize');
}

export function resolveAccentTint(themeColorId: string): ResourceColor {
  const preset = getThemeColorPreset(themeColorId);
  return preset.hex.length > 0 ? `#1A${preset.hex.slice(1)}` : $r('sys.color.comp_emphasize_tertiary');
}

export function resolveAccentPressedTint(themeColorId: string): ResourceColor {
  const preset = getThemeColorPreset(themeColorId);
  return preset.hex.length > 0 ? `#2E${preset.hex.slice(1)}` : $r('sys.color.comp_emphasize_secondary');
}

export function buildAppCustomTheme(themeColorId: string): CustomTheme | undefined {
  const preset = getThemeColorPreset(themeColorId);
  if (preset.hex.length === 0) {
    return undefined;
  }
  return {
    colors: {
      brand: preset.hex,
      fontEmphasize: preset.hex,
      iconEmphasize: preset.hex,
      compBackgroundEmphasize: preset.hex,
    },
  };
}

export function formatColorModeLabel(mode: string, lang: string): string {
  if (mode === 'light') {
    return tr(lang, '浅色', 'Light');
  }
  if (mode === 'dark') {
    return tr(lang, '深色', 'Dark');
  }
  return tr(lang, '系统默认', 'System Default');
}

export function formatProxyModeLabel(mode: string, lang: string): string {
  if (mode === 'rule') {
    return tr(lang, '规则', 'RULE');
  }
  if (mode === 'global') {
    return tr(lang, '全局', 'GLOBAL');
  }
  return tr(lang, '直连', 'DIRECT');
}

export function formatStatusText(statusText: string, lang: string): string {
  if (statusText === 'Disconnected') {
    return tr(lang, '未连接', 'Disconnected');
  }
  if (statusText === 'VPN Connected') {
    return tr(lang, 'VPN 已连接', 'VPN Connected');
  }
  if (statusText === 'Starting VPN...') {
    return tr(lang, '正在启动 VPN...', 'Starting VPN...');
  }
  if (statusText === 'VPN Denied') {
    return tr(lang, 'VPN 授权被拒绝', 'VPN Denied');
  }
  return statusText;
}

export function formatIntranetIp(intranetIp: string, lang: string): string {
  if (intranetIp === 'Detecting...') {
    return tr(lang, '检测中...', 'Detecting...');
  }
  if (intranetIp === 'Unavailable') {
    return tr(lang, '不可用', 'Unavailable');
  }
  return intranetIp;
}

export function formatExitIp(exitIpText: string, lang: string): string {
  if (exitIpText === 'Tap to check') {
    return tr(lang, '点击检测', 'Tap to check');
  }
  if (exitIpText === 'Checking...') {
    return tr(lang, '检测中...', 'Checking...');
  }
  if (exitIpText === 'Probe failed') {
    return tr(lang, '检测失败', 'Probe failed');
  }
  return exitIpText;
}

export function extractUrlFromQrText(raw: string): string {
  const trimmed = raw.trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  const match = /[?&]url=([^&]+)/i.exec(trimmed);
  if (match !== null && match.length > 1) {
    try {
      return decodeURIComponent(match[1]);
    } catch (_e) {
      return match[1];
    }
  }
  return '';
}
