import { useEffect, useRef, useState } from 'react';
import { Lock, Users, X } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import { useAppStore } from '../state/useAppStore';

export function PinGateModal({
  onUnlocked,
}: {
  onUnlocked: (key: string) => void;
}) {
  const { pinPromptAccount, setPinPromptAccount } = useAppStore();
  const dlgRef = useRef<HTMLDialogElement>(null);
  const [pin, setPin] = useState('');
  const [error, setError] = useState('');

  useEffect(() => {
    const dlg = dlgRef.current;
    if (!dlg) return;
    if (pinPromptAccount && !dlg.open) {
      setPin('');
      setError('');
      dlg.showModal();
    } else if (!pinPromptAccount && dlg.open) {
      dlg.close();
    }
  }, [pinPromptAccount]);

  const submitPin = async (value: string) => {
    if (!pinPromptAccount) return;
    const ok = await ipc.verifyProfilePin(pinPromptAccount.key, value);
    if (ok) {
      const k = pinPromptAccount.key;
      setPinPromptAccount(undefined);
      onUnlocked(k);
    } else {
      setError('Incorrect 4-digit PIN.');
      setPin('');
    }
  };

  return (
    <dialog
      ref={dlgRef}
      closedby="any"
      aria-labelledby="pin-title"
      onClose={() => setPinPromptAccount(undefined)}
      className="m-auto rounded-[22px] liquid-glass-strong p-6 w-[min(360px,calc(100%-32px))] text-[#F4F5F7] border border-white/15"
    >
      <div className="flex items-center justify-between mb-4">
        <div className="flex items-center gap-2">
          <Lock className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
          <h1 id="pin-title" className="text-base font-semibold">
            Unlock {pinPromptAccount?.name}
          </h1>
        </div>
        <button
          type="button"
          onClick={() => setPinPromptAccount(undefined)}
          className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#9CA3B2]"
          aria-label="Cancel PIN entry"
        >
          <X className="w-4 h-4" />
        </button>
      </div>

      <form
        onSubmit={(e) => {
          e.preventDefault();
          submitPin(pin);
        }}
        className="space-y-4"
      >
        <div>
          <label htmlFor="profile-pin-input" className="sr-only">
            4-digit profile PIN
          </label>
          <input
            id="profile-pin-input"
            type="password"
            inputMode="numeric"
            maxLength={4}
            autoFocus
            value={pin}
            onChange={(e) => {
              const v = e.target.value.replace(/\D/g, '').slice(0, 4);
              setPin(v);
              setError('');
              if (v.length === 4) submitPin(v);
            }}
            placeholder="••••"
            className="w-full text-center tracking-[0.6em] text-2xl font-bold rounded-[12px] bg-white/[0.07] border border-white/15 py-3 text-[#F4F5F7] focus:outline-none focus:border-white/40"
          />
          {error && <div className="text-xs text-rose-400 mt-2 text-center">{error}</div>}
        </div>
        <div className="flex justify-end gap-2">
          <button
            type="button"
            onClick={() => setPinPromptAccount(undefined)}
            className="glass-control px-4 py-2 rounded-full text-xs font-medium"
          >
            Cancel
          </button>
          <button
            type="submit"
            className="px-4 py-2 rounded-full text-xs font-semibold"
            style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
          >
            Unlock
          </button>
        </div>
      </form>
    </dialog>
  );
}

