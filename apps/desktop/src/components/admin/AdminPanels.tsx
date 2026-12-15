import { useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  BarChart3,
  Check,
  ChevronLeft,
  Cpu,
  ExternalLink,
  Film,
  Folder,
  HardDrive,
  KeyRound,
  Library,
  ListChecks,
  Pause,
  Play,
  Plug,
  Power,
  RefreshCw,
  Search,
  Send,
  Smartphone,
  Square,
  Trash2,
  UserPlus,
  Wand2,
} from 'lucide-react';
import { ipc } from '../../ipc/bridge';
import type { BaseItem } from '../../ipc/types';
import { useAppStore } from '../../state/useAppStore';
import { GlassSelect } from '../GlassSelect';
import {
  ago,
  Bar,
  Btn,
  bytes,
  Card,
  ConfirmBtn,
  Empty,
  field,
  methodLabel,
  methodTone,
  num,
  type Obj,
  reasonText,
  str,
  Toggle,
} from './AdminKit';

const notice = (title: string, msg: string) => useAppStore.getState().pushNotice(title, msg);
const failed = (what: string) => (e: unknown) => notice(`Couldn't ${what}`, e instanceof Error ? e.message : String(e));

export interface Reporting {
  available: boolean;
  dailyHours: Array<{ day: string; hours: number }>;
  methods: Array<{ PlaybackMethod: string; plays: number }>;
  topUsers: Array<{ UserId: string; plays: number; hours: number }>;
  topTitles: Array<{ ItemName: string; ItemType: string; plays: number }>;
}

// ---------------------------------------------------------------- Sessions

