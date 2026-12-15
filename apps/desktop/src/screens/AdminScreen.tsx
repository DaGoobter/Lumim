import { useCallback, useEffect, useRef, useState } from 'react';
import { RefreshCw, Shield } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import { useAppStore } from '../state/useAppStore';
import { AdminRequests } from '../components/AdminRequests';
import { ago, type Obj } from '../components/admin/AdminKit';
import {
  ActivityPanel,
  FeedbackPanel,
  LibrariesPanel,
  LogsPanel,
  OverviewPanel,
  type Reporting,
  SessionsPanel,
  SystemPanel,
  TasksPanel,
  UsersPanel,
} from '../components/admin/AdminPanels';

type AdminTab = 'overview' | 'requests' | 'sessions' | 'libraries' | 'users' | 'tasks' | 'activity' | 'logs' | 'feedback' | 'system';

/** Tabs that show things changing by the second (who's watching, task progress) refresh themselves. */
const LIVE: AdminTab[] = ['overview', 'sessions', 'tasks'];

export function AdminScreen() {
  const { appearance } = useAppStore();
  const [tab, setTab] = useState<AdminTab>('overview');
  const [waiting, setWaiting] = useState(0);
  const [newFeedback, setNewFeedback] = useState(0);
  const [info, setInfo] = useState<Obj>({});
  const [counts, setCounts] = useState<Obj>({});
  const [storage, setStorage] = useState<Obj>({});
  const [sessions, setSessions] = useState<Obj[]>([]);
  const [tasks, setTasks] = useState<Obj[]>([]);
  const [users, setUsers] = useState<Obj[]>([]);
  const [libraries, setLibraries] = useState<Obj[]>([]);
  const [devices, setDevices] = useState<Obj[]>([]);
  const [plugins, setPlugins] = useState<Obj[]>([]);
  const [reporting, setReporting] = useState<Reporting | null>(null);
  const [updated, setUpdated] = useState<Date | null>(null);
  const [busy, setBusy] = useState(false);
  const [, tick] = useState(0);

  /** Everything (the refresh button and first open). */
  const refresh = useCallback(async () => {
    setBusy(true);
    const [sv, ct, st, ss, ts, us, lb, dv, pl, rep] = await Promise.all([
      ipc.adminServerInfo().catch(() => ({})),
      ipc.adminItemCounts().catch(() => ({})),
      ipc.adminStorageInfo().catch(() => ({})),
      ipc.adminSessions().catch(() => []),
      ipc.adminScheduledTasks().catch(() => []),
      ipc.adminUsers().catch(() => []),
      ipc.adminLibraries().catch(() => []),
      ipc.adminDevices().catch(() => ({})),
      ipc.adminPlugins().catch(() => []),
      ipc.adminPlaybackReporting().catch(() => null),
    ]);
    setInfo(sv);
    setCounts(ct);
    setStorage(st);
    setSessions(ss);
    setTasks(ts);
    setUsers(us);
    setLibraries(lb);
    setDevices(((dv as { Items?: Obj[] }).Items ?? []));
    setPlugins(pl);
    setReporting(rep as Reporting | null);
    setUpdated(new Date());
    setBusy(false);
  }, []);

  /** Just the fast-changing parts, every few seconds while a live tab is open. */
  const live = useCallback(async () => {
    const [ss, ts] = await Promise.all([ipc.adminSessions().catch(() => null), ipc.adminScheduledTasks().catch(() => null)]);
    if (ss) setSessions(ss);
    if (ts) setTasks(ts);
    setUpdated(new Date());
  }, []);

  useEffect(() => {
    refresh();
    ipc.adminFeedback().then((l) => setNewFeedback(l.filter((x) => !x.Done).length)).catch(() => {});
  }, [refresh]);

  const liveRef = useRef(live);
  liveRef.current = live;
  useEffect(() => {
    if (!LIVE.includes(tab)) return;
    const id = window.setInterval(() => {
      if (!document.hidden) liveRef.current();
      tick((n) => n + 1);
    }, 5000);
    return () => window.clearInterval(id);
  }, [tab]);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';
  const playing = sessions.filter((s) => s.NowPlayingItem).length;
  const tabs: Array<[AdminTab, string]> = [
    ['overview', 'Overview'],
    ['requests', waiting > 0 ? `Requests (${waiting})` : 'Requests'],
    ['sessions', playing > 0 ? `Sessions (${playing})` : 'Sessions'],
    ['libraries', 'Libraries'],
    ['users', 'Users'],
    ['tasks', 'Tasks'],
    ['activity', 'Activity'],
    ['logs', 'Logs'],
    ['feedback', newFeedback > 0 ? `Feedback (${newFeedback})` : 'Feedback'],
    ['system', 'System'],
  ];

  return (
    <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-2.5">
          <Shield className="w-5 h-5" style={{ color: 'var(--hf-accent)' }} />
          <div>
            <h1 className="text-2xl font-bold text-[#F4F5F7]">Server Admin</h1>
            <p className="text-xs text-[#9CA3B2]">
              {String(info.ServerName ?? 'Jellyfin Server')}
              {info.Version ? ` · v${String(info.Version)}` : ''}
              {updated ? ` · updated ${ago(updated.toISOString())}` : ''}
              {LIVE.includes(tab) ? ' · live' : ''}
            </p>
          </div>
          <button
            type="button"
            onClick={() => refresh()}
            disabled={busy}
            className="glass-control ml-2 w-8 h-8 rounded-full flex items-center justify-center"
            aria-label="Refresh"
            title="Refresh"
          >
            <RefreshCw className={`w-3.5 h-3.5 text-[#F4F5F7] ${busy ? 'animate-spin' : ''}`} />
          </button>
        </div>

        <div className="hf-segmented flex-wrap">
          {tabs.map(([id, label]) => (
            <button key={id} type="button" onClick={() => setTab(id)} aria-pressed={tab === id} className="hf-seg-btn">
              {label}
            </button>
          ))}
        </div>
      </div>

      {tab === 'overview' && (
        <OverviewPanel info={info} counts={counts} sessions={sessions} tasks={tasks} storage={storage}
          reporting={reporting} users={users} onTab={(t) => setTab(t as AdminTab)} />
      )}
      {tab === 'requests' && <AdminRequests onCount={setWaiting} />}
      {tab === 'sessions' && <SessionsPanel sessions={sessions} />}
      {tab === 'libraries' && <LibrariesPanel libraries={libraries} />}
      {tab === 'users' && <UsersPanel users={users} libraries={libraries} onChanged={refresh} />}
      {tab === 'tasks' && <TasksPanel tasks={tasks} onChanged={live} />}
      {tab === 'activity' && <ActivityPanel />}
      {tab === 'logs' && <LogsPanel />}
      {tab === 'feedback' && <FeedbackPanel onCount={setNewFeedback} />}
      {tab === 'system' && <SystemPanel info={info} devices={devices} plugins={plugins} onChanged={refresh} />}
    </div>
  );
}