export function WatchTogetherModal() {
  const { watchTogetherItem, player, openWatchTogether, pushNotice } = useAppStore();
  const dlgRef = useRef<HTMLDialogElement>(null);
  const [groups, setGroups] = useState<Array<Record<string, unknown>>>([]);
  const [activeGroup, setActiveGroup] = useState<Record<string, unknown> | null>(null);
  const [offsetMs, setOffsetMs] = useState(0);
  const [newName, setNewName] = useState('');

  const refresh = async () => {
    const [st, list] = await Promise.all([ipc.syncplayStatus(), ipc.syncplayListGroups()]);
    setActiveGroup(st.group);
    setOffsetMs(st.clockOffsetMs);
    setGroups(list);
  };

  useEffect(() => {
    const dlg = dlgRef.current;
    if (!dlg) return;
    if (watchTogetherItem && !dlg.open) {
      dlg.showModal();
      refresh().catch(() => {});
    } else if (!watchTogetherItem && dlg.open) {
      dlg.close();
    }
  }, [watchTogetherItem]);

  return (
    <dialog
      ref={dlgRef}
      closedby="any"
      aria-labelledby="syncplay-title"
      onClose={() => openWatchTogether(undefined)}
      className="m-auto rounded-[22px] liquid-glass-strong p-6 w-[min(460px,calc(100%-32px))] text-[#F4F5F7] border border-white/15"
    >
      <div className="flex items-center justify-between mb-4">
        <div className="flex items-center gap-2">
          <Users className="w-4 h-4" style={{ color: 'var(--hf-accent)' }} />
          <h1 id="syncplay-title" className="text-base font-semibold">
            Watch Together · SyncPlay
          </h1>
        </div>
        <button
          type="button"
          onClick={() => openWatchTogether(undefined)}
          className="w-8 h-8 rounded-full hover:bg-white/10 flex items-center justify-center text-[#9CA3B2]"
          aria-label="Close Watch Together"
        >
          <X className="w-4 h-4" />
        </button>
      </div>

      <div className="space-y-4">
        <div className="text-xs text-[#9CA3B2] flex items-center justify-between bg-white/[0.04] px-3 py-2 rounded-[10px]">
          <span className="truncate">Room for: {watchTogetherItem?.name ?? 'Media'}</span>
          <span className="tabular shrink-0">Clock offset: {offsetMs} ms</span>
        </div>

        {activeGroup ? (
          <div className="rounded-[14px] bg-white/[0.06] border border-white/12 p-4 space-y-3">
            <div className="text-sm font-semibold">
              In Room: {String(activeGroup.GroupName ?? 'SyncPlay Room')}
            </div>
            <button
              type="button"
              onClick={async () => {
                await ipc.syncplayLeave();
                await refresh();
              }}
              className="px-4 py-2 rounded-full bg-rose-500/20 text-rose-300 text-xs font-semibold hover:bg-rose-500/30"
            >
              Leave Room
            </button>
          </div>
        ) : (
          <>
            <form
              onSubmit={async (e) => {
                e.preventDefault();
                if (!newName.trim()) return;
                await ipc.syncplayCreateGroup(newName.trim());
                if (watchTogetherItem?.id) {
                  const startTicks =
                    player?.active && player.itemId === watchTogetherItem.id
                      ? Math.max(0, Math.round(player.positionSecs * 10_000_000))
                      : 0;
                  await ipc.syncplaySetQueue([watchTogetherItem.id], 0, startTicks).catch(() => {});
                }
                setNewName('');
                pushNotice('SyncPlay', 'Created watch room.');
                await refresh();
              }}
              className="flex gap-2"
            >
              <input
                type="text"
                value={newName}
                onChange={(e) => setNewName(e.target.value)}
                placeholder="New room name…"
                className="flex-1 rounded-[10px] bg-white/[0.07] border border-white/12 px-3 py-2 text-xs text-[#F4F5F7] focus:outline-none"
              />
              <button
                type="submit"
                className="px-4 py-2 rounded-[10px] text-xs font-semibold"
                style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
              >
                Create Room
              </button>
            </form>

            <div className="space-y-2 max-h-56 overflow-y-auto hf-scroll">
              {groups.length === 0 ? (
                <div className="text-xs text-[#7C8496] py-4 text-center">
                  No active SyncPlay rooms right now.
                </div>
              ) : (
                groups.map((g, idx) => (
                  <div
                    key={String(g.GroupId ?? idx)}
                    className="flex items-center justify-between gap-3 rounded-[12px] bg-white/[0.05] px-3 py-2.5 border border-white/[0.08]"
                  >
                    <div>
                      <div className="text-sm font-medium">{String(g.GroupName ?? 'Group')}</div>
                      <div className="text-xs text-[#9CA3B2]">
                        {Array.isArray(g.Participants) ? g.Participants.join(', ') : 'Active'}
                      </div>
                    </div>
                    <button
                      type="button"
                      onClick={async () => {
                        await ipc.syncplayJoin(String(g.GroupId ?? ''));
                        pushNotice('SyncPlay', `Joined ${String(g.GroupName ?? 'room')}`);
                        await refresh();
                      }}
                      className="glass-control px-3.5 py-1.5 rounded-full text-xs font-semibold"
                    >
                      Join
                    </button>
                  </div>
                ))
              )}
            </div>
          </>
        )}
      </div>
    </dialog>
  );
}
