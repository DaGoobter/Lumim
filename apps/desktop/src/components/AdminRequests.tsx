import { useEffect, useState } from 'react';
import { Check, Loader2, X } from 'lucide-react';
import { ipc, isTauri } from '../ipc/bridge';
import type { SeerrRequestItem } from '../ipc/types';

/** Seerr permission bits that allow approving requests: Admin (2) or Manage Requests (16). */
export const canManageRequests = (permissions?: number) => ((permissions ?? 0) & (2 | 16)) !== 0;

type Row = SeerrRequestItem & { title?: string; posterPath?: string };

const ago = (iso?: string) => {
  if (!iso) return '';
  const m = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
  if (m < 1) return 'just now';
  if (m < 60) return `${m}m ago`;
  if (m < 1440) return `${Math.round(m / 60)}h ago`;
  return `${Math.round(m / 1440)}d ago`;
};

const stateText = (r: SeerrRequestItem) =>
  r.status === 3 ? 'Declined' : r.media?.status === 5 ? 'Ready to watch' : r.media?.status === 4 ? 'Partly available' : 'Approved · downloading';

async function withTitles(list: SeerrRequestItem[]): Promise<Row[]> {
  return Promise.all(
    list.map(async (r) => {
      const type = r.media?.mediaType ?? r.type ?? 'movie';
      const id = r.media?.tmdbId;
      if (!id) return r;
      const d = await ipc.seerrDetails(type, id).catch(() => null);
      return { ...r, title: d?.title ?? d?.name, posterPath: d?.posterPath };
    }),
  );
}

