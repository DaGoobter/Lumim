import { useEffect, useState } from 'react';
import { Lock, Plus, QrCode, Radio, Server, Trash2 } from 'lucide-react';
import huefinIcon from '../assets/huefin.png';
import { ipc } from '../ipc/bridge';
import type { DiscoveredServer } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

export function LoginScreen() {
  const { boot, pushNotice, navigate, session } = useAppStore();
  const [serverInput, setServerInput] = useState('');
  const [resolvedUrl, setResolvedUrl] = useState<string | null>(null);
  const [serverName, setServerName] = useState<string | null>(null);
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [discovered, setDiscovered] = useState<DiscoveredServer[]>([]);
  const [scanning, setScanning] = useState(false);
  const [connecting, setConnecting] = useState(false);
  const [error, setError] = useState('');
  const [qcEnabled, setQcEnabled] = useState(false);
  const [qcState, setQcState] = useState<{ secret: string; code?: string } | null>(null);

  const runScan = async () => {
    setScanning(true);
    try {
      const list = await ipc.discoverServers(1400);
      setDiscovered(list);
    } finally {
      setScanning(false);
    }
  };

  useEffect(() => {
    runScan();
  }, []);

  useEffect(() => {
    if (!qcState || !resolvedUrl) return;
    const timer = setInterval(async () => {
      try {
        const res = await ipc.quickConnectPoll(resolvedUrl, qcState.secret);
        if (res) {
          clearInterval(timer);
          await boot();
        }
      } catch {
        // continue polling
      }
    }, 2000);
    return () => clearInterval(timer);
  }, [qcState, resolvedUrl, boot]);

  const handleProbe = async (addr: string) => {
    setConnecting(true);
    setError('');
    try {
      const [url, info] = await ipc.probeServer(addr);
      setResolvedUrl(url);
      setServerName(info.serverName ?? url);
      setServerInput(url);
      const qc = await ipc.quickConnectEnabled(url);
      setQcEnabled(qc);
    } catch (e) {
      setError(String(e));
    } finally {
      setConnecting(false);
    }
  };

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setConnecting(true);
    setError('');
    try {
      await ipc.login(resolvedUrl ?? serverInput, username, password);
      await boot();
    } catch (err) {
      setError(String(err));
    } finally {
      setConnecting(false);
    }
  };

  const handleQuickConnect = async () => {
    if (!resolvedUrl) return;
    try {
      const st = await ipc.quickConnectStart(resolvedUrl);
      setQcState(st);
    } catch (err) {
      pushNotice('Quick Connect', String(err));
    }
  };

  return (
    <div className="h-full w-full flex items-center justify-center p-6 bg-[radial-gradient(ellipse_at_top,#161B26_0%,#0B0C0F_65%)] overflow-y-auto hf-scroll">
      <div className="w-[min(460px,100%)] rounded-[24px] liquid-glass-strong p-7 space-y-6">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-3">
            <img src={huefinIcon} alt="Huefin" className="w-10 h-10 object-contain" />
            <div>
              <h1 className="text-xl font-bold text-[#F4F5F7]">Sign in to Huefin</h1>
              <p className="text-xs text-[#9CA3B2]">Connect to your Jellyfin media server</p>
            </div>
          </div>
          {session && session.accounts.length > 0 && (
            <button
              type="button"
              onClick={() => navigate('profiles')}
              className="glass-control px-3 py-1.5 rounded-full text-xs text-[#F4F5F7]"
            >
              Profiles
            </button>
          )}
        </div>

        {!resolvedUrl ? (
          <div className="space-y-4">
            <form
              onSubmit={(e) => {
                e.preventDefault();
                handleProbe(serverInput);
              }}
              className="space-y-3"
            >
              <label htmlFor="server-address" className="block text-xs font-medium text-[#9CA3B2]">
                Server Address
              </label>
              <div className="flex gap-2">
                <input
                  id="server-address"
                  type="text"
                  value={serverInput}
                  onChange={(e) => setServerInput(e.target.value)}
                  placeholder="192.168.1.50 or media.example.com"
                  className="flex-1 rounded-[12px] bg-white/[0.07] border border-white/15 px-3.5 py-2.5 text-sm text-[#F4F5F7] focus:outline-none focus:border-white/40"
                  required
                />
                <button
                  type="submit"
                  disabled={connecting}
                  className="px-4 py-2.5 rounded-[12px] text-sm font-semibold shrink-0"
                  style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
                >
                  {connecting ? 'Checking…' : 'Connect'}
                </button>
              </div>
            </form>

            {error && <div className="text-xs text-rose-400">{error}</div>}

            <div className="space-y-2 pt-2 border-t border-white/[0.08]">
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold uppercase tracking-wider text-[#7C8496]">
                  Local Network Servers
                </span>
                <button
                  type="button"
                  onClick={runScan}
                  disabled={scanning}
                  className="text-xs text-[#9CA3B2] hover:text-[#F4F5F7] flex items-center gap-1"
                >
                  <Radio className="w-3.5 h-3.5" />
                  <span>{scanning ? 'Scanning…' : 'Rescan'}</span>
                </button>
              </div>
              {discovered.length === 0 ? (
                <div className="text-xs text-[#7C8496] py-2">
                  No servers responded automatically on UDP port 7359.
                </div>
              ) : (
                <div className="space-y-2">
                  {discovered.map((srv) => (
                    <button
                      key={srv.id}
                      type="button"
                      onClick={() => handleProbe(srv.address)}
                      className="w-full flex items-center justify-between gap-3 rounded-[12px] bg-white/[0.05] hover:bg-white/[0.10] border border-white/[0.08] px-3.5 py-2.5 text-left transition-colors"
                    >
                      <div className="flex items-center gap-2.5 min-w-0">
                        <Server className="w-4 h-4 text-[#9CA3B2] shrink-0" />
                        <div className="min-w-0">
                          <div className="text-sm font-semibold text-[#F4F5F7] truncate">{srv.name}</div>
                          <div className="text-xs text-[#9CA3B2] truncate">{srv.address}</div>
                        </div>
                      </div>
                      <span className="text-xs font-medium" style={{ color: 'var(--hf-accent)' }}>
                        Select
                      </span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </div>
        ) : (
          <div className="space-y-4">
            <div className="flex items-center justify-between rounded-[12px] bg-white/[0.06] px-3.5 py-2.5 border border-white/[0.09]">
              <div className="min-w-0">
                <div className="text-sm font-semibold text-[#F4F5F7] truncate">{serverName}</div>
                <div className="text-xs text-[#9CA3B2] truncate">{resolvedUrl}</div>
              </div>
              <button
                type="button"
                onClick={() => {
                  setResolvedUrl(null);
                  setQcState(null);
                  setError('');
                }}
                className="text-xs text-[#9CA3B2] hover:text-[#F4F5F7]"
              >
                Change
              </button>
            </div>

            {qcState ? (
              <div className="rounded-[16px] bg-white/[0.05] border border-white/12 p-5 text-center space-y-3">
                <QrCode className="w-8 h-8 mx-auto" style={{ color: 'var(--hf-accent)' }} />
                <div className="text-xs text-[#9CA3B2]">Enter this code in your Jellyfin Quick Connect page:</div>
                <div className="text-3xl font-extrabold tracking-[0.3em] tabular text-[#F4F5F7]">
                  {qcState.code ?? '••••••'}
                </div>
                <button
                  type="button"
                  onClick={() => setQcState(null)}
                  className="glass-control px-4 py-1.5 rounded-full text-xs text-[#9CA3B2]"
                >
                  Use Password Instead
                </button>
              </div>
            ) : (
              <form onSubmit={handleLogin} className="space-y-3">
                <div>
                  <label htmlFor="jf-user" className="block text-xs font-medium text-[#9CA3B2] mb-1">
                    Username
                  </label>
                  <input
                    id="jf-user"
                    type="text"
                    autoComplete="username"
                    value={username}
                    onChange={(e) => setUsername(e.target.value)}
                    className="w-full rounded-[12px] bg-white/[0.07] border border-white/15 px-3.5 py-2.5 text-sm text-[#F4F5F7] focus:outline-none"
                    required
                  />
                </div>
                <div>
                  <label htmlFor="jf-pass" className="block text-xs font-medium text-[#9CA3B2] mb-1">
                    Password
                  </label>
                  <input
                    id="jf-pass"
                    type="password"
                    autoComplete="current-password"
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    className="w-full rounded-[12px] bg-white/[0.07] border border-white/15 px-3.5 py-2.5 text-sm text-[#F4F5F7] focus:outline-none"
                  />
                </div>
                {error && <div className="text-xs text-rose-400">{error}</div>}
                <button
                  type="submit"
                  disabled={connecting}
                  className="w-full py-2.5 rounded-[12px] text-sm font-semibold"
                  style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
                >
                  {connecting ? 'Signing in…' : 'Sign In'}
                </button>
                {qcEnabled && (
                  <button
                    type="button"
                    onClick={handleQuickConnect}
                    className="w-full glass-control py-2.5 rounded-[12px] text-xs font-semibold text-[#F4F5F7]"
                  >
                    Sign In with Quick Connect
                  </button>
                )}
              </form>
            )}
          </div>
        )}
      </div>
    </div>
  );
}

export function ProfilePickerScreen({ embedded = false }: { embedded?: boolean }) {
  const { session, boot, navigate, setPinPromptAccount, pushNotice } = useAppStore();
  const accounts = session?.accounts ?? [];
  const [pinsMap, setPinsMap] = useState<Record<string, boolean>>({});

  const accountKey = (a: { serverId?: string; serverURL: string; userId: string }) =>
    `${a.serverId ?? a.serverURL}|${a.userId}`;

  useEffect(() => {
    Promise.all(
      accounts.map(async (a) => {
        const k = accountKey(a);
        return [k, await ipc.profileHasPin(k)] as const;
      }),
    ).then((entries) => {
      setPinsMap(Object.fromEntries(entries));
    });
  }, [accounts]);

  const handleSelect = async (a: typeof accounts[number]) => {
    const k = accountKey(a);
    if (pinsMap[k]) {
      setPinPromptAccount({ key: k, name: a.userName });
      return;
    }
    await ipc.switchAccount(k);
    await boot();
    navigate('home');
  };

  return (
    <div
      className={`${
        embedded ? 'h-full overflow-y-auto hf-scroll hf-page-pad py-10' : 'h-full w-full flex items-center justify-center p-8 bg-[radial-gradient(ellipse_at_top,#161B26_0%,#0B0C0F_65%)]'
      }`}
    >
      <div className="max-w-3xl mx-auto w-full space-y-6">
        <div className="flex items-center justify-between gap-4">
          <div>
            <h1 className="text-2xl font-bold text-[#F4F5F7]">Who’s Watching?</h1>
            <p className="text-xs text-[#9CA3B2] mt-0.5">
              Choose a profile to load your continue watching row and track preferences
            </p>
          </div>
          <button
            type="button"
            onClick={() => navigate('login')}
            className="glass-control px-4 py-2 rounded-full text-xs font-semibold text-[#F4F5F7] flex items-center gap-1.5"
          >
            <Plus className="w-4 h-4" />
            <span>Add Account</span>
          </button>
        </div>

        <div className="grid grid-cols-2 sm:grid-cols-4 gap-4">
          {accounts.map((a) => {
            const k = accountKey(a);
            const active = session?.activeSession?.userId === a.userId;
            return (
              <div
                key={k}
                className={`rounded-[18px] bg-[#12141A] border ${
                  active ? 'border-white/30' : 'border-white/[0.08]'
                } p-4 flex flex-col items-center gap-3 group`}
              >
                <button
                  type="button"
                  onClick={() => handleSelect(a)}
                  className="flex flex-col items-center gap-2.5 w-full"
                >
                  <span
                    className="w-16 h-16 rounded-full flex items-center justify-center text-2xl font-bold shadow-lg group-hover:scale-105 transition-transform"
                    style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
                  >
                    {a.userName.slice(0, 1).toUpperCase()}
                  </span>
                  <div className="text-center">
                    <div className="text-sm font-semibold text-[#F4F5F7] flex items-center justify-center gap-1">
                      <span>{a.userName}</span>
                      {pinsMap[k] && <Lock className="w-3 h-3 text-[#9CA3B2]" />}
                    </div>
                    <div className="text-xs text-[#7C8496] truncate max-w-[140px]">
                      {a.serverName ?? a.serverURL}
                    </div>
                  </div>
                </button>
                <div className="flex items-center gap-2 pt-1 border-t border-white/[0.06] w-full justify-center">
                  <button
                    type="button"
                    onClick={async () => {
                      await ipc.removeAccount(k);
                      pushNotice('Profiles', `Removed ${a.userName}`);
                      await boot();
                    }}
                    className="text-xs text-[#7C8496] hover:text-rose-400 flex items-center gap-1"
                  >
                    <Trash2 className="w-3 h-3" />
                    <span>Remove</span>
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}
