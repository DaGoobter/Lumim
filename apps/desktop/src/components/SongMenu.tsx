import { useEffect, useRef, useState } from 'react';
import { Disc3, ListEnd, ListStart, MoreHorizontal, Radio, User } from 'lucide-react';
import { ipc } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';

/** Plays next / adds to the queue, with a short notice so you know it worked. */
export async function enqueue(items: BaseItem[], next: boolean, what: string) {
  const { pushNotice } = useAppStore.getState();
  if (!items.length) return;
  try {
    const snap = await ipc.audioEnqueue(items, next);
    useAppStore.setState({ audio: snap });
    pushNotice(next ? 'Playing next' : 'Added to queue', what);
  } catch (e) {
    pushNotice("Couldn't add to the queue", e instanceof Error ? e.message : String(e));
  }
}

/**
 * The ••• button on a song, album or playlist: Play next, Add to queue, Start radio, Go to album / artist.
 * `items` are what Play next / Add to queue add (a song, or an album's songs, loaded on demand).
 */
export function SongMenu({
  item,
  loadItems,
  label,
  align = 'right',
}: {
  item: BaseItem;
  loadItems?: () => Promise<BaseItem[]>;
  label?: string;
  align?: 'left' | 'right';
}) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const { openMusicDetail } = useAppStore();

  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false);
    };
    const esc = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', close);
    document.addEventListener('keydown', esc);
    return () => {
      document.removeEventListener('mousedown', close);
      document.removeEventListener('keydown', esc);
    };
  }, [open]);

  const items = async () => (loadItems ? loadItems() : [item]);
  const what = label ?? item.name ?? '';
  const artistId = item.artistItems?.[0]?.id;
  const rows: { icon: typeof ListStart; text: string; act: () => void; show?: boolean }[] = [
    { icon: ListStart, text: 'Play next', act: async () => enqueue(await items(), true, what) },
    { icon: ListEnd, text: 'Add to queue', act: async () => enqueue(await items(), false, what) },
    {
      icon: Radio,
      text: 'Start radio',
      act: () => ipc.audioPlayRadio(`${item.name ?? 'Song'} Radio`, item.id).catch(() => {}),
    },
    {
      icon: Disc3,
      text: 'Go to album',
      show: item.type === 'Audio' && !!item.albumId,
      act: () => item.albumId && openMusicDetail({ kind: 'album', id: item.albumId }),
    },
    {
      icon: User,
      text: 'Go to artist',
      show: !!artistId,
      act: () => artistId && openMusicDetail({ kind: 'artist', id: artistId }),
    },
  ];

  return (
    <div ref={ref} className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        className={`w-8 h-8 rounded-full flex items-center justify-center text-[#9CA3B2] hover:text-[#F4F5F7] hover:bg-white/10 ${
          open ? 'bg-white/15 text-[#F4F5F7]' : ''
        }`}
        aria-label={`More for ${what}`}
        title="More"
      >
        <MoreHorizontal className="w-4 h-4" />
      </button>
      {open && (
        <div
          className={`absolute z-50 top-9 ${align === 'right' ? 'right-0' : 'left-0'} w-48 rounded-[14px] liquid-glass-strong p-1.5 shadow-2xl`}
          role="menu"
        >
          {rows
            .filter((r) => r.show !== false)
            .map((r) => (
              <button
                key={r.text}
                type="button"
                role="menuitem"
                onClick={() => {
                  setOpen(false);
                  r.act();
                }}
                className="w-full flex items-center gap-2.5 px-2.5 py-2 rounded-[10px] text-left text-xs text-[#F4F5F7] hover:bg-white/10"
              >
                <r.icon className="w-3.5 h-3.5 text-[#9CA3B2]" />
                {r.text}
              </button>
            ))}
        </div>
      )}
    </div>
  );
}