/** Requests waiting for approval, in the Server Dashboard: approve or decline without leaving Huefin. */
export function AdminRequests({ onCount }: { onCount?: (n: number) => void }) {
  const [state, setState] = useState<'loading' | 'none' | 'noperm' | 'ready'>('loading');
  const [pending, setPending] = useState<Row[]>([]);
  const [recent, setRecent] = useState<Row[]>([]);
  const [busy, setBusy] = useState<number[]>([]);

  const load = async () => {
    const s = await ipc.seerrSnapshot().catch(() => null);
    if (!s?.address || !s.sessionCookie) return setState('none');
    if (!canManageRequests(s.user?.permissions)) return setState('noperm');
    const all = await ipc.seerrRequests().catch(() => [] as SeerrRequestItem[]);
    const p = all.filter((r) => r.status === 1);
    onCount?.(p.length);
    setPending(await withTitles(p));
    setRecent(await withTitles(all.filter((r) => r.status === 2).slice(0, 6)));
    setState('ready');
  };
  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const act = async (r: Row, approve: boolean) => {
    setBusy((b) => [...b, r.id]);
    await (approve ? ipc.seerrApprove(r.id) : ipc.seerrDecline(r.id)).catch(() => {});
    setBusy((b) => b.filter((x) => x !== r.id));
    await load();
    rememberPending(pending.length - 1);
  };

  const row = (r: Row, actions: boolean) => {
    const tv = (r.media?.mediaType ?? r.type) === 'tv';
    const seasons = (r.seasons ?? []).map((s) => s.seasonNumber).filter((n): n is number => n != null).sort((a, b) => a - b);
    const parts = [
      tv ? 'Show' : 'Movie',
      tv ? (seasons.length === 0 ? 'All seasons' : seasons.length === 1 ? `Season ${seasons[0]}` : `Seasons ${seasons.join(', ')}`) : null,
      r.requestedBy?.displayName || r.requestedBy?.jellyfinUsername ? `Asked by ${r.requestedBy?.displayName || r.requestedBy?.jellyfinUsername}` : null,
      ago(r.createdAt) || null,
    ].filter(Boolean);
    return (
      <div key={r.id} className="flex items-center gap-4 rounded-[16px] bg-[#12141A] border border-white/[0.08] p-3">
        <div className="w-12 h-[72px] rounded-lg overflow-hidden bg-white/[0.06] shrink-0">
          {r.posterPath && <img src={`https://image.tmdb.org/t/p/w185${r.posterPath}`} alt="" className="w-full h-full object-cover" />}
        </div>
        <div className="flex-1 min-w-0">
          <div className="text-sm font-semibold text-[#F4F5F7] truncate">{r.title ?? '…'}</div>
          <div className="text-xs text-[#9CA3B2] mt-0.5">{parts.join(' · ')}</div>
          {!actions && <div className="text-xs font-semibold mt-1" style={{ color: '#4CC99B' }}>{stateText(r)}</div>}
        </div>
        {actions &&
          (busy.includes(r.id) ? (
            <Loader2 className="w-5 h-5 animate-spin text-[#9CA3B2]" />
          ) : (
            <div className="flex items-center gap-2">
              <button type="button" onClick={() => act(r, true)} aria-label={`Approve ${r.title ?? 'request'}`}
                className="px-4 py-2 rounded-full text-xs font-bold flex items-center gap-1.5 bg-[#4CC99B] text-[#090A0D]">
                <Check className="w-3.5 h-3.5" /> Approve
              </button>
              <button type="button" onClick={() => act(r, false)} aria-label={`Decline ${r.title ?? 'request'}`}
                className="px-4 py-2 rounded-full text-xs font-semibold flex items-center gap-1.5 border border-white/20 text-[#F4F5F7] hover:bg-white/10">
                <X className="w-3.5 h-3.5" /> Decline
              </button>
            </div>
          ))}
      </div>
    );
  };

  if (state === 'loading') return <div className="text-sm text-[#9CA3B2]">Loading requests…</div>;
  if (state === 'none')
    return <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-5 text-sm text-[#9CA3B2]">Connect requests (Requests → sign in to Seerr) to approve and decline them here.</div>;
  if (state === 'noperm')
    return <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-5 text-sm text-[#9CA3B2]">Your requests account can't approve requests. Give it the Manage Requests permission in Seerr.</div>;
  return (
    <div className="space-y-3">
      {pending.length === 0 ? (
        <div className="rounded-[16px] bg-[#12141A] border border-white/[0.08] p-5">
          <div className="text-sm font-semibold text-[#F4F5F7]">All caught up</div>
          <div className="text-xs text-[#9CA3B2]">No requests are waiting for approval.</div>
        </div>
      ) : (
        pending.map((r) => row(r, true))
      )}
      {recent.length > 0 && (
        <>
          <div className="text-xs font-bold tracking-wider text-[#9CA3B2] pt-3">RECENTLY APPROVED</div>
          {recent.map((r) => row(r, false))}
        </>
      )}
    </div>
  );
}

const SEEN_KEY = 'huefin.requests.notifiedPending';
const rememberPending = (n: number) => { try { localStorage.setItem(SEEN_KEY, String(Math.max(0, n))); } catch { /* ignore */ } };

/**
 * Every 5 minutes, for people who can approve requests: when new ones come in, a notice in Huefin (when it's in
 * front) or a Windows notification (when it's in the background).
 */
export function startRequestWatcher(pushNotice: (title: string, message: string) => void): () => void {
  let stopped = false;
  const check = async () => {
    const s = await ipc.seerrSnapshot().catch(() => null);
    if (!s?.address || !s.sessionCookie || !canManageRequests(s.user?.permissions)) return;
    const all = await ipc.seerrRequests().catch(() => null);
    if (!all || stopped) return;
    const count = all.filter((r) => r.status === 1).length;
    const last = Number(localStorage.getItem(SEEN_KEY) ?? '0') || 0;
    rememberPending(count);
    if (count <= last) return;
    const n = count - last;
    const title = n === 1 ? 'New request' : `${n} new requests`;
    const body = count === 1 ? '1 request is waiting for your approval.' : `${count} requests are waiting for your approval.`;
    if (document.hasFocus() || !isTauri()) return pushNotice(title, body);
    try {
      const notif = await import('@tauri-apps/plugin-notification');
      let ok = await notif.isPermissionGranted();
      if (!ok) ok = (await notif.requestPermission()) === 'granted';
      if (ok) notif.sendNotification({ title, body });
      else pushNotice(title, body);
    } catch {
      pushNotice(title, body);
    }
  };
  const first = setTimeout(check, 8000);
  const every = setInterval(check, 5 * 60_000);
  return () => { stopped = true; clearTimeout(first); clearInterval(every); };
}
