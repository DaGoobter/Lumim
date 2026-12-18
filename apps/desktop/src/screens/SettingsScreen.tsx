import { useEffect, useState } from 'react';
import {
  Captions,
  Download,
  FileText,
  Palette,
  Play,
  QrCode,
  User,
  Wifi,
} from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { AccentKey, GlassDepth, SubtitleStyleSettings } from '../ipc/types';
import { useAppStore, type SettingsTab } from '../state/useAppStore';
import { GlassSelect } from '../components/GlassSelect';
import { MusicStreamingCard } from '../components/MusicStreamingCard';

const TABS: Array<{ id: SettingsTab; label: string; sub: string; icon: React.ReactNode }> = [
  { id: 'appearance', label: 'Appearance', sub: 'Navigation, accent & glass', icon: <Palette className="w-4 h-4" /> },
  { id: 'playback', label: 'Playback', sub: 'Quality, HDR & skipping', icon: <Play className="w-4 h-4" /> },
  { id: 'subtitles', label: 'Audio & Subtitles', sub: 'Languages & text style', icon: <Captions className="w-4 h-4" /> },
  { id: 'connection', label: 'Connection', sub: 'Home network & speed', icon: <Wifi className="w-4 h-4" /> },
  { id: 'accounts', label: 'Accounts', sub: 'Profiles & Quick Connect', icon: <User className="w-4 h-4" /> },
  { id: 'downloads', label: 'Downloads', sub: 'Storage & cache', icon: <Download className="w-4 h-4" /> },
  { id: 'licenses', label: 'Open-Source Licenses', sub: 'Third-party notices', icon: <FileText className="w-4 h-4" /> },
];

const ACCENTS: Array<{ id: AccentKey; label: string; hex: string }> = [
  { id: 'ice', label: 'Ice', hex: '#E6ECF5' },
  { id: 'azure', label: 'Azure', hex: '#60A5FA' },
  { id: 'emerald', label: 'Emerald', hex: '#34D399' },
  { id: 'amber', label: 'Amber', hex: '#FBBF24' },
  { id: 'rose', label: 'Rose', hex: '#FB7185' },
  { id: 'violet', label: 'Violet', hex: '#A78BFA' },
];

