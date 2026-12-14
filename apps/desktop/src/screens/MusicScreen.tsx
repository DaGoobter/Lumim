import { useEffect, useState } from 'react';
import {
  Disc3,
  Mic,
  Pause,
  Play,
  Radio,
  Repeat,
  Shuffle,
  SkipBack,
  SkipForward,
  Volume2,
} from 'lucide-react';
import { huefinCacheImageUrl, ipc } from '../ipc/bridge';
import type { BaseItem, DjVoiceSettings, StationInfo } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { GlassSelect } from '../components/GlassSelect';
import { MusicBrowser, musicLibraryId } from '../components/MusicLibrary';
import { SeekBar } from '../components/SeekBar';

export function MusicScreen() {
  const { appearance, audio, session, pushNotice } = useAppStore();
  const [tab, setTab] = useState<'albums' | 'artists' | 'stations' | 'songs' | 'dj'>('albums');
  const [stations, setStations] = useState<StationInfo[]>([]);
  const [songs, setSongs] = useState<BaseItem[]>([]);
  const [djSettings, setDjSettings] = useState<DjVoiceSettings>({
    provider: 'system',
    endpoint: '',
    apiKey: '',
    voice: '',
  });

  useEffect(() => {
    // Each part loads on its own, so one that fails (say, the DJ voice settings) doesn't leave the page empty.
    ipc.audioStations().then(setStations).catch(() => {});
    musicLibraryId().then((id) => ipc.getSongs(id, 'SortName', 'Ascending', undefined, 500)).then(setSongs).catch(() => {});
    ipc.getDjVoiceSettings().then(setDjSettings).catch(() => {});
  }, []);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const baseUrl = session?.activeUrl ?? '';
  const current = audio?.currentItem;
  const activeLyricIdx = (() => {
    const posMs = (audio?.positionSecs ?? 0) * 1000;
    let best = -1;
    (audio?.lyrics ?? []).forEach((l, i) => {
      const st = (l.start ?? 0) / 10_000;
      if (st <= posMs) best = i;
    });
    return best;
  })();

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Music & Radio</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">
            Gapless playback, synced lyrics, stations, and Huefin DJ
          </p>
        </div>
        <div className="hf-segmented" role="group" aria-label="Music view">
          {(
            [
              ['albums', 'Albums'],
              ['artists', 'Artists'],
              ['songs', 'Songs'],
              ['stations', 'Stations & Mixes'],
              ['dj', 'Huefin DJ Voice'],
            ] as const
          ).map(([id, label]) => (
            <button
              key={id}
              type="button"
              onClick={() => setTab(id)}
              aria-pressed={tab === id}
              className="hf-seg-btn"
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      {/* Now Playing + Synced Lyrics Banner when active */}
      {audio?.active && current && (
        <section className="rounded-[20px] liquid-glass p-5 grid grid-cols-1 lg:grid-cols-2 gap-6 items-center">
          <div className="flex items-center gap-4">
            <img
              src={huefinCacheImageUrl(baseUrl, current.albumId ?? current.id, 'Primary', 320, current.imageTags?.Primary)}
              alt={current.name ?? ''}
              className="w-24 h-24 rounded-[14px] object-cover bg-[#12141A] shrink-0 shadow-xl"
            />
            <div className="min-w-0 flex-1 space-y-2">
              <div className="text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--hf-accent)' }}>
                {audio.djSpeaking ? 'Huefin DJ Intro' : audio.stationName ?? 'Now Playing'}
              </div>
              <div className="text-lg font-bold text-[#F4F5F7] truncate">{current.name}</div>
              <div className="text-xs text-[#9CA3B2] truncate">
                {current.albumArtist ?? current.artists?.[0] ?? ''} {current.album ? `· ${current.album}` : ''}
              </div>
              <div className="flex items-center gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => ipc.audioSetShuffle(!audio.shuffle)}
                  className={`w-8 h-8 rounded-full flex items-center justify-center ${
                    audio.shuffle ? 'text-[#090A0D]' : 'text-[#9CA3B2] hover:bg-white/10'
                  }`}
                  style={audio.shuffle ? { background: 'var(--hf-accent)' } : undefined}
                  aria-label="Shuffle"
                >
                  <Shuffle className="w-3.5 h-3.5" />
                </button>
                <button
                  type="button"
                  onClick={() => ipc.audioPrevious()}
                  className="w-8 h-8 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                  aria-label="Previous track"
                >
                  <SkipBack className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => ipc.audioTogglePause()}
                  className="w-10 h-10 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center"
                  aria-label={audio.isPaused ? 'Play' : 'Pause'}
                >
                  {audio.isPaused ? <Play className="w-4 h-4 fill-current ml-0.5" /> : <Pause className="w-4 h-4" />}
                </button>
                <button
                  type="button"
                  onClick={() => ipc.audioNext()}
                  className="w-8 h-8 rounded-full hover:bg-white/10 text-[#F4F5F7] flex items-center justify-center"
                  aria-label="Next track"
                >
                  <SkipForward className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => ipc.audioCycleRepeat()}
                  className={`px-2.5 h-8 rounded-full flex items-center gap-1 text-xs ${
                    audio.repeatMode !== 'off' ? 'bg-white/15 text-[#F4F5F7]' : 'text-[#9CA3B2] hover:bg-white/10'
                  }`}
                  aria-label="Cycle repeat mode"
                >
                  <Repeat className="w-3.5 h-3.5" />
                  <span className="uppercase">{audio.repeatMode}</span>
                </button>
                <div className="flex items-center gap-1.5 ml-2">
                  <Volume2 className="w-3.5 h-3.5 text-[#9CA3B2]" />
                  <input
                    type="range"
                    aria-label="Music volume"
                    min={0}
                    max={100}
                    value={audio.volume}
                    onChange={(e) => ipc.audioSetVolume(Number(e.target.value))}
                    className="w-20"
                  />
                </div>
              </div>
              <SeekBar position={audio.positionSecs} duration={audio.durationSecs} />
            </div>
          </div>

          <div className="max-h-36 overflow-y-auto hf-scroll rounded-[14px] bg-black/25 p-4 space-y-1.5">
            {audio.lyrics.length === 0 ? (
              <div className="text-xs text-[#7C8496] italic">No synced lyrics for this track.</div>
            ) : (
              audio.lyrics.map((line, i) => (
                <div
                  key={i}
                  onClick={() => line.start != null && ipc.audioSeek(line.start / 10_000_000).catch(() => {})}
                  title="Jump here"
                  className={`text-sm transition-colors cursor-pointer hover:text-[#F4F5F7] ${
                    i === activeLyricIdx ? 'text-[#F4F5F7] font-semibold' : 'text-[#7C8496]'
                  }`}
                >
                  {line.text}
                </div>
              ))
            )}
          </div>
        </section>
      )}

      {(tab === 'albums' || tab === 'artists') && <MusicBrowser kind={tab} />}

      {tab === 'stations' && (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4">
          {stations.map((s) => (
            <button
              key={s.id}
              type="button"
              onClick={async () => {
                try {
                  await ipc.audioPlayStation(s.id);
                } catch (e) {
                  pushNotice('Stations', String(e));
                }
              }}
              className="rounded-[18px] bg-[#12141A] border border-white/[0.08] hover:border-white/25 p-5 text-left flex items-start justify-between gap-4 group transition-colors"
            >
              <div className="space-y-1.5">
                <div className="flex items-center gap-2 text-sm font-bold text-[#F4F5F7]">
                  {s.id === 'dj' ? (
                    <Disc3 className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
                  ) : (
                    <Radio className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
                  )}
                  <span>{s.name}</span>
                </div>
                <p className="text-xs text-[#9CA3B2] leading-relaxed">{s.subtitle}</p>
              </div>
              <span className="w-9 h-9 rounded-full bg-white/10 group-hover:bg-[#F4F5F7] group-hover:text-[#090A0D] flex items-center justify-center shrink-0 transition-colors">
                <Play className="w-4 h-4 fill-current ml-0.5" />
              </span>
            </button>
          ))}
        </div>
      )}

      {tab === 'songs' && (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
          {songs.map((track, idx) => (
            <div
              key={track.id}
              className="px-4 py-3 flex items-center justify-between gap-4 hover:bg-white/[0.04]"
            >
              <button
                type="button"
                onClick={() => ipc.audioPlayTracks(songs, idx)}
                className="flex items-center gap-3 min-w-0 flex-1 text-left"
              >
                <span className="w-6 text-xs text-[#7C8496] tabular">{idx + 1}</span>
                <div className="min-w-0">
                  <div className="text-sm font-medium text-[#F4F5F7] truncate">{track.name}</div>
                  <div className="text-xs text-[#9CA3B2] truncate">
                    {track.albumArtist ?? track.artists?.[0] ?? ''} {track.album ? `· ${track.album}` : ''}
                  </div>
                </div>
              </button>
              <button
                type="button"
                onClick={() => ipc.audioPlayRadio(`${track.name} Radio`, track.id)}
                className="glass-control px-3 py-1 rounded-full text-xs text-[#9CA3B2] hover:text-[#F4F5F7]"
              >
                Start Radio
              </button>
            </div>
          ))}
        </div>
      )}

      {tab === 'dj' && (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            await ipc.saveDjVoiceSettings(djSettings);
            pushNotice('Huefin DJ', 'Saved DJ voice configuration.');
          }}
          className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 max-w-xl space-y-4"
        >
          <div className="flex items-center gap-2 text-base font-semibold text-[#F4F5F7]">
            <Mic className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
            <span>Huefin DJ Synthesizer</span>
          </div>

          <div className="space-y-1.5">
            <label className="block text-xs text-[#9CA3B2]">Voice Provider</label>
            <GlassSelect
              ariaLabel="Voice Provider"
              className="w-full"
              value={djSettings.provider}
              onChange={(v) => setDjSettings({ ...djSettings, provider: v })}
              options={[
                { value: 'system', label: 'System Built-In Voice (Windows / Linux)' },
                { value: 'kokoro', label: 'Kokoro TTS (Local / Custom Endpoint)' },
                { value: 'openai', label: 'OpenAI (gpt-4o-mini-tts)' },
                { value: 'elevenlabs', label: 'ElevenLabs (eleven_flash_v2_5)' },
              ]}
            />
          </div>

          {djSettings.provider === 'kokoro' && (
            <div>
              <label className="block text-xs text-[#9CA3B2] mb-1">Endpoint URL</label>
              <input
                type="url"
                value={djSettings.endpoint}
                onChange={(e) => setDjSettings({ ...djSettings, endpoint: e.target.value })}
                placeholder="http://localhost:8880"
                className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
              />
            </div>
          )}

          {djSettings.provider !== 'system' && (
            <>
              <div>
                <label className="block text-xs text-[#9CA3B2] mb-1">API Key (Encrypted via DPAPI)</label>
                <input
                  type="password"
                  value={djSettings.apiKey}
                  onChange={(e) => setDjSettings({ ...djSettings, apiKey: e.target.value })}
                  className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
                />
              </div>
              <div>
                <label className="block text-xs text-[#9CA3B2] mb-1">Voice ID / Name</label>
                <input
                  type="text"
                  value={djSettings.voice}
                  onChange={(e) => setDjSettings({ ...djSettings, voice: e.target.value })}
                  placeholder={djSettings.provider === 'openai' ? 'alloy' : '21m00Tcm4TlvDq8ikWAM'}
                  className="w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]"
                />
              </div>
            </>
          )}

          <div className="flex gap-2.5 pt-1">
            <button
              type="submit"
              className="px-4 py-2 rounded-full text-xs font-semibold"
              style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
            >
              Save Voice Settings
            </button>
            <button
              type="button"
              onClick={() => ipc.testDjVoice()}
              className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]"
            >
              Test DJ Intro
            </button>
          </div>
        </form>
      )}
    </div>
  );
}
