import { useEffect, useState } from 'react';
import { Mic, Search, X } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { BaseItem, DjVoiceSettings } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { GlassSelect } from '../components/GlassSelect';
import { MusicDetailView, MusicGrid, musicLibraryId, MusicSearchResults, TrackList } from '../components/MusicLibrary';
import { MusicHome } from '../components/MusicHome';

type Tab = 'home' | 'albums' | 'artists' | 'songs' | 'playlists';
let lastTab: Tab = 'home';

/** The DJ's voice. "Huefin DJ on my server" is the same voice the iPhone and Apple TV apps use. */
function DjVoiceDialog({ onClose }: { onClose: () => void }) {
  const { pushNotice } = useAppStore();
  const [s, setS] = useState<DjVoiceSettings>({ provider: 'server', endpoint: '', apiKey: '', voice: '' });
  useEffect(() => {
    ipc.getDjVoiceSettings().then(setS).catch(() => {});
  }, []);
  const field = 'w-full rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-sm text-[#F4F5F7]';
  return (
    <div className="fixed inset-0 z-50 bg-black/60 flex items-center justify-center" onClick={onClose}>
      <form
        onClick={(e) => e.stopPropagation()}
        onSubmit={async (e) => {
          e.preventDefault();
          await ipc.saveDjVoiceSettings(s);
          pushNotice('Huefin DJ', 'Voice saved.');
          onClose();
        }}
        className="w-[460px] rounded-[22px] liquid-glass-strong p-6 space-y-4"
      >
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2 text-base font-semibold text-[#F4F5F7]">
            <Mic className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} /> The DJ's voice
          </div>
          <button type="button" onClick={onClose} className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#9CA3B2]" aria-label="Close">
            <X className="w-4 h-4" />
          </button>
        </div>
        <GlassSelect
          ariaLabel="Voice"
          className="w-full"
          value={s.provider}
          onChange={(v) => setS({ ...s, provider: v })}
          options={[
            { value: 'server', label: 'Huefin DJ on my server (free)' },
            { value: 'system', label: "This computer's voice" },
            { value: 'kokoro', label: 'Kokoro on my PC' },
            { value: 'openai', label: 'OpenAI' },
            { value: 'elevenlabs', label: 'ElevenLabs' },
          ]}
        />
        {s.provider === 'server' && (
          <p className="text-xs text-[#9CA3B2] leading-relaxed">
            Uses the voice of the Huefin DJ plugin on your Jellyfin server, the same one the iPhone and Apple TV apps use.
            If the server doesn't have it, this computer's voice speaks instead.
          </p>
        )}
        {s.provider === 'kokoro' && (
          <input type="url" value={s.endpoint} onChange={(e) => setS({ ...s, endpoint: e.target.value })} placeholder="http://localhost:8880" className={field} />
        )}
        {(s.provider === 'openai' || s.provider === 'elevenlabs' || s.provider === 'kokoro') && (
          <input type="password" value={s.apiKey} onChange={(e) => setS({ ...s, apiKey: e.target.value })} placeholder="API key" className={field} />
        )}
        {s.provider !== 'system' && (
          <input type="text" value={s.voice} onChange={(e) => setS({ ...s, voice: e.target.value })}
            placeholder={s.provider === 'server' ? "Voice (leave empty for the server's choice)" : 'Voice'} className={field} />
        )}
        <div className="flex gap-2.5 pt-1">
          <button type="submit" className="px-4 py-2 rounded-full text-xs font-semibold" style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}>
            Save
          </button>
          <button type="button" onClick={async () => { await ipc.saveDjVoiceSettings(s); ipc.testDjVoice(); }}
            className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7]">
            Hear it
          </button>
        </div>
      </form>
    </div>
  );
}

function Songs() {
  const [songs, setSongs] = useState<BaseItem[] | null>(null);
  useEffect(() => {
    musicLibraryId().then((id) => ipc.getSongs(id, 'SortName', 'Ascending', undefined, 2000)).then(setSongs).catch(() => setSongs([]));
  }, []);
  if (songs === null) return <div className="py-16 text-center text-xs text-[#9CA3B2]">Loading your songs…</div>;
  return <TrackList tracks={songs} showArt numbered={false} />;
}

export function MusicScreen() {
  const { appearance, musicDetail, openMusicDetail } = useAppStore();
  const [tab, setTabState] = useState<Tab>(lastTab);
  const [voiceOpen, setVoiceOpen] = useState(false);
  const [query, setQuery] = useState('');
  const searching = query.trim().length >= 2;
  const setTab = (t: Tab) => {
    lastTab = t;
    setTabState(t);
    openMusicDetail(null);
  };
  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-24 space-y-7`}>
      <div className="hf-page-pad flex flex-wrap items-center justify-between gap-4">
        <h1 className="text-3xl font-extrabold text-[#F4F5F7]">Music</h1>
        <div className="flex items-center gap-2">
          <label className="glass-control h-9 rounded-full flex items-center gap-2 px-3 text-[#9CA3B2] focus-within:text-[#F4F5F7]">
            <Search className="w-4 h-4 shrink-0" />
            <input type="search" value={query} onChange={(e) => setQuery(e.target.value)}
              onKeyDown={(e) => { if (e.key === 'Escape') { setQuery(''); e.stopPropagation(); } }}
              placeholder="Search music" aria-label="Search music"
              className="bg-transparent outline-none text-sm text-[#F4F5F7] placeholder:text-[#9CA3B2] w-40" />
            {query && (
              <button type="button" onClick={() => setQuery('')} aria-label="Clear search" className="hover:text-[#F4F5F7]">
                <X className="w-3.5 h-3.5" />
              </button>
            )}
          </label>
          <div className="hf-segmented" role="group" aria-label="Music view">
            {(
              [
                ['home', 'Home'],
                ['albums', 'Albums'],
                ['artists', 'Artists'],
                ['songs', 'Songs'],
                ['playlists', 'Playlists'],
              ] as const
            ).map(([id, label]) => (
              <button key={id} type="button" onClick={() => setTab(id)} aria-pressed={!musicDetail && tab === id} className="hf-seg-btn">
                {label}
              </button>
            ))}
          </div>
          <button type="button" onClick={() => setVoiceOpen(true)}
            className="glass-control w-9 h-9 rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7]"
            title="The DJ's voice" aria-label="The DJ's voice">
            <Mic className="w-4 h-4" />
          </button>
        </div>
      </div>

      {musicDetail ? (
        <div className="hf-page-pad"><MusicDetailView detail={musicDetail} /></div>
      ) : searching ? (
        <div className="hf-page-pad"><MusicSearchResults query={query} /></div>
      ) : tab === 'home' ? (
        <MusicHome />
      ) : (
        <div className="hf-page-pad">
          {tab === 'songs' ? <Songs /> : <MusicGrid kind={tab} />}
        </div>
      )}

      {voiceOpen && <DjVoiceDialog onClose={() => setVoiceOpen(false)} />}
    </div>
  );
}
