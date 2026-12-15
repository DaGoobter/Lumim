import { useState, type ReactNode } from 'react';

/** The Admin screen's building blocks, in the app's current dark-card look. */

export type Obj = Record<string, unknown>;
export const str = (v: unknown, fallback = '') => (v == null ? fallback : String(v));
export const num = (v: unknown) => (typeof v === 'number' ? v : Number(v ?? 0) || 0);

export function Card({ title, icon, action, children, className = '' }: {
  title?: string;
  icon?: ReactNode;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={`rounded-[18px] bg-[#12141A] border border-white/[0.08] p-5 space-y-3 ${className}`}>
      {(title || action) && (
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-2 text-sm font-semibold text-[#F4F5F7]">
            {icon}
            <span>{title}</span>
          </div>
          {action}
        </div>
      )}
      {children}
    </div>
  );
}

export function Btn({ children, onClick, primary, danger, disabled, title, small }: {
  children: ReactNode;
  onClick?: () => void;
  primary?: boolean;
  danger?: boolean;
  disabled?: boolean;
  title?: string;
  small?: boolean;
}) {
  const size = small ? 'px-3 py-1 text-[11px]' : 'px-3.5 py-1.5 text-xs';
  return (
    <button
      // A button with no action of its own sends the form it sits in (Find, Add, Approve…).
      type={onClick ? 'button' : 'submit'}
      title={title}
      disabled={disabled}
      onClick={onClick}
      className={`${size} rounded-full font-semibold flex items-center gap-1.5 disabled:opacity-40 ${
        primary ? '' : danger ? 'bg-rose-500/15 text-rose-300 hover:bg-rose-500/25' : 'glass-control text-[#F4F5F7]'
      }`}
      style={primary ? { background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' } : undefined}
    >
      {children}
    </button>
  );
}

/** A button that asks "sure?" on the first click and acts on the second (for restart, delete, replace…). */
export function ConfirmBtn({ children, confirmText, onConfirm, danger = true, small }: {
  children: ReactNode;
  confirmText: string;
  onConfirm: () => void | Promise<void>;
  danger?: boolean;
  small?: boolean;
}) {
  const [asking, setAsking] = useState(false);
  if (!asking) return <Btn small={small} danger={danger} onClick={() => { setAsking(true); setTimeout(() => setAsking(false), 5000); }}>{children}</Btn>;
  return (
    <Btn small={small} danger onClick={async () => { setAsking(false); await onConfirm(); }}>
      {confirmText}
    </Btn>
  );
}

export function Toggle({ label, hint, value, onChange, disabled }: {
  label: string;
  hint?: string;
  value: boolean;
  onChange: (v: boolean) => void;
  disabled?: boolean;
}) {
  return (
    <label className={`flex items-center justify-between gap-4 py-2 ${disabled ? 'opacity-50' : 'cursor-pointer'}`}>
      <div>
        <div className="text-sm text-[#F4F5F7]">{label}</div>
        {hint && <div className="text-[11px] text-[#9CA3B2]">{hint}</div>}
      </div>
      <button
        type="button"
        role="switch"
        aria-checked={value}
        aria-label={label}
        disabled={disabled}
        onClick={() => onChange(!value)}
        className="relative w-10 h-6 rounded-full shrink-0 transition-colors"
        style={{ background: value ? 'var(--hf-accent)' : 'rgba(255,255,255,0.15)' }}
      >
        <span className={`absolute top-0.5 w-5 h-5 rounded-full transition-all ${value ? 'left-[18px]' : 'left-0.5'}`} style={{ background: value ? 'var(--hf-accent-fg)' : '#fff' }} />
      </button>
    </label>
  );
}

export function Bar({ fraction, tone }: { fraction: number; tone?: string }) {
  return (
    <div className="h-2 rounded-full bg-white/10 overflow-hidden">
      <div className="h-full rounded-full" style={{ width: `${Math.max(0, Math.min(100, fraction * 100))}%`, background: tone ?? 'var(--hf-accent)' }} />
    </div>
  );
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="text-sm text-[#9CA3B2] py-10 text-center">{children}</div>;
}

export const field = 'rounded-[10px] bg-white/[0.06] border border-white/10 px-3 py-1.5 text-xs text-[#F4F5F7] placeholder:text-[#6B7280]';

export function ago(iso: unknown): string {
  if (!iso) return '';
  const t = new Date(String(iso)).getTime();
  if (!t) return '';
  const m = Math.max(0, Math.round((Date.now() - t) / 60000));
  if (m < 1) return 'just now';
  if (m < 60) return `${m}m ago`;
  if (m < 1440) return `${Math.round(m / 60)}h ago`;
  return `${Math.round(m / 1440)}d ago`;
}

export function bytes(n: number): string {
  if (!n) return '0 B';
  const u = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  const i = Math.min(u.length - 1, Math.floor(Math.log(n) / Math.log(1024)));
  return `${(n / 1024 ** i).toFixed(i >= 3 ? 1 : 0)} ${u[i]}`;
}

export const methodLabel = (m: unknown) => {
  const s = str(m);
  if (s === 'DirectPlay') return 'Direct play';
  if (s === 'DirectStream') return 'Direct stream';
  if (s === 'Transcode') return 'Transcoding';
  return s || 'Playing';
};
export const methodTone = (m: unknown) =>
  str(m) === 'Transcode' ? '#F59E0B' : str(m) === 'DirectStream' ? '#38BDF8' : '#34D399';

/** Jellyfin's transcode reasons in plain words. */
export function reasonText(r: string): string {
  const map: Record<string, string> = {
    ContainerNotSupported: 'file type not supported',
    VideoCodecNotSupported: 'video format not supported',
    AudioCodecNotSupported: 'audio format not supported',
    SubtitleCodecNotSupported: 'subtitles need burning in',
    VideoBitrateNotSupported: 'video too large for the connection',
    AudioBitrateNotSupported: 'audio too large for the connection',
    ContainerBitrateExceedsLimit: 'over the quality limit',
    VideoResolutionNotSupported: 'resolution too high for the device',
    VideoRangeTypeNotSupported: 'HDR type not supported',
    AudioChannelsOutOfLimits: 'too many audio channels',
    DirectPlayError: 'direct play failed',
  };
  return map[r] ?? r.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase();
}