export function SettingsScreen() {
  const {
    appearance,
    settings,
    session,
    settingsTab,
    appInfo,
    updateAppearance,
    refreshSettings,
    navigate,
    boot,
    pushNotice,
  } = useAppStore();

  const [localUrlDraft, setLocalUrlDraft] = useState(session?.activeSession?.localURL ?? '');
  const [qcCode, setQcCode] = useState('');
  const [subStyle, setSubStyle] = useState<SubtitleStyleSettings>({
    size: 'medium',
    color: 'white',
    background: 'shadow',
    position: 'bottom',
  });
  const [licenseHeader, setLicenseHeader] = useState<string>('');
  const [licenseIntro, setLicenseIntro] = useState<string>('');
  const [licenses, setLicenses] = useState<
    Array<{ name: string; version?: string; license?: string; copyright?: string; url?: string; note?: string }>
  >([]);
  const [pinDraft, setPinDraft] = useState('');

  useEffect(() => {
    refreshSettings().catch(() => {});
    ipc.getSubtitleStyle().then(setSubStyle).catch(() => {});
    ipc
      .getLicensesComponents()
      .then((raw) => {
        try {
          const parsed = JSON.parse(raw) as unknown;
          if (Array.isArray(parsed)) {
            setLicenseHeader('');
            setLicenseIntro('');
            setLicenses(parsed);
          } else if (parsed && typeof parsed === 'object') {
            const obj = parsed as {
              header?: string;
              intro?: string;
              components?: Array<{
                name: string;
                version?: string;
                license?: string;
                copyright?: string;
                url?: string;
                note?: string;
              }>;
            };
            setLicenseHeader(typeof obj.header === 'string' ? obj.header : '');
            setLicenseIntro(typeof obj.intro === 'string' ? obj.intro : '');
            setLicenses(Array.isArray(obj.components) ? obj.components : []);
          } else {
            setLicenses([]);
          }
        } catch {
          setLicenses([]);
        }
      })
      .catch(() => {});
  }, []);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  const switchBtn = (checked: boolean, onToggle: () => void, label: string) => (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      onClick={onToggle}
      className={`w-10 h-6 rounded-full p-0.5 transition-colors flex items-center shrink-0 ${
        checked ? 'justify-end' : 'justify-start bg-white/15'
      }`}
      style={checked ? { background: 'var(--hf-accent)' } : undefined}
    >
      <span className="w-5 h-5 rounded-full bg-[#F4F5F7] shadow" />
    </button>
  );

  const row = (title: string, subtitle: string, right: React.ReactNode) => (
    <div className="flex items-center justify-between gap-4 px-4 py-3.5 border-b border-white/[0.07] last:border-b-0">
      <div className="min-w-0">
        <div className="text-sm font-medium text-[#F4F5F7]">{title}</div>
        {subtitle && <div className="text-xs text-[#9CA3B2] mt-0.5">{subtitle}</div>}
      </div>
      <div className="shrink-0">{right}</div>
    </div>
  );

  const activeKey = session?.activeSession
    ? `${session.activeSession.serverId ?? session.activeSession.serverURL}|${session.activeSession.userId}`
    : '';

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad`}>
      {/* NO back button in Settings per user design requirement */}
      <div className="max-w-5xl mx-auto grid grid-cols-1 md:grid-cols-[240px_1fr] gap-6 items-start">
        <aside className="rounded-[18px] liquid-glass p-2.5 space-y-1">
          <div className="px-2.5 py-2 text-lg font-bold text-[#F4F5F7]">Settings</div>
          {TABS.map((t) => {
            const active = settingsTab === t.id;
            return (
              <button
                key={t.id}
                type="button"
                onClick={() => navigate('settings', { settingsTab: t.id })}
                className={`w-full flex items-center gap-3 px-3 py-2.5 rounded-[12px] text-left transition-colors ${
                  active ? 'bg-white/[0.11] text-[#F4F5F7]' : 'text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/[0.05]'
                }`}
              >
                <span style={active ? { color: 'var(--hf-accent)' } : undefined}>{t.icon}</span>
                <div className="min-w-0">
                  <div className="text-xs font-semibold truncate">{t.label}</div>
                  <div className="text-[11px] text-[#7C8496] truncate">{t.sub}</div>
                </div>
              </button>
            );
          })}
        </aside>

        <section className="space-y-6">
          {settingsTab === 'appearance' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Appearance</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Choose navigation layout, Cinema Dark accent, and frosted glass depth.
                </p>
              </div>

              <div className="space-y-2">
                <div className="px-1 text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
                  Navigation Style
                </div>
                <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4">
                  <div className="grid grid-cols-1 sm:grid-cols-3 gap-3.5">
                    <button
                      type="button"
                      onClick={() => updateAppearance({ navMode: 'sidebar', sidebarStyle: 'floating' })}
                      className={`p-3.5 rounded-[12px] text-left border transition-colors space-y-3 ${
                        appearance.navMode === 'sidebar' && appearance.sidebarStyle === 'floating'
                          ? 'bg-white/[0.07] border-white/30'
                          : 'bg-[#1A1D25]/60 border-white/[0.08] hover:border-white/20'
                      }`}
                    >
                      <div className="h-20 rounded-[8px] bg-[#090A0D] border border-white/10 p-2 flex gap-2">
                        <div className="w-10 h-full rounded-[6px] bg-white/10 border border-white/10 flex flex-col gap-1.5 p-1.5">
                          <span className="w-full h-1.5 rounded-full" style={{ background: 'var(--hf-accent)' }} />
                          <span className="w-3/4 h-1.5 rounded-full bg-white/25" />
                          <span className="w-4/5 h-1.5 rounded-full bg-white/25" />
                        </div>
                        <div className="flex-1 flex flex-col gap-1.5 justify-end">
                          <div className="h-9 rounded-[5px] bg-white/[0.06]" />
                          <div className="h-4 rounded-[4px] bg-white/[0.04]" />
                        </div>
                      </div>
                      <div>
                        <div className="text-sm font-semibold text-[#F4F5F7]">Floating Sidebar</div>
                        <div className="text-xs text-[#9CA3B2]">Detached glass rail beside content</div>
                      </div>
                    </button>

                    <button
                      type="button"
                      onClick={() => updateAppearance({ navMode: 'sidebar', sidebarStyle: 'attached' })}
                      className={`p-3.5 rounded-[12px] text-left border transition-colors space-y-3 ${
                        appearance.navMode === 'sidebar' && appearance.sidebarStyle === 'attached'
                          ? 'bg-white/[0.07] border-white/30'
                          : 'bg-[#1A1D25]/60 border-white/[0.08] hover:border-white/20'
                      }`}
                    >
                      <div className="h-20 rounded-[8px] bg-[#090A0D] border border-white/10 flex overflow-hidden">
                        <div className="w-11 h-full bg-white/[0.09] border-r border-white/15 flex flex-col gap-1.5 p-2">
                          <span className="w-full h-1.5 rounded-full" style={{ background: 'var(--hf-accent)' }} />
                          <span className="w-3/4 h-1.5 rounded-full bg-white/25" />
                          <span className="w-4/5 h-1.5 rounded-full bg-white/25" />
                        </div>
                        <div className="flex-1 p-2 flex flex-col gap-1.5 justify-end">
                          <div className="h-9 rounded-[5px] bg-white/[0.06]" />
                          <div className="h-4 rounded-[4px] bg-white/[0.04]" />
                        </div>
                      </div>
                      <div>
                        <div className="text-sm font-semibold text-[#F4F5F7]">Attached Sidebar</div>
                        <div className="text-xs text-[#9CA3B2]">Docked flush to window edge</div>
                      </div>
                    </button>

                    <button
                      type="button"
                      onClick={() => updateAppearance({ navMode: 'topbar' })}
                      className={`p-3.5 rounded-[12px] text-left border transition-colors space-y-3 ${
                        appearance.navMode === 'topbar'
                          ? 'bg-white/[0.07] border-white/30'
                          : 'bg-[#1A1D25]/60 border-white/[0.08] hover:border-white/20'
                      }`}
                    >
                      <div className="h-20 rounded-[8px] bg-[#090A0D] border border-white/10 p-2 flex flex-col gap-2">
                        <div className="flex items-center justify-between gap-1.5">
                          <span className="w-3 h-3 rounded bg-white/25" />
                          <div className="h-4 px-2 rounded-full bg-white/12 flex items-center gap-1">
                            <span className="w-3 h-1.5 rounded-full bg-white/55" />
                            <span className="w-3 h-1.5 rounded-full bg-white/25" />
                            <span className="w-4 h-2 rounded-full" style={{ background: 'var(--hf-accent)' }} />
                          </div>
                          <span className="w-3 h-3 rounded-full bg-white/25" />
                        </div>
                        <div className="w-full flex-1 rounded-[5px] bg-white/[0.06]" />
                      </div>
                      <div>
                        <div className="text-sm font-semibold text-[#F4F5F7]">Top Bar</div>
                        <div className="text-xs text-[#9CA3B2]">Unified frosted glass capsule</div>
                      </div>
                    </button>
                  </div>
                </div>
              </div>

              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Sidebar Width',
                  `Adjust width for both Floating and Attached sidebars (${appearance.sidebarWidth}px)`,
                  <div className="flex items-center gap-3">
                    <input
                      type="range"
                      aria-label="Sidebar width"
                      min={180}
                      max={340}
                      step={4}
                      value={appearance.sidebarWidth}
                      onChange={(e) =>
                        updateAppearance({ sidebarWidth: Number(e.target.value), sidebarCollapsed: false })
                      }
                      className="w-36"
                    />
                  </div>,
                )}
                {row(
                  'Collapse Sidebar',
                  'Compact icon-only rail (68px)',
                  switchBtn(
                    appearance.sidebarCollapsed,
                    () => updateAppearance({ sidebarCollapsed: !appearance.sidebarCollapsed }),
                    'Collapse sidebar',
                  ),
                )}
                {row(
                  'Accent Color',
                  'Highlights active navigation, progress bars, and switches',
                  <div className="flex items-center gap-2">
                    {ACCENTS.map((a) => (
                      <button
                        key={a.id}
                        type="button"
                        onClick={() => updateAppearance({ accent: a.id })}
                        aria-label={`Accent ${a.label}`}
                        title={a.label}
                        className={`w-6 h-6 rounded-full border-2 transition-transform ${
                          appearance.accent === a.id ? 'border-white scale-110' : 'border-transparent'
                        }`}
                        style={{ background: a.hex }}
                      />
                    ))}
                  </div>,
                )}
                {row(
                  'Frosted Glass Depth',
                  'Blur intensity for Liquid Glass chrome',
                  <div className="hf-segmented">
                    {(['subtle', 'balanced', 'deep'] as GlassDepth[]).map((d) => (
                      <button
                        key={d}
                        type="button"
                        onClick={() => updateAppearance({ glassDepth: d })}
                        aria-pressed={appearance.glassDepth === d}
                        className="hf-seg-btn capitalize"
                      >
                        {d}
                      </button>
                    ))}
                  </div>,
                )}
                {row(
                  'Reduce Transparency',
                  'Replace blurred glass surfaces with solid Cinema Neutral fills',
                  switchBtn(
                    appearance.reduceTransparency,
                    () => updateAppearance({ reduceTransparency: !appearance.reduceTransparency }),
                    'Reduce transparency',
                  ),
                )}
              </div>
            </>
          )}

          {settingsTab === 'playback' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Playback & HDR</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Configure libmpv hardware decoding, DirectComposition pass-through, and skipping.
                </p>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Maximum Bitrate',
                  'Ceiling for direct stream vs server transcoding',
                  <GlassSelect
                    ariaLabel="Maximum Bitrate"
                    value={settings?.maxBitrate ?? 1_000_000_000}
                    onChange={async (v) => {
                      await ipc.setStreamPrefs({ maxBitrate: Number(v) });
                      await refreshSettings();
                    }}
                    options={[
                      { value: 1_000_000_000, label: 'Original (no limit, plays remuxes as-is)' },
                      { value: 120_000_000, label: '120 Mbps (4K HDR)' },
                      { value: 80_000_000, label: '80 Mbps' },
                      { value: 40_000_000, label: '40 Mbps' },
                      { value: 20_000_000, label: '20 Mbps' },
                      { value: 8_000_000, label: '8 Mbps (1080p)' },
                    ]}
                  />,
                )}
                {row(
                  'Video Renderer Quality',
                  'libplacebo ewa_lanczossharp, spline36 chroma & persistent shader cache',
                  <div className="hf-segmented" role="group" aria-label="Video Renderer Quality">
                    {(
                      [
                        ['high', 'High Quality'],
                        ['standard', 'Standard'],
                      ] as const
                    ).map(([q, label]) => (
                      <button
                        key={q}
                        type="button"
                        onClick={async () => {
                          await ipc.setPlaybackPrefs({ videoQualityPreset: q });
                          await refreshSettings();
                        }}
                        aria-pressed={(settings?.videoQualityPreset ?? 'high') === q}
                        className="hf-seg-btn"
                      >
                        {label}
                      </button>
                    ))}
                  </div>,
                )}
                {row(
                  'Debanding Filter',
                  'Smooth gradient banding in dark 4K HDR/SDR scenes',
                  switchBtn(
                    Boolean(settings?.videoDeband),
                    async () => {
                      await ipc.setPlaybackPrefs({ videoDeband: !settings?.videoDeband });
                      await refreshSettings();
                    },
                    'Debanding filter',
                  ),
                )}
                {row(
                  'Child HWND Video Surface Fallback',
                  'Use child HWND wid instead of Windows DirectComposition visual tree',
                  switchBtn(
                    appearance.useChildHwndFallback,
                    () => updateAppearance({ useChildHwndFallback: !appearance.useChildHwndFallback }),
                    'Use child HWND fallback',
                  ),
                )}
                {row(
                  'Auto-Skip Intro',
                  'Automatically skip show intros after configured delay',
                  switchBtn(
                    Boolean(settings?.autoSkipIntro),
                    async () => {
                      await ipc.setPlaybackPrefs({ autoSkipIntro: !settings?.autoSkipIntro });
                      await refreshSettings();
                    },
                    'Auto-skip intro',
                  ),
                )}
                {row(
                  'Auto-Skip Credits',
                  'Jump past end credits to the next episode',
                  switchBtn(
                    Boolean(settings?.autoSkipCredits),
                    async () => {
                      await ipc.setPlaybackPrefs({ autoSkipCredits: !settings?.autoSkipCredits });
                      await refreshSettings();
                    },
                    'Auto-skip credits',
                  ),
                )}
                {row(
                  'Night Mode',
                  'Compress dynamic range for late-night stereo listening',
                  switchBtn(
                    Boolean(settings?.nightMode),
                    async () => {
                      await ipc.playerToggleNightMode();
                      await refreshSettings();
                    },
                    'Night mode',
                  ),
                )}
                {row(
                  'HDMI Audio Passthrough',
                  'Bitstream AC3, EAC3, DTS, and TrueHD directly to AVR',
                  switchBtn(
                    Boolean(settings?.passthrough),
                    async () => {
                      await ipc.playerTogglePassthrough();
                      await refreshSettings();
                    },
                    'Audio passthrough',
                  ),
                )}
              </div>
              <MusicStreamingCard />
            </>
          )}

          {settingsTab === 'subtitles' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Audio & Subtitles</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Language defaults synced with Jellyfin plus libmpv subtitle styling.
                </p>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Preferred Subtitle Mode',
                  'Smart foreign-audio, forced signs, or always on',
                  <GlassSelect
                    ariaLabel="Preferred Subtitle Mode"
                    value={settings?.trackSubMode ?? 'forced'}
                    onChange={async (v) => {
                      await ipc.setTrackPrefs(
                        settings?.trackAudioLang ?? 'eng',
                        settings?.trackSubLang ?? 'eng',
                        v,
                      );
                      await refreshSettings();
                    }}
                    options={[
                      { value: 'off', label: 'Off' },
                      { value: 'forced', label: 'Forced Only' },
                      { value: 'foreignAudio', label: 'Foreign Audio (Smart)' },
                      { value: 'always', label: 'Always Show' },
                    ]}
                  />,
                )}
                {row(
                  'Subtitle Size',
                  'Applied to all SSA/ASS/SRT subtitles in libmpv',
                  <div className="hf-segmented">
                    {(['small', 'medium', 'large', 'huge'] as const).map((sz) => (
                      <button
                        key={sz}
                        type="button"
                        onClick={async () => {
                          const next = { ...subStyle, size: sz };
                          setSubStyle(next);
                          await ipc.saveSubtitleStyle(next);
                        }}
                        aria-pressed={subStyle.size === sz}
                        className="hf-seg-btn capitalize"
                      >
                        {sz}
                      </button>
                    ))}
                  </div>,
                )}
                {row(
                  'Subtitle Color',
                  'Foreground tint applied to dialogue captions',
                  <div className="hf-segmented">
                    {(
                      [
                        ['white', 'White'],
                        ['yellow', 'Yellow'],
                        ['cyan', 'Cyan'],
                      ] as const
                    ).map(([col, label]) => (
                      <button
                        key={col}
                        type="button"
                        onClick={async () => {
                          const next = { ...subStyle, color: col };
                          setSubStyle(next);
                          await ipc.saveSubtitleStyle(next);
                        }}
                        aria-pressed={subStyle.color === col}
                        className="hf-seg-btn"
                      >
                        {label}
                      </button>
                    ))}
                  </div>,
                )}
                {row(
                  'Subtitle Background',
                  'Outline shadow or solid darkened box behind captions',
                  <div className="hf-segmented">
                    {(
                      [
                        ['none', 'None'],
                        ['shadow', 'Shadow'],
                        ['box', 'Box'],
                      ] as const
                    ).map(([bg, label]) => (
                      <button
                        key={bg}
                        type="button"
                        onClick={async () => {
                          const next = { ...subStyle, background: bg };
                          setSubStyle(next);
                          await ipc.saveSubtitleStyle(next);
                        }}
                        aria-pressed={subStyle.background === bg}
                        className="hf-seg-btn"
                      >
                        {label}
                      </button>
                    ))}
                  </div>,
                )}
                {row(
                  'Subtitle Position',
                  'Vertical placement at bottom edge or raised above bar',
                  <div className="hf-segmented">
                    {(
                      [
                        ['bottom', 'Bottom'],
                        ['raised', 'Raised'],
                      ] as const
                    ).map(([posVal, label]) => (
                      <button
                        key={posVal}
                        type="button"
                        onClick={async () => {
                          const next = { ...subStyle, position: posVal };
                          setSubStyle(next);
                          await ipc.saveSubtitleStyle(next);
                        }}
                        aria-pressed={subStyle.position === posVal}
                        className="hf-seg-btn"
                      >
                        {label}
                      </button>
                    ))}
                  </div>,
                )}
              </div>
            </>
          )}

          {settingsTab === 'connection' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Connection & Routing</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Active URL: {session?.activeUrl} ({session?.isLocalRoute ? 'Local LAN' : 'Remote'})
                </p>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Prefer Local Server on LAN',
                  'Automatically probe and switch to local address when reachable',
                  switchBtn(
                    Boolean(session?.preferLocal),
                    async () => {
                      await ipc.setStreamPrefs({ preferLocal: !session?.preferLocal });
                      await refreshSettings();
                    },
                    'Prefer local LAN',
                  ),
                )}
                {row(
                  'Manual Local Address',
                  'Override auto-discovered LAN IP/port',
                  <form
                    onSubmit={async (e) => {
                      e.preventDefault();
                      await ipc.setManualLocalUrl(localUrlDraft.trim() || null);
                      await refreshSettings();
                      pushNotice('Connection', 'Updated local server route.');
                    }}
                    className="flex gap-2"
                  >
                    <input
                      type="url"
                      value={localUrlDraft}
                      onChange={(e) => setLocalUrlDraft(e.target.value)}
                      placeholder="http://192.168.1.50:8096"
                      className="w-48 rounded-[9px] bg-white/[0.07] border border-white/12 px-2.5 py-1 text-xs text-[#F4F5F7]"
                    />
                    <button type="submit" className="glass-control px-3 py-1 rounded-[9px] text-xs font-semibold">
                      Save
                    </button>
                  </form>,
                )}
                {row(
                  'Bandwidth Speed Test',
                  session?.measuredBitrate
                    ? `Measured: ${Math.round(session.measuredBitrate / 1_000_000)} Mbps`
                    : 'Measure direct link speed to Jellyfin',
                  <button
                    type="button"
                    onClick={async () => {
                      const bps = await ipc.checkSpeed(true);
                      await refreshSettings();
                      pushNotice('Speed Test', bps ? `Measured ${Math.round(bps / 1_000_000)} Mbps` : 'Test completed');
                    }}
                    className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold"
                  >
                    Run Speed Test
                  </button>,
                )}
              </div>
            </>
          )}

          {settingsTab === 'accounts' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Accounts & Quick Connect</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Signed in as {session?.activeSession?.userName ?? 'Guest'}
                </p>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Authorize Another Device (Quick Connect)',
                  'Enter the 6-digit code shown on your TV or secondary device',
                  <form
                    onSubmit={async (e) => {
                      e.preventDefault();
                      if (!qcCode.trim()) return;
                      await ipc.quickConnectAuthorize(qcCode.trim());
                      setQcCode('');
                      pushNotice('Quick Connect', 'Device authorized.');
                    }}
                    className="flex gap-2"
                  >
                    <input
                      type="text"
                      value={qcCode}
                      onChange={(e) => setQcCode(e.target.value)}
                      placeholder="123456"
                      className="w-28 rounded-[9px] bg-white/[0.07] border border-white/12 px-2.5 py-1 text-xs text-[#F4F5F7]"
                    />
                    <button type="submit" className="glass-control px-3 py-1 rounded-[9px] text-xs font-semibold flex items-center gap-1">
                      <QrCode className="w-3.5 h-3.5" />
                      <span>Authorize</span>
                    </button>
                  </form>,
                )}
                {row(
                  'Profile 4-Digit PIN Lock',
                  'Protect this profile with a local SHA-256 PIN lock',
                  <form
                    onSubmit={async (e) => {
                      e.preventDefault();
                      if (!activeKey || pinDraft.length !== 4) return;
                      await ipc.setProfilePin(activeKey, pinDraft);
                      setPinDraft('');
                      pushNotice('Profile Lock', '4-digit PIN set.');
                    }}
                    className="flex gap-2"
                  >
                    <input
                      type="password"
                      maxLength={4}
                      value={pinDraft}
                      onChange={(e) => setPinDraft(e.target.value.replace(/\D/g, '').slice(0, 4))}
                      placeholder="4 digits"
                      className="w-24 rounded-[9px] bg-white/[0.07] border border-white/12 px-2.5 py-1 text-xs text-[#F4F5F7]"
                    />
                    <button type="submit" className="glass-control px-3 py-1 rounded-[9px] text-xs font-semibold">
                      Set PIN
                    </button>
                  </form>,
                )}
                {row(
                  'Sign Out',
                  'Clear active session token from local encrypted storage',
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.logout();
                      await boot();
                    }}
                    className="px-4 py-1.5 rounded-full bg-rose-500/20 text-rose-300 text-xs font-semibold hover:bg-rose-500/30"
                  >
                    Sign Out
                  </button>,
                )}
              </div>
            </>
          )}

          {settingsTab === 'downloads' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Storage & Image Cache</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">Bounded 512 MiB artwork LRU disk cache</p>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08]">
                {row(
                  'Cached Artwork Size',
                  `${((settings?.imageCacheBytes ?? 0) / (1024 * 1024)).toFixed(1)} MB used`,
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.clearImageCache();
                      await refreshSettings();
                      pushNotice('Cache', 'Cleared cached artwork & trickplay frames.');
                    }}
                    className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold"
                  >
                    Clear Cache
                  </button>,
                )}
                {row(
                  'Manage Offline Media & Smart Rules',
                  'View downloaded episodes and automated rules',
                  <button
                    type="button"
                    onClick={() => navigate('downloads')}
                    className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold"
                  >
                    Open Downloads
                  </button>,
                )}
              </div>
            </>
          )}

          {settingsTab === 'licenses' && (
            <>
              <div>
                <h1 className="text-xl font-semibold text-[#F4F5F7]">Open-Source Licenses</h1>
                <p className="text-xs text-[#9CA3B2] mt-0.5">
                  Huefin Desktop v{appInfo?.version ?? '0.4.63'} · Permissive Rust/Tauri/React + LGPL libmpv
                </p>
              </div>
              {(licenseHeader || licenseIntro) && (
                <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4 space-y-1.5 text-xs text-[#B8C0CE] leading-relaxed">
                  {licenseHeader && <div className="font-semibold text-[#F4F5F7]">{licenseHeader}</div>}
                  {licenseIntro && <p>{licenseIntro}</p>}
                </div>
              )}
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
                {licenses.map((c, idx) => (
                  <div key={`${c.name}-${idx}`} className="px-4 py-3 flex items-center justify-between gap-4">
                    <div className="min-w-0">
                      <div className="text-sm font-semibold text-[#F4F5F7]">
                        {c.name} {c.version ? `v${c.version}` : ''}
                      </div>
                      {c.url && <div className="text-xs text-[#7C8496] truncate">{c.url}</div>}
                      {c.note && <div className="text-[11px] text-[#9CA3B2] mt-0.5">{c.note}</div>}
                    </div>
                    <span className="hf-spec-badge shrink-0">{c.license ?? 'Open Source'}</span>
                  </div>
                ))}
              </div>
            </>
          )}
        </section>
      </div>
    </div>
  );
}