/** One person watching or listening: what, how (direct or transcoding, and why), progress, and controls. */
export function SessionCard({ s, compact }: { s: Obj; compact?: boolean }) {
  const [msg, setMsg] = useState('');
  const sid = str(s.Id);
  const np = s.NowPlayingItem as Obj | undefined;
  const ps = (s.PlayState as Obj | undefined) ?? {};
  const ti = s.TranscodingInfo as Obj | undefined;
  const method = ps.PlayMethod;
  const pos = num(ps.PositionTicks);
  const dur = num(np?.RunTimeTicks);
  const title = np
    ? np.Type === 'Episode'
      ? `${str(np.SeriesName)} · S${str(np.ParentIndexNumber)}:E${str(np.IndexNumber)} ${str(np.Name)}`
      : np.Type === 'Audio'
        ? `${str(np.Name)} · ${(np.Artists as string[] | undefined)?.join(', ') ?? ''}`
        : str(np.Name)
    : '';
  const reasons = (ti?.TranscodeReasons as string[] | undefined) ?? [];
  return (
    <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4 space-y-3">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <div className="text-sm font-semibold text-[#F4F5F7] truncate">{title || 'Idle'}</div>
          <div className="text-xs text-[#9CA3B2]">
            {str(s.UserName, 'Someone')} · {str(s.DeviceName, 'Device')} · {str(s.Client)}
          </div>
          {np && (
            <div className="mt-1.5 flex flex-wrap items-center gap-2 text-[11px]">
              <span className="px-2 py-0.5 rounded-full font-semibold" style={{ background: `${methodTone(method)}22`, color: methodTone(method) }}>
                {methodLabel(method)}
              </span>
              {ps.IsPaused ? <span className="text-[#9CA3B2]">Paused</span> : null}
              {method === 'Transcode' && reasons.length > 0 && (
                <span className="text-[#9CA3B2]">because: {reasons.map(reasonText).join(', ')}</span>
              )}
              {ti?.Bitrate ? <span className="text-[#9CA3B2]">{(num(ti.Bitrate) / 1e6).toFixed(1)} Mbps</span> : null}
            </div>
          )}
        </div>
        {np && (
          <div className="flex items-center gap-2">
            <button type="button" onClick={() => ipc.adminRemotePlaystate(sid, ps.IsPaused ? 'Unpause' : 'Pause').catch(failed('control it'))}
              className="glass-control w-8 h-8 rounded-full flex items-center justify-center" aria-label={ps.IsPaused ? 'Resume' : 'Pause'}>
              {ps.IsPaused ? <Play className="w-3.5 h-3.5" /> : <Pause className="w-3.5 h-3.5" />}
            </button>
            <button type="button" onClick={() => ipc.adminRemotePlaystate(sid, 'Stop').catch(failed('stop it'))}
              className="glass-control w-8 h-8 rounded-full flex items-center justify-center" aria-label="Stop">
              <Square className="w-3.5 h-3.5" />
            </button>
          </div>
        )}
      </div>
      {np && dur > 0 && (
        <div className="flex items-center gap-3 text-[11px] text-[#9CA3B2] tabular">
          <div className="flex-1"><Bar fraction={pos / dur} tone={methodTone(method)} /></div>
          <span>{Math.round(pos / 600_000_000)} / {Math.round(dur / 600_000_000)} min</span>
        </div>
      )}
      {!compact && (
        <form
          onSubmit={async (e) => {
            e.preventDefault();
            if (!msg.trim()) return;
            await ipc.adminSendMessage(sid, 'Message from the server', msg.trim()).catch(failed('send it'));
            setMsg('');
            notice('Sent', `Shown on ${str(s.DeviceName, 'their screen')}`);
          }}
          className="flex gap-2"
        >
          <input type="text" value={msg} onChange={(e) => setMsg(e.target.value)} placeholder="Show a message on their screen…" className={`flex-1 ${field}`} />
          <button type="submit" className="glass-control px-3 py-1.5 rounded-[10px] text-xs flex items-center gap-1 text-[#F4F5F7]">
            <Send className="w-3 h-3" /> Send
          </button>
        </form>
      )}
    </div>
  );
}

export function SessionsPanel({ sessions }: { sessions: Obj[] }) {
  const playing = sessions.filter((s) => s.NowPlayingItem);
  const idle = sessions.filter((s) => !s.NowPlayingItem);
  return (
    <div className="space-y-5">
      {playing.length === 0 ? <Empty>Nobody is watching or listening right now.</Empty> : (
        <div className="grid gap-3 xl:grid-cols-2">{playing.map((s) => <SessionCard key={str(s.Id)} s={s} />)}</div>
      )}
      {idle.length > 0 && (
        <Card title={`Also connected (${idle.length})`} icon={<Smartphone className="w-4 h-4 text-[#9CA3B2]" />}>
          <div className="divide-y divide-white/[0.06]">
            {idle.map((s) => (
              <div key={str(s.Id)} className="py-2 flex justify-between text-xs">
                <span className="text-[#F4F5F7]">{str(s.UserName, 'Someone')} · {str(s.DeviceName)}</span>
                <span className="text-[#9CA3B2]">{str(s.Client)} · {ago(s.LastActivityDate)}</span>
              </div>
            ))}
          </div>
        </Card>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- Overview

function storageDrives(st: Obj): Array<{ label: string; used: number; free: number; uses: string[] }> {
  const map = new Map<string, { label: string; used: number; free: number; uses: string[] }>();
  const add = (f: unknown, use: string) => {
    const o = f as Obj | undefined;
    if (!o) return;
    const used = num(o.UsedSpace), free = num(o.FreeSpace);
    if (used + free <= 0) return;
    const path = str(o.Path);
    const label = /^[A-Za-z]:/.test(path) ? `${path.slice(0, 2)}\\` : path || 'Drive';
    const key = str(o.DeviceId) || label;
    const d = map.get(key) ?? { label, used, free, uses: [] };
    if (!d.uses.includes(use)) d.uses.push(use);
    map.set(key, d);
  };
  for (const lib of (st.Libraries as Obj[] | undefined) ?? []) for (const f of (lib.Folders as Obj[] | undefined) ?? []) add(f, str(lib.Name, 'Library'));
  add(st.ProgramDataFolder, 'Jellyfin data');
  add(st.TranscodingTempFolder, 'Transcodes');
  add(st.CacheFolder, 'Cache');
  return [...map.values()];
}

export function OverviewPanel({ info, counts, sessions, tasks, storage, reporting, users, onTab }: {
  info: Obj;
  counts: Obj;
  sessions: Obj[];
  tasks: Obj[];
  storage: Obj;
  reporting: Reporting | null;
  users: Obj[];
  onTab: (t: string) => void;
}) {
  const playing = sessions.filter((s) => s.NowPlayingItem);
  const running = tasks.filter((t) => t.State === 'Running');
  const drives = storageDrives(storage);
  const userName = (id: string) => str(users.find((u) => str(u.Id) === id)?.Name, id);
  const maxHours = Math.max(1, ...(reporting?.dailyHours ?? []).map((d) => d.hours));
  const totalPlays = (reporting?.methods ?? []).reduce((n, m) => n + m.plays, 0);
  return (
    <div className="space-y-5">
      {info.HasPendingRestart ? (
        <div className="rounded-[16px] border border-amber-400/30 bg-amber-400/10 p-4 flex items-center justify-between gap-3">
          <div className="flex items-center gap-2 text-sm text-amber-200"><AlertTriangle className="w-4 h-4" /> The server needs a restart to finish an update or plugin change.</div>
          <ConfirmBtn confirmText="Restart now?" onConfirm={() => ipc.adminRestartServer().then(() => notice('Restarting', 'Back in a minute.')).catch(failed('restart'))}>Restart</ConfirmBtn>
        </div>
      ) : null}

      <div className="grid grid-cols-2 md:grid-cols-3 xl:grid-cols-6 gap-4">
        {([
          ['Movies', counts.MovieCount], ['Shows', counts.SeriesCount], ['Episodes', counts.EpisodeCount],
          ['Albums', counts.AlbumCount], ['Songs', counts.SongCount], ['Books', counts.BookCount],
        ] as const).map(([label, val]) => (
          <div key={label} className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4">
            <div className="text-xs text-[#9CA3B2]">{label}</div>
            <div className="text-2xl font-bold tabular mt-1 text-[#F4F5F7]">{num(val).toLocaleString()}</div>
          </div>
        ))}
      </div>

      <div className="grid gap-5 xl:grid-cols-2">
        <Card title={`Now playing (${playing.length})`} icon={<Film className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />}
          action={playing.length > 0 ? <Btn small onClick={() => onTab('sessions')}>Manage</Btn> : undefined}>
          {playing.length === 0 ? <div className="text-xs text-[#9CA3B2] py-3">All quiet. Nobody is watching or listening.</div>
            : <div className="space-y-3">{playing.slice(0, 4).map((s) => <SessionCard key={str(s.Id)} s={s} compact />)}</div>}
        </Card>

        <div className="space-y-5">
          <Card title="Working on it" icon={<Cpu className="w-4 h-4 text-cyan-300" />} action={<Btn small onClick={() => onTab('tasks')}>All tasks</Btn>}>
            {running.length === 0 ? <div className="text-xs text-[#9CA3B2]">Nothing running right now.</div> : running.map((t) => (
              <div key={str(t.Id)} className="space-y-1">
                <div className="flex justify-between text-xs"><span className="text-[#F4F5F7]">{str(t.Name)}</span><span className="text-[#9CA3B2] tabular">{Math.round(num(t.CurrentProgressPercentage))}%</span></div>
                <Bar fraction={num(t.CurrentProgressPercentage) / 100} tone="#22D3EE" />
              </div>
            ))}
          </Card>

          <Card title="Manage" icon={<Wand2 className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />}>
            <div className="flex flex-wrap gap-2">
              <Btn primary onClick={() => ipc.adminScanLibraries().then(() => notice('Scanning', 'Looking for new files in every library.')).catch(failed('start the scan'))}>
                <RefreshCw className="w-3.5 h-3.5" /> Scan all libraries
              </Btn>
              <ConfirmBtn confirmText="Restart? Anyone watching is interrupted" onConfirm={() => ipc.adminRestartServer().then(() => notice('Restarting', 'Back in a minute.')).catch(failed('restart'))}>
                <RefreshCw className="w-3.5 h-3.5" /> Restart server
              </ConfirmBtn>
              <ConfirmBtn confirmText="Shut down? You'll need to start it on the PC" onConfirm={() => ipc.adminShutdownServer().then(() => notice('Shutting down', 'Start Jellyfin on the PC to bring it back.')).catch(failed('shut down'))}>
                <Power className="w-3.5 h-3.5" /> Shut down
              </ConfirmBtn>
            </div>
          </Card>
        </div>
      </div>

      {drives.length > 0 && (
        <Card title="Storage" icon={<HardDrive className="w-4 h-4 text-sky-300" />}>
          <div className="grid gap-4 md:grid-cols-2">
            {drives.map((d) => {
              const total = d.used + d.free;
              const frac = d.used / total;
              return (
                <div key={d.label} className="space-y-1.5">
                  <div className="flex justify-between text-xs">
                    <span className="text-[#F4F5F7] font-semibold">{d.label} <span className="text-[#9CA3B2] font-normal">· {d.uses.join(', ')}</span></span>
                    <span className="text-[#9CA3B2] tabular">{bytes(d.free)} free of {bytes(total)}</span>
                  </div>
                  <Bar fraction={frac} tone={frac > 0.9 ? '#F43F5E' : frac > 0.75 ? '#F59E0B' : '#38BDF8'} />
                </div>
              );
            })}
          </div>
        </Card>
      )}

      <Card title="Watch stats" icon={<BarChart3 className="w-4 h-4 text-pink-300" />}>
        {!reporting?.available ? (
          <div className="text-xs text-[#9CA3B2]">Install the Playback Reporting plugin on your server to see hours watched, who's watching and how much is transcoded.</div>
        ) : (
          <div className="grid gap-6 lg:grid-cols-3">
            <div className="space-y-2">
              <div className="text-xs font-semibold text-[#9CA3B2]">Hours watched · last 14 days</div>
              <div className="flex items-end gap-1 h-28">
                {reporting.dailyHours.map((d) => (
                  <div key={d.day} className="flex-1 flex flex-col items-center gap-1" title={`${d.day}: ${d.hours}h`}>
                    <div className="w-full rounded-t-[4px]" style={{ height: `${(d.hours / maxHours) * 96}px`, background: 'var(--hf-accent)', opacity: 0.85 }} />
                  </div>
                ))}
              </div>
              <div className="flex justify-between text-[10px] text-[#6B7280]"><span>{reporting.dailyHours[0]?.day}</span><span>{reporting.dailyHours[reporting.dailyHours.length - 1]?.day}</span></div>
            </div>
            <div className="space-y-2">
              <div className="text-xs font-semibold text-[#9CA3B2]">How it's played · 30 days</div>
              {reporting.methods.map((m) => (
                <div key={m.PlaybackMethod} className="space-y-1">
                  <div className="flex justify-between text-xs"><span className="text-[#F4F5F7]">{methodLabel(m.PlaybackMethod)}</span><span className="text-[#9CA3B2] tabular">{m.plays}</span></div>
                  <Bar fraction={totalPlays ? m.plays / totalPlays : 0} tone={methodTone(m.PlaybackMethod)} />
                </div>
              ))}
            </div>
            <div className="space-y-3">
              <div>
                <div className="text-xs font-semibold text-[#9CA3B2] mb-1">Top viewers · 30 days</div>
                {reporting.topUsers.slice(0, 5).map((u) => (
                  <div key={u.UserId} className="flex justify-between text-xs py-0.5"><span className="text-[#F4F5F7]">{userName(u.UserId)}</span><span className="text-[#9CA3B2] tabular">{u.hours}h</span></div>
                ))}
              </div>
              <div>
                <div className="text-xs font-semibold text-[#9CA3B2] mb-1">Most watched · 30 days</div>
                {reporting.topTitles.slice(0, 5).map((t) => (
                  <div key={t.ItemName} className="flex justify-between text-xs py-0.5 gap-3"><span className="text-[#F4F5F7] truncate">{t.ItemName}</span><span className="text-[#9CA3B2] tabular">{t.plays}×</span></div>
                ))}
              </div>
            </div>
          </div>
        )}
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------- Libraries

export function LibrariesPanel({ libraries }: { libraries: Obj[] }) {
  const { navigate } = useAppStore();
  const [term, setTerm] = useState('');
  const [results, setResults] = useState<BaseItem[]>([]);
  const icon = (t: unknown) => ({ movies: '🎬', tvshows: '📺', music: '🎵', books: '📚', homevideos: '📷', boxsets: '🗂️', livetv: '📡' } as Record<string, string>)[str(t)] ?? '📁';
  return (
    <div className="space-y-5">
      <Card title="Libraries" icon={<Library className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />}
        action={<Btn primary small onClick={() => ipc.adminScanLibraries().then(() => notice('Scanning', 'Looking for new files in every library.')).catch(failed('start the scan'))}><RefreshCw className="w-3 h-3" /> Scan all</Btn>}>
        <div className="divide-y divide-white/[0.06]">
          {libraries.length === 0 && <div className="text-xs text-[#9CA3B2] py-4">No libraries found.</div>}
          {libraries.map((l) => {
            const id = str(l.ItemId);
            const name = str(l.Name, 'Library');
            return (
              <div key={id || name} className="py-3 flex flex-wrap items-center justify-between gap-3">
                <div className="min-w-0">
                  <div className="text-sm font-semibold text-[#F4F5F7]">{icon(l.CollectionType)} {name}</div>
                  {((l.Locations as string[] | undefined) ?? []).map((p) => (
                    <div key={p} className="text-[11px] text-[#9CA3B2] flex items-center gap-1"><Folder className="w-3 h-3" /> {p}</div>
                  ))}
                </div>
                {id && (
                  <div className="flex gap-2">
                    <Btn small onClick={() => ipc.adminRefreshItem(id, false).then(() => notice('Scanning', `Looking for new and changed files in ${name}.`)).catch(failed('scan it'))}>
                      <Search className="w-3 h-3" /> Scan for new files
                    </Btn>
                    <ConfirmBtn small confirmText="Replace everything? It can take hours" onConfirm={() => ipc.adminRefreshItem(id, true).then(() => notice('Refreshing', `Replacing all metadata and artwork in ${name}.`)).catch(failed('refresh it'))}>
                      <Wand2 className="w-3 h-3" /> Replace all metadata
                    </ConfirmBtn>
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </Card>

      <Card title="Fix a title" icon={<Wand2 className="w-4 h-4 text-violet-300" />}>
        <div className="text-xs text-[#9CA3B2]">Find a movie, show or album to edit its details, match it again or pick new artwork.</div>
        <form onSubmit={async (e) => { e.preventDefault(); if (term.trim()) setResults(await ipc.searchItems(term.trim()).catch(() => [] as BaseItem[])); }} className="flex gap-2">
          <input value={term} onChange={(e) => setTerm(e.target.value)} placeholder="Title…" className={`flex-1 ${field}`} />
          <Btn primary><Search className="w-3.5 h-3.5" /> Find</Btn>
        </form>
        <div className="divide-y divide-white/[0.06]">
          {results.slice(0, 12).map((r) => (
            <button key={r.id} type="button" onClick={() => navigate('detail', { detailItemId: r.id })} className="w-full py-2 flex justify-between text-left text-xs hover:text-white">
              <span className="text-[#F4F5F7]">{r.name} {r.productionYear ? <span className="text-[#9CA3B2]">({r.productionYear})</span> : null}</span>
              <span className="text-[#9CA3B2]">{r.type} · open → Edit metadata</span>
            </button>
          ))}
        </div>
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------- Users

function UserEditor({ user, libraries, ratings, onBack, onChanged }: {
  user: Obj;
  libraries: Obj[];
  ratings: Obj[];
  onBack: () => void;
  onChanged: () => void;
}) {
  const [policy, setPolicy] = useState<Obj>((user.Policy as Obj) ?? {});
  const [pw, setPw] = useState('');
  const id = str(user.Id);
  const save = async (changes: Obj) => {
    const next = { ...policy, ...changes };
    setPolicy(next);
    try {
      await ipc.adminUpdateUserPolicy(id, next);
      onChanged();
    } catch (e) {
      failed('save that')(e);
      setPolicy(policy);
    }
  };
  const allFolders = policy.EnableAllFolders !== false;
  const folders = (policy.EnabledFolders as string[] | undefined) ?? [];
  const ratingOptions = [{ value: '', label: 'No limit' }, ...ratings.map((r) => ({ value: String(num(r.Value)), label: str(r.Name) }))]
    .filter((o, i, a) => a.findIndex((x) => x.value === o.value) === i);
  return (
    <div className="space-y-5">
      <button type="button" onClick={onBack} className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1"><ChevronLeft className="w-3.5 h-3.5" /> All users</button>
      <div className="text-2xl font-bold text-[#F4F5F7]">{str(user.Name)}</div>
      <div className="grid gap-5 xl:grid-cols-2">
        <Card title="What they can do">
          <div className="divide-y divide-white/[0.06]">
            <Toggle label="Allow sign-in" value={!policy.IsDisabled} onChange={(v) => save({ IsDisabled: !v })} />
            <Toggle label="Administrator" hint="Full control of the server, including this page" value={!!policy.IsAdministrator} onChange={(v) => save({ IsAdministrator: v })} />
            <Toggle label="Access away from home" value={policy.EnableRemoteAccess !== false} onChange={(v) => save({ EnableRemoteAccess: v })} />
            <Toggle label="Allow downloads" value={policy.EnableContentDownloading !== false} onChange={(v) => save({ EnableContentDownloading: v })} />
            <Toggle label="Allow video transcoding" hint="Off: only files their device can play as-is" value={policy.EnableVideoPlaybackTranscoding !== false} onChange={(v) => save({ EnableVideoPlaybackTranscoding: v, EnablePlaybackRemuxing: v ? policy.EnablePlaybackRemuxing : true })} />
            <Toggle label="Allow Live TV" value={policy.EnableLiveTvAccess !== false} onChange={(v) => save({ EnableLiveTvAccess: v })} />
            <Toggle label="Allow deleting media" value={!!policy.EnableContentDeletion} onChange={(v) => save({ EnableContentDeletion: v })} />
            <Toggle label="Can control other people's playback" value={policy.EnableRemoteControlOfOtherUsers === true} onChange={(v) => save({ EnableRemoteControlOfOtherUsers: v })} />
            <Toggle label="Hidden on the sign-in screen" value={!!policy.IsHidden} onChange={(v) => save({ IsHidden: v })} />
          </div>
        </Card>
        <div className="space-y-5">
          <Card title="Parental controls" icon={<KeyRound className="w-4 h-4 text-amber-300" />}>
            <div className="flex items-center justify-between gap-3">
              <span className="text-sm text-[#F4F5F7]">Highest rating allowed</span>
              <GlassSelect ariaLabel="Highest rating allowed" value={policy.MaxParentalRating == null ? '' : String(policy.MaxParentalRating)}
                onChange={(v) => save({ MaxParentalRating: v === '' ? null : Number(v) })} options={ratingOptions} />
            </div>
            <Toggle label="Block titles with no rating" value={((policy.BlockUnratedItems as string[] | undefined) ?? []).length > 0}
              onChange={(v) => save({ BlockUnratedItems: v ? ['Movie', 'Series', 'Book', 'Trailer', 'LiveTvChannel', 'LiveTvProgram', 'ChannelContent', 'Other'] : [] })} />
          </Card>
          <Card title="Libraries they can see">
            <Toggle label="All libraries" value={allFolders} onChange={(v) => save({ EnableAllFolders: v, EnabledFolders: v ? [] : libraries.map((l) => str(l.ItemId)) })} />
            {!allFolders && libraries.map((l) => {
              const lid = str(l.ItemId);
              const on = folders.includes(lid);
              return <Toggle key={lid} label={str(l.Name)} value={on} onChange={(v) => save({ EnabledFolders: v ? [...folders, lid] : folders.filter((f) => f !== lid) })} />;
            })}
          </Card>
          <Card title="Password">
            <form onSubmit={async (e) => { e.preventDefault(); await ipc.adminSetUserPassword(id, pw).then(() => { notice('Password changed', `${str(user.Name)} can sign in with the new password.`); setPw(''); }).catch(failed('change the password')); }} className="flex gap-2">
              <input type="password" value={pw} onChange={(e) => setPw(e.target.value)} placeholder="New password (empty = none)" className={`flex-1 ${field}`} autoComplete="new-password" />
              <Btn>Set password</Btn>
            </form>
          </Card>
          <Card title="Remove user">
            <div className="flex items-center justify-between gap-3">
              <span className="text-xs text-[#9CA3B2]">Deletes their account, watch history and settings. This can't be undone.</span>
              <ConfirmBtn confirmText={`Delete ${str(user.Name)}?`} onConfirm={() => ipc.adminDeleteUser(id).then(() => { notice('User removed', str(user.Name)); onChanged(); onBack(); }).catch(failed('remove them'))}>
                <Trash2 className="w-3.5 h-3.5" /> Remove
              </ConfirmBtn>
            </div>
          </Card>
        </div>
      </div>
    </div>
  );
}

export function UsersPanel({ users, libraries, onChanged }: { users: Obj[]; libraries: Obj[]; onChanged: () => void }) {
  const [openId, setOpenId] = useState<string | null>(null);
  const [ratings, setRatings] = useState<Obj[]>([]);
  const [name, setName] = useState('');
  const [pw, setPw] = useState('');
  useEffect(() => { ipc.adminParentalRatings().then(setRatings).catch(() => {}); }, []);
  const open = users.find((u) => str(u.Id) === openId);
  if (open) return <UserEditor user={open} libraries={libraries} ratings={ratings} onBack={() => setOpenId(null)} onChanged={onChanged} />;
  return (
    <div className="space-y-5">
      <Card title="Add a user" icon={<UserPlus className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />}>
        <form onSubmit={async (e) => {
          e.preventDefault();
          if (!name.trim()) return;
          await ipc.adminCreateUser(name.trim(), pw).then((u) => { notice('User added', `${name.trim()} can sign in now.`); setName(''); setPw(''); onChanged(); setOpenId(str(u.Id) || null); }).catch(failed('add them'));
        }} className="flex flex-wrap gap-2">
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Name" className={`flex-1 min-w-[160px] ${field}`} />
          <input type="password" value={pw} onChange={(e) => setPw(e.target.value)} placeholder="Password (optional)" className={`flex-1 min-w-[160px] ${field}`} autoComplete="new-password" />
          <Btn primary><UserPlus className="w-3.5 h-3.5" /> Add</Btn>
        </form>
      </Card>
      <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
        {users.map((u) => {
          const p = (u.Policy as Obj) ?? {};
          return (
            <button key={str(u.Id)} type="button" onClick={() => setOpenId(str(u.Id))} className="w-full p-4 flex items-center justify-between gap-4 text-left hover:bg-white/[0.03]">
              <div className="flex items-center gap-3">
                <div className="w-9 h-9 rounded-full flex items-center justify-center text-sm font-bold" style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}>{str(u.Name, '?').slice(0, 1).toUpperCase()}</div>
                <div>
                  <div className="text-sm font-semibold text-[#F4F5F7]">{str(u.Name, 'User')}</div>
                  <div className="text-xs text-[#9CA3B2]">
                    {[p.IsAdministrator ? 'Administrator' : 'User', p.IsDisabled ? 'Sign-in off' : null, p.MaxParentalRating != null ? 'Parental limit' : null, u.LastActivityDate ? `seen ${ago(u.LastActivityDate)}` : null].filter(Boolean).join(' · ')}
                  </div>
                </div>
              </div>
              <span className="text-xs text-[#9CA3B2]">Edit →</span>
            </button>
          );
        })}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------- Tasks

export function TasksPanel({ tasks, onChanged }: { tasks: Obj[]; onChanged: () => void }) {
  const groups = useMemo(() => {
    const m = new Map<string, Obj[]>();
    for (const t of tasks) {
      if (t.IsHidden) continue;
      const c = str(t.Category, 'Other');
      m.set(c, [...(m.get(c) ?? []), t]);
    }
    return [...m.entries()].sort((a, b) => a[0].localeCompare(b[0]));
  }, [tasks]);
  return (
    <div className="grid gap-5 xl:grid-cols-2">
      {groups.map(([cat, list]) => (
        <Card key={cat} title={cat} icon={<ListChecks className="w-4 h-4 text-cyan-300" />}>
          <div className="divide-y divide-white/[0.06]">
            {list.map((t) => {
              const id = str(t.Id);
              const running = t.State === 'Running';
              const last = t.LastExecutionResult as Obj | undefined;
              return (
                <div key={id} className="py-3 space-y-1.5">
                  <div className="flex items-center justify-between gap-3">
                    <div className="min-w-0">
                      <div className="text-sm font-semibold text-[#F4F5F7]">{str(t.Name, id)}</div>
                      <div className="text-[11px] text-[#9CA3B2]">
                        {running ? `Running · ${Math.round(num(t.CurrentProgressPercentage))}%` : last ? `Last run ${ago(last.EndTimeUtc)} · ${str(last.Status) === 'Completed' ? 'finished' : str(last.Status).toLowerCase()}` : 'Never run'}
                      </div>
                    </div>
                    <Btn small onClick={async () => { await (running ? ipc.adminStopTask(id) : ipc.adminRunTask(id)).catch(failed(running ? 'stop it' : 'start it')); onChanged(); }}>
                      {running ? <><Square className="w-3 h-3" /> Stop</> : <><Play className="w-3 h-3" /> Run now</>}
                    </Btn>
                  </div>
                  {running && <Bar fraction={num(t.CurrentProgressPercentage) / 100} tone="#22D3EE" />}
                  {last && str(last.Status) === 'Failed' && <div className="text-[11px] text-rose-300">Last run failed{last.ErrorMessage ? `: ${str(last.ErrorMessage)}` : ''}</div>}
                </div>
              );
            })}
          </div>
        </Card>
      ))}
    </div>
  );
}

// ---------------------------------------------------------------- Activity

export function ActivityPanel() {
  const [items, setItems] = useState<Obj[]>([]);
  const [total, setTotal] = useState(0);
  const [filter, setFilter] = useState('');
  const load = async (start: number) => {
    const page = await ipc.adminActivityPage(start, 60).catch(() => ({ Items: [], TotalRecordCount: 0 }) as Obj);
    const got = (page.Items as Obj[] | undefined) ?? [];
    setItems((old) => (start === 0 ? got : [...old, ...got]));
    setTotal(num(page.TotalRecordCount));
  };
  useEffect(() => { load(0); }, []);
  const style = (e: Obj): [string, string] => {
    const t = str(e.Type), sev = str(e.Severity);
    if (sev === 'Error' || /Fail/.test(t)) return ['⚠️', '#F43F5E'];
    if (sev === 'Warning') return ['⚠️', '#F59E0B'];
    if (/Playback/.test(t)) return ['▶️', '#34D399'];
    if (/Authentication|Session/.test(t)) return ['🔑', '#38BDF8'];
    if (/User/.test(t)) return ['👤', '#A78BFA'];
    if (/Plugin|Package/.test(t)) return ['🧩', '#F472B6'];
    if (/Task/.test(t)) return ['⚙️', '#22D3EE'];
    return ['•', '#9CA3B2'];
  };
  const shown = items.filter((e) => !filter || `${str(e.Name)} ${str(e.ShortOverview)}`.toLowerCase().includes(filter.toLowerCase()));
  return (
    <div className="space-y-4">
      <input value={filter} onChange={(e) => setFilter(e.target.value)} placeholder="Filter (a name, a title, 'failed'…)" className={`w-full max-w-md ${field}`} />
      <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
        {shown.length === 0 && <Empty>No activity yet.</Empty>}
        {shown.map((e) => {
          const [icon, tone] = style(e);
          return (
            <div key={str(e.Id)} className="p-3.5 flex items-start gap-3">
              <span className="w-6 text-center" style={{ color: tone }}>{icon}</span>
              <div className="min-w-0 flex-1">
                <div className="text-sm text-[#F4F5F7]">{str(e.Name)}</div>
                {e.ShortOverview ? <div className="text-[11px] text-[#9CA3B2]">{str(e.ShortOverview)}</div> : null}
              </div>
              <span className="text-[11px] text-[#9CA3B2] shrink-0" title={str(e.Date)}>{ago(e.Date)}</span>
            </div>
          );
        })}
      </div>
      {items.length < total && <Btn onClick={() => load(items.length)}>Load more</Btn>}
    </div>
  );
}

// ---------------------------------------------------------------- Logs

export function LogsPanel() {
  const [files, setFiles] = useState<Obj[]>([]);
  const [open, setOpen] = useState<string | null>(null);
  const [text, setText] = useState('');
  const [find, setFind] = useState('');
  const [onlyProblems, setOnlyProblems] = useState(false);
  const endRef = useRef<HTMLDivElement>(null);
  useEffect(() => { ipc.adminServerLogs().then((f) => setFiles([...f].sort((a, b) => str(b.DateModified).localeCompare(str(a.DateModified))))).catch(() => {}); }, []);
  useEffect(() => {
    if (!open) return;
    setText('Loading…');
    ipc.adminServerLogText(open).then((t) => { setText(t); setTimeout(() => endRef.current?.parentElement?.scrollTo({ top: 1e9 }), 50); }).catch((e) => setText(String(e)));
  }, [open]);
  if (!open) {
    return (
      <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
        {files.length === 0 && <Empty>No log files.</Empty>}
        {files.map((f) => (
          <button key={str(f.Name)} type="button" onClick={() => setOpen(str(f.Name))} className="w-full p-3.5 flex justify-between text-left hover:bg-white/[0.03]">
            <span className="text-sm text-[#F4F5F7]">{str(f.Name)}</span>
            <span className="text-[11px] text-[#9CA3B2]">{bytes(num(f.Size))} · {ago(f.DateModified)}</span>
          </button>
        ))}
      </div>
    );
  }
  const lines = text.split(/\r?\n/);
  const isErr = (l: string) => /\[(ERR|FTL)\]|Error|Exception/.test(l);
  const isWarn = (l: string) => /\[WRN\]/.test(l);
  const shown = lines.filter((l) => (!onlyProblems || isErr(l) || isWarn(l)) && (!find || l.toLowerCase().includes(find.toLowerCase())));
  const problems = lines.filter((l) => isErr(l)).length;
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" onClick={() => setOpen(null)} className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7] flex items-center gap-1"><ChevronLeft className="w-3.5 h-3.5" /> All logs</button>
        <span className="text-sm font-semibold text-[#F4F5F7]">{open}</span>
        <span className="text-xs text-rose-300">{problems > 0 ? `${problems} error ${problems === 1 ? 'line' : 'lines'}` : ''}</span>
        <div className="flex-1" />
        <input value={find} onChange={(e) => setFind(e.target.value)} placeholder="Search the log…" className={`w-64 ${field}`} />
        <Btn small onClick={() => setOnlyProblems((v) => !v)}>{onlyProblems ? 'Show everything' : 'Only errors & warnings'}</Btn>
      </div>
      <div className="rounded-[14px] bg-black/40 border border-white/[0.08] p-3 h-[62vh] overflow-auto hf-scroll font-mono text-[11px] leading-relaxed">
        {shown.map((l, i) => (
          <div key={i} className={`whitespace-pre-wrap ${isErr(l) ? 'text-rose-300' : isWarn(l) ? 'text-amber-200' : 'text-[#C9CED8]'}`}>{l}</div>
        ))}
        <div ref={endRef} />
      </div>
    </div>
  );
}

// ---------------------------------------------------------------- Feedback

export function FeedbackPanel({ onCount }: { onCount: (n: number) => void }) {
  const [list, setList] = useState<Obj[] | null>(null);
  const [showDone, setShowDone] = useState(false);
  const load = () => ipc.adminFeedback().then((l) => { setList(l); onCount(l.filter((x) => !x.Done).length); }).catch(() => setList([]));
  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  if (list === null) return <Empty>Loading feedback…</Empty>;
  const shown = list.filter((f) => showDone || !f.Done);
  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <div className="text-xs text-[#9CA3B2]">What people sent with Send feedback in the Huefin apps (kept by the Huefin DJ plugin).</div>
        <Btn small onClick={() => setShowDone((v) => !v)}>{showDone ? 'Hide done' : `Show done (${list.filter((f) => f.Done).length})`}</Btn>
      </div>
      {shown.length === 0 && <Empty>{list.length === 0 ? 'No feedback yet (or the Huefin DJ plugin is not installed).' : 'All caught up.'}</Empty>}
      <div className="grid gap-3 xl:grid-cols-2">
        {shown.map((f) => (
          <div key={str(f.Id)} className={`rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4 space-y-2 ${f.Done ? 'opacity-55' : ''}`}>
            <div className="flex items-start justify-between gap-3">
              <div className="text-xs text-[#9CA3B2]">
                <span className="text-[#F4F5F7] font-semibold">{str(f.UserName, 'Someone')}</span>
                {' · '}{[str(f.App), f.Version ? `v${str(f.Version)}` : '', str(f.Device), str(f.Screen)].filter(Boolean).join(' · ')}
                {' · '}{ago(f.Date)}
              </div>
              <Btn small onClick={() => ipc.adminFeedbackDone(str(f.Id), !f.Done).then(load).catch(failed('update it'))}>
                <Check className="w-3 h-3" /> {f.Done ? 'Not done' : 'Done'}
              </Btn>
            </div>
            <div className="text-sm text-[#F4F5F7] whitespace-pre-wrap">{str(f.Text)}</div>
          </div>
        ))}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------- System

export function SystemPanel({ info, devices, plugins, onChanged }: { info: Obj; devices: Obj[]; plugins: Obj[]; onChanged: () => void }) {
  const { session } = useAppStore();
  const [code, setCode] = useState('');
  const [config, setConfig] = useState<Obj>({});
  useEffect(() => { ipc.adminServerConfiguration().then(setConfig).catch(() => {}); }, []);
  const base = session?.activeUrl ?? '';
  return (
    <div className="grid gap-5 xl:grid-cols-2">
      <div className="space-y-5">
        <Card title="Server" icon={<Cpu className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />}
          action={base ? <Btn small onClick={() => ipc.openInBrowser(`${base.replace(/\/$/, '')}/web/#/dashboard`).catch(failed('open it'))}><ExternalLink className="w-3 h-3" /> Full Jellyfin dashboard</Btn> : undefined}>
          {([
            ['Name', info.ServerName], ['Version', info.Version], ['System', `${str(info.OperatingSystemDisplayName ?? info.OperatingSystem)} ${str(info.SystemArchitecture)}`],
            ['Address', base], ['Metadata folder', config.MetadataPath], ['Cache folder', config.CachePath], ['Server ID', info.Id],
          ] as const).filter(([, v]) => v).map(([k, v]) => (
            <div key={k} className="flex justify-between gap-4 text-xs"><span className="text-[#9CA3B2]">{k}</span><span className="text-[#F4F5F7] text-right break-all">{str(v)}</span></div>
          ))}
        </Card>

        <Card title="Quick Connect" icon={<KeyRound className="w-4 h-4 text-amber-300" />}>
          <div className="text-xs text-[#9CA3B2]">A TV or another device shows a six-character code on its sign-in screen. Enter it here to sign it in as you.</div>
          <form onSubmit={async (e) => { e.preventDefault(); await ipc.adminQuickConnect(code).then(() => { notice('Signed in', 'That device is signed in now.'); setCode(''); }).catch(failed('approve that code')); }} className="flex gap-2">
            <input value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} placeholder="Code" maxLength={8} className={`w-40 tracking-[0.3em] font-mono ${field}`} />
            <Btn primary>Approve</Btn>
          </form>
        </Card>

        <Card title={`Plugins (${plugins.length})`} icon={<Plug className="w-4 h-4 text-pink-300" />}>
          <div className="divide-y divide-white/[0.06]">
            {plugins.map((p) => {
              const enabled = str(p.Status) !== 'Disabled';
              return (
                <div key={`${str(p.Id)}-${str(p.Version)}`} className="py-1">
                  <Toggle label={`${str(p.Name, 'Plugin')} · v${str(p.Version)}`} hint={str(p.Status) === 'Restart' ? 'Restart the server to finish' : str(p.Description).slice(0, 90) || undefined}
                    value={enabled}
                    onChange={(v) => ipc.adminSetPluginEnabled(str(p.Id), str(p.Version), v).then(() => { notice('Plugin', `${str(p.Name)} will be ${v ? 'on' : 'off'} after a server restart.`); onChanged(); }).catch(failed('change it'))} />
                </div>
              );
            })}
          </div>
        </Card>
      </div>

      <Card title={`Devices (${devices.length})`} icon={<Smartphone className="w-4 h-4 text-sky-300" />}>
        <div className="divide-y divide-white/[0.06]">
          {devices.map((d) => (
            <div key={str(d.Id)} className="py-2.5 flex items-center justify-between gap-3">
              <div className="min-w-0">
                <div className="text-sm text-[#F4F5F7] truncate">{str(d.Name, 'Device')}</div>
                <div className="text-[11px] text-[#9CA3B2]">{[str(d.AppName), d.AppVersion ? `v${str(d.AppVersion)}` : '', str(d.LastUserName), ago(d.DateLastActivity)].filter(Boolean).join(' · ')}</div>
              </div>
              <ConfirmBtn small confirmText="Sign it out?" onConfirm={() => ipc.adminDeleteDevice(str(d.Id)).then(onChanged).catch(failed('sign it out'))}>
                <Trash2 className="w-3 h-3" /> Sign out
              </ConfirmBtn>
            </div>
          ))}
        </div>
      </Card>
    </div>
  );
}

