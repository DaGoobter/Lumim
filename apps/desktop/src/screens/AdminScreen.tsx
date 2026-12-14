import { useEffect, useState } from 'react';
import {
  Activity,
  Edit3,
  HardDrive,
  Pause,
  Play,
  RefreshCw,
  Send,
  Shield,
  Square,
  Trash2,
} from 'lucide-react';
import { ipc } from '../ipc/bridge';
import { useAppStore } from '../state/useAppStore';
import { AdminRequests } from '../components/AdminRequests';
import { MetadataEditor } from '../components/MetadataEditor';

type AdminTab = 'overview' | 'requests' | 'sessions' | 'reporting' | 'tasks' | 'users' | 'metadata' | 'system';

export function AdminScreen() {
  const { appearance, pushNotice } = useAppStore();
  const [tab, setTab] = useState<AdminTab>('overview');
  const [waiting, setWaiting] = useState(0);
  const [info, setInfo] = useState<Record<string, unknown>>({});
  const [counts, setCounts] = useState<Record<string, unknown>>({});
  const [sessions, setSessions] = useState<Array<Record<string, unknown>>>([]);
  const [tasks, setTasks] = useState<Array<Record<string, unknown>>>([]);
  const [users, setUsers] = useState<Array<Record<string, unknown>>>([]);
  const [devices, setDevices] = useState<Array<Record<string, unknown>>>([]);
  const [plugins, setPlugins] = useState<Array<Record<string, unknown>>>([]);
  const [reporting, setReporting] = useState<{
    available: boolean;
    dailyHours: Array<{ day: string; hours: number }>;
    methods: Array<{ PlaybackMethod: string; plays: number }>;
    topUsers: Array<{ UserId: string; plays: number; hours: number }>;
    topTitles: Array<{ ItemName: string; ItemType: string; plays: number }>;
  } | null>(null);
  const [msgMap, setMsgMap] = useState<Record<string, string>>({});

  // Metadata Editor state
  const [metaItemId, setMetaItemId] = useState('');
  const [metaOpen, setMetaOpen] = useState(false);
  const [oldMeta, setOldMeta] = useState<Record<string, unknown> | null>(null);
  const [metaName, setMetaName] = useState('');
  const [metaYear, setMetaYear] = useState('');
  const [metaOverview, setMetaOverview] = useState('');
  const [metaRating, setMetaRating] = useState('');

  const refresh = async () => {
    const [sv, ct, ss, ts, us, dv, pl, rep] = await Promise.all([
      ipc.adminServerInfo().catch(() => ({})),
      ipc.adminItemCounts().catch(() => ({})),
      ipc.adminSessions().catch(() => []),
      ipc.adminScheduledTasks().catch(() => []),
      ipc.adminUsers().catch(() => []),
      ipc.adminDevices().catch(() => ({})),
      ipc.adminPlugins().catch(() => []),
      ipc.adminPlaybackReporting().catch(() => null),
    ]);
    setInfo(sv);
    setCounts(ct);
    setSessions(ss);
    setTasks(ts);
    setUsers(us);
    setDevices(((dv as { Items?: Array<Record<string, unknown>> }).Items ?? []));
    setPlugins(pl);
    setReporting(rep);
  };

  useEffect(() => {
    refresh();
  }, []);

  const loadMetadataItem = async () => {
    const raw = await ipc.metaRawItem(metaItemId.trim());
    setOldMeta(raw);
    setMetaName(String(raw.Name ?? raw.name ?? ''));
    setMetaYear(String(raw.ProductionYear ?? raw.productionYear ?? ''));
    setMetaOverview(String(raw.Overview ?? raw.overview ?? ''));
    setMetaRating(String(raw.OfficialRating ?? raw.officialRating ?? ''));
  };

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-2.5">
          <Shield className="w-5 h-5" style={{ color: 'var(--hf-accent)' }} />
          <div>
            <h1 className="text-2xl font-bold text-[#F4F5F7]">Server Admin & Metadata</h1>
            <p className="text-xs text-[#9CA3B2]">
              {String(info.ServerName ?? 'Jellyfin Server')} · v{String(info.Version ?? '10.10')}
            </p>
          </div>
        </div>

        <div className="hf-segmented flex-wrap">
          {(
            [
              ['overview', 'Overview'],
              ['requests', waiting > 0 ? `Requests (${waiting})` : 'Requests'],
              ['sessions', `Sessions (${sessions.length})`],
              ['reporting', 'Analytics'],
              ['tasks', 'Tasks'],
              ['users', 'Users'],
              ['metadata', 'Metadata Editor'],
              ['system', 'System'],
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

      {tab === 'requests' && <AdminRequests onCount={setWaiting} />}

      {tab === 'overview' && (
        <div className="space-y-5">
          <div className="grid grid-cols-2 md:grid-cols-5 gap-4">
            {([
              ['Movies', counts.MovieCount ?? 0],
              ['Series', counts.SeriesCount ?? 0],
              ['Episodes', counts.EpisodeCount ?? 0],
              ['Songs', counts.SongCount ?? 0],
              ['Books', counts.BookCount ?? 0],
            ] as const).map(([label, val]) => (
              <div key={label} className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4">
                <div className="text-xs text-[#9CA3B2]">{label}</div>
                <div className="text-2xl font-bold tabular mt-1 text-[#F4F5F7]">{String(val)}</div>
              </div>
            ))}
          </div>

          <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 flex flex-wrap items-center justify-between gap-4">
            <div className="flex items-center gap-3">
              <HardDrive className="w-5 h-5" style={{ color: 'var(--hf-accent)' }} />
              <div>
                <div className="text-sm font-semibold text-[#F4F5F7]">Library Maintenance</div>
                <div className="text-xs text-[#9CA3B2]">Scan all virtual folders for new media & artwork</div>
              </div>
            </div>
            <button
              type="button"
              onClick={async () => {
                await ipc.adminScanLibraries();
                pushNotice('Admin', 'Triggered library scan across all folders.');
              }}
              className="px-4 py-2 rounded-full text-xs font-semibold flex items-center gap-1.5"
              style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
            >
              <RefreshCw className="w-3.5 h-3.5" />
              <span>Scan All Libraries</span>
            </button>
          </div>
        </div>
      )}

      {tab === 'sessions' && (
        <div className="space-y-3">
          {sessions.length === 0 ? (
            <div className="text-sm text-[#9CA3B2] py-10 text-center">No active playback sessions.</div>
          ) : (
            sessions.map((s) => {
              const sid = String(s.Id ?? '');
              const nowPlaying = s.NowPlayingItem as Record<string, unknown> | undefined;
              const playState = s.PlayState as Record<string, unknown> | undefined;
              return (
                <div
                  key={sid}
                  className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-4 space-y-3"
                >
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div>
                      <div className="text-sm font-semibold text-[#F4F5F7]">
                        {String(s.UserName ?? 'User')} · {String(s.DeviceName ?? 'Device')}
                      </div>
                      <div className="text-xs text-[#9CA3B2]">
                        {String(s.Client ?? '')}
                        {nowPlaying ? ` · Playing ${String(nowPlaying.Name ?? '')} (${String(playState?.PlayMethod ?? '')})` : ''}
                      </div>
                    </div>
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        onClick={() => ipc.adminRemotePlaystate(sid, playState?.IsPaused ? 'Unpause' : 'Pause')}
                        className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
                        aria-label="Play or pause remote session"
                      >
                        {playState?.IsPaused ? <Play className="w-3.5 h-3.5" /> : <Pause className="w-3.5 h-3.5" />}
                      </button>
                      <button
                        type="button"
                        onClick={() => ipc.adminRemotePlaystate(sid, 'Stop')}
                        className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
                        aria-label="Stop remote session"
                      >
                        <Square className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  </div>
                  <form
                    onSubmit={async (e) => {
                      e.preventDefault();
                      const text = (msgMap[sid] ?? '').trim();
                      if (!text) return;
                      await ipc.adminSendMessage(sid, 'Admin Notice', text);
                      setMsgMap({ ...msgMap, [sid]: '' });
                      pushNotice('Sent', `Displayed message on ${String(s.DeviceName ?? sid)}`);
                    }}
                    className="flex gap-2"
                  >
                    <input
                      type="text"
                      value={msgMap[sid] ?? ''}
                      onChange={(e) => setMsgMap({ ...msgMap, [sid]: e.target.value })}
                      placeholder="Send on-screen message to this device…"
                      className="flex-1 rounded-[10px] bg-white/[0.06] border border-white/10 px-3 py-1.5 text-xs text-[#F4F5F7]"
                    />
                    <button
                      type="submit"
                      className="glass-control px-3 py-1.5 rounded-[10px] text-xs flex items-center gap-1"
                    >
                      <Send className="w-3 h-3" />
                      <span>Send</span>
                    </button>
                  </form>
                </div>
              );
            })
          )}
        </div>
      )}

      {tab === 'reporting' && (
        <div className="space-y-4">
          {!reporting?.available ? (
            <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-6 text-xs text-[#9CA3B2]">
              Install the Jellyfin Playback Reporting plugin to unlock 14-day watch hours and top client stats.
            </div>
          ) : (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3">
                <div className="flex items-center gap-2 text-sm font-semibold text-[#F4F5F7]">
                  <Activity className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
                  <span>14-Day Daily Hours</span>
                </div>
                <div className="space-y-1.5">
                  {reporting.dailyHours.map((d) => (
                    <div key={d.day} className="flex items-center gap-3 text-xs tabular">
                      <span className="w-16 text-[#9CA3B2]">{d.day}</span>
                      <div className="flex-1 h-2 rounded-full bg-white/10 overflow-hidden">
                        <div
                          className="h-full rounded-full"
                          style={{ width: `${Math.min(100, d.hours * 18)}%`, background: 'var(--hf-accent)' }}
                        />
                      </div>
                      <span className="w-10 text-right text-[#F4F5F7]">{d.hours}h</span>
                    </div>
                  ))}
                </div>
              </div>
              <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3">
                <div className="text-sm font-semibold text-[#F4F5F7]">Playback Methods (30d)</div>
                {reporting.methods.map((m) => (
                  <div key={m.PlaybackMethod} className="flex justify-between text-xs py-1">
                    <span className="text-[#9CA3B2]">{m.PlaybackMethod}</span>
                    <span className="text-[#F4F5F7] font-semibold tabular">{m.plays} plays</span>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      )}

      {tab === 'tasks' && (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
          {tasks.map((t) => {
            const id = String(t.Id ?? '');
            const running = t.State === 'Running';
            return (
              <div key={id} className="p-4 flex items-center justify-between gap-4">
                <div>
                  <div className="text-sm font-semibold text-[#F4F5F7]">{String(t.Name ?? id)}</div>
                  <div className="text-xs text-[#9CA3B2]">{String(t.State ?? 'Idle')} · {String(t.Category ?? '')}</div>
                </div>
                <button
                  type="button"
                  onClick={async () => {
                    if (running) await ipc.adminStopTask(id);
                    else await ipc.adminRunTask(id);
                    await refresh();
                  }}
                  className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold text-[#F4F5F7]"
                >
                  {running ? 'Stop' : 'Run Now'}
                </button>
              </div>
            );
          })}
        </div>
      )}

      {tab === 'users' && (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] divide-y divide-white/[0.06]">
          {users.map((u) => {
            const policy = (u.Policy as Record<string, unknown>) ?? {};
            const isAdm = Boolean(policy.IsAdministrator);
            return (
              <div key={String(u.Id ?? '')} className="p-4 flex items-center justify-between gap-4">
                <div>
                  <div className="text-sm font-semibold text-[#F4F5F7]">{String(u.Name ?? 'User')}</div>
                  <div className="text-xs text-[#9CA3B2]">{isAdm ? 'Administrator' : 'Standard User'}</div>
                </div>
                <button
                  type="button"
                  onClick={async () => {
                    await ipc.adminUpdateUserPolicy(String(u.Id ?? ''), {
                      ...policy,
                      IsAdministrator: !isAdm,
                    });
                    await refresh();
                  }}
                  className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold text-[#F4F5F7]"
                >
                  {isAdm ? 'Revoke Admin' : 'Make Admin'}
                </button>
              </div>
            );
          })}
        </div>
      )}

      {tab === 'metadata' && (
        <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 max-w-2xl space-y-4">
          <div className="flex items-center gap-2 text-sm font-semibold text-[#F4F5F7]">
            <Edit3 className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
            <span>Minimal-Diff Metadata Editor</span>
          </div>
          <div className="flex gap-2">
            <input
              type="text"
              value={metaItemId}
              onChange={(e) => setMetaItemId(e.target.value)}
              placeholder="Jellyfin Item ID"
              className="flex-1 rounded-[10px] bg-white/[0.07] border border-white/15 px-3 py-2 text-xs text-[#F4F5F7]"
            />
            <button
              type="button"
              onClick={() => { if (metaItemId.trim()) { setMetaOpen(true); loadMetadataItem().catch(() => {}); } }}
              className="glass-control px-4 py-2 rounded-[10px] text-xs font-semibold"
            >
              Open Editor
            </button>
          </div>
          <div className="text-xs text-[#9CA3B2]">
            Tip: open any title and press Edit Metadata on its page — no ID needed.
          </div>
          {metaOpen && <MetadataEditor itemId={metaItemId.trim()} onClose={() => setMetaOpen(false)} />}
          <div className="hidden">
          </div>
          {oldMeta && (
            <form
              onSubmit={async (e) => {
                e.preventDefault();
                await ipc.metaSaveDiff(
                  metaItemId,
                  {
                    Name: oldMeta.Name ?? '',
                    ProductionYear: oldMeta.ProductionYear ?? null,
                    Overview: oldMeta.Overview ?? '',
                    OfficialRating: oldMeta.OfficialRating ?? '',
                  },
                  {
                    Name: metaName,
                    ProductionYear: metaYear ? Number(metaYear) : null,
                    Overview: metaOverview,
                    OfficialRating: metaRating,
                  },
                );
                pushNotice('Metadata Editor', 'Saved modified metadata fields.');
              }}
              className="space-y-3 pt-2"
            >
              <input
                type="text"
                value={metaName}
                onChange={(e) => setMetaName(e.target.value)}
                placeholder="Title"
                className="w-full rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-xs text-[#F4F5F7]"
              />
              <div className="grid grid-cols-2 gap-3">
                <input
                  type="text"
                  value={metaYear}
                  onChange={(e) => setMetaYear(e.target.value)}
                  placeholder="Production Year"
                  className="rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-xs text-[#F4F5F7]"
                />
                <input
                  type="text"
                  value={metaRating}
                  onChange={(e) => setMetaRating(e.target.value)}
                  placeholder="Official Rating (PG-13)"
                  className="rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-xs text-[#F4F5F7]"
                />
              </div>
              <textarea
                rows={4}
                value={metaOverview}
                onChange={(e) => setMetaOverview(e.target.value)}
                placeholder="Overview"
                className="w-full rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-xs text-[#F4F5F7]"
              />
              <button
                type="submit"
                className="px-4 py-2 rounded-full text-xs font-semibold"
                style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
              >
                Save Minimal Patch
              </button>
            </form>
          )}
        </div>
      )}

      {tab === 'system' && (
        <div className="space-y-4">
          <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3">
            <div className="text-sm font-semibold text-[#F4F5F7]">Connected Devices ({devices.length})</div>
            {devices.map((d) => (
              <div key={String(d.Id ?? '')} className="flex items-center justify-between text-xs py-1">
                <span>
                  {String(d.Name ?? 'Device')} · {String(d.AppName ?? '')} ({String(d.LastUserName ?? '')})
                </span>
                <button
                  type="button"
                  onClick={async () => {
                    await ipc.adminDeleteDevice(String(d.Id ?? ''));
                    await refresh();
                  }}
                  className="text-rose-400 hover:text-rose-300"
                  aria-label="Revoke device"
                >
                  <Trash2 className="w-3.5 h-3.5" />
                </button>
              </div>
            ))}
          </div>
          <div className="rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-2">
            <div className="text-sm font-semibold text-[#F4F5F7]">Installed Plugins ({plugins.length})</div>
            {plugins.map((p, i) => (
              <div key={i} className="text-xs text-[#9CA3B2]">
                {String(p.Name ?? 'Plugin')} · v{String(p.Version ?? '')}
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
}
