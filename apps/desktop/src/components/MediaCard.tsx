import { Check, Play } from 'lucide-react';
import { huefinBackdropUrl, huefinCacheImageUrl } from '../ipc/bridge';
import type { BaseItem } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { ArtworkImg } from './ArtworkImg';

export function itemBadges(item: BaseItem): string[] {
  const src = item.mediaSources?.[0];
  if (!src?.mediaStreams) return [];
  const badges: string[] = [];
  const vid = src.mediaStreams.find((s) => s.type === 'Video');
  if (vid) {
    if ((vid.width ?? 0) >= 3200 || (vid.height ?? 0) >= 2000) badges.push('4K');
    else if ((vid.width ?? 0) >= 1900 || (vid.height ?? 0) >= 1000) badges.push('HD');
    const r = vid.videoRangeType ?? vid.videoRange ?? '';
    if (r.includes('DOVI')) badges.push('Dolby Vision');
    else if (r.includes('HDR10Plus')) badges.push('HDR10+');
    else if (r.includes('HDR10') || r === 'HDR') badges.push('HDR10');
    else if (r.includes('HLG')) badges.push('HLG');
  }
  if (
    src.mediaStreams.some(
      (s) =>
        s.type === 'Audio' &&
        ((s.profile ?? '').toLowerCase().includes('atmos') ||
          (s.displayTitle ?? '').toLowerCase().includes('atmos')),
    )
  ) {
    badges.push('Atmos');
  }
  return badges;
}

export function formatTicks(ticks?: number): string {
  if (!ticks || ticks <= 0) return '';
  const mins = Math.floor(ticks / 600_000_000);
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  return h > 0 ? `${h}h ${m}m` : `${m}m`;
}

export function itemProgress(item: BaseItem): number {
  const pos = item.userData?.playbackPositionTicks ?? 0;
  const total = item.runTimeTicks ?? 0;
  if (pos <= 0 || total <= 0) return 0;
  return Math.min(1, pos / total);
}

export function PosterCard({
  item,
  compact = false,
  onSelect,
  onPlay,
}: {
  item: BaseItem;
  compact?: boolean;
  onSelect?: (item: BaseItem) => void;
  onPlay?: (item: BaseItem) => void;
}) {
  const { session, navigate, playItem, openBook } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  const title = item.seriesName && item.type === 'Episode' ? item.seriesName : item.name ?? 'Untitled';
  const prog = itemProgress(item);
  const watched = item.userData?.played;
  const unplayed = item.userData?.unplayedItemCount;
  const badges = itemBadges(item);

  const imgTargetId = item.type === 'Episode' && item.seriesId ? item.seriesId : item.id;
  const tag =
    item.type === 'Episode' && item.seriesPrimaryImageTag
      ? item.seriesPrimaryImageTag
      : item.imageTags?.Primary;
  const src = huefinCacheImageUrl(baseUrl, imgTargetId, 'Primary', 420, tag);
  const artKind =
    item.type === 'Book' || item.type === 'AudioBook'
      ? 'book'
      : item.type === 'MusicAlbum' || item.type === 'Audio'
        ? 'music'
        : item.type === 'Series' || item.type === 'Episode'
          ? 'show'
          : 'movie';

  const handleOpen = () => {
    if (onSelect) return onSelect(item);
    if (item.type === 'Book') return openBook(item);
    navigate('detail', { detailItemId: item.id });
  };

  const handlePlay = () => {
    if (onPlay) return onPlay(item);
    if (item.type === 'Book') return openBook(item);
    playItem(item);
  };

  return (
    <div className={`${compact ? 'w-full' : 'w-[164px] shrink-0'} hf-card group`}>
      <div className="relative aspect-[2/3] rounded-[14px] overflow-hidden bg-[#12141A] hf-card-frame">
        <button
          type="button"
          onClick={handleOpen}
          className="block w-full h-full text-left"
          aria-label={`Open ${title}`}
        >
          <ArtworkImg
            src={src}
            alt={title}
            loading="lazy"
            kind={artKind}
            className="w-full h-full object-cover"
          />
        </button>

        {watched ? (
          <span
            className="absolute top-2.5 right-2.5 w-6 h-6 rounded-full flex items-center justify-center shadow-md pointer-events-none"
            style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
            title="Watched"
          >
            <Check className="w-3.5 h-3.5" />
          </span>
        ) : unplayed ? (
          <span
            className="absolute top-2.5 right-2.5 px-2 py-0.5 rounded-full text-xs font-bold shadow-md pointer-events-none tabular"
            style={{ background: 'var(--hf-accent)', color: 'var(--hf-accent-fg)' }}
          >
            {unplayed}
          </span>
        ) : null}

        <button
          type="button"
          onClick={handlePlay}
          className="hf-hover-play absolute bottom-2.5 right-2.5 w-9 h-9 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center shadow-lg hover:scale-105"
          aria-label={`Play ${title}`}
        >
          <Play className="w-4 h-4 fill-current ml-0.5" />
        </button>

        {prog > 0 && (
          <div className="absolute left-2.5 right-2.5 bottom-2 h-[3px] rounded-full bg-white/25 overflow-hidden pointer-events-none">
            <div
              className="h-full rounded-full"
              style={{ width: `${Math.round(prog * 100)}%`, background: 'var(--hf-accent)' }}
            />
          </div>
        )}
      </div>

      <button type="button" onClick={handleOpen} className="mt-2 block w-full text-left">
        <div className="text-sm font-medium text-[#F4F5F7] truncate">{title}</div>
        <div className="text-xs text-[#9CA3B2] truncate tabular">
          {item.productionYear ?? ''} {badges[0] ? `· ${badges[0]}` : item.officialRating ? `· ${item.officialRating}` : ''}
        </div>
      </button>
    </div>
  );
}

export function LandscapeCard({ item, subtitle }: { item: BaseItem; subtitle?: string }) {
  const { session, navigate, playItem } = useAppStore();
  const baseUrl = session?.activeUrl ?? '';
  const title = item.seriesName && item.type === 'Episode' ? item.seriesName : item.name ?? 'Untitled';
  const prog = itemProgress(item);
  const pos = item.userData?.playbackPositionTicks ?? 0;
  const total = item.runTimeTicks ?? 0;
  const leftTicks = Math.max(0, total - pos);
  const leftLabel = leftTicks > 0 ? formatTicks(leftTicks).toUpperCase() : '';
  const eyebrow = prog > 0 ? `CONTINUE · ${leftLabel} LEFT` : 'UP NEXT';

  const src = huefinBackdropUrl(baseUrl, item, 540);
  const artKind = item.type === 'Episode' || item.type === 'Series' ? 'show' : 'movie';

  const subText =
    subtitle ??
    (item.type === 'Episode' && item.indexNumber !== undefined
      ? `S${item.parentIndexNumber ?? 1}:E${item.indexNumber} · ${item.name}`
      : `${item.productionYear ?? ''} · ${formatTicks(item.runTimeTicks)}`);

  return (
    <div className="w-[270px] shrink-0 hf-card group">
      <div className="relative aspect-video rounded-[14px] overflow-hidden bg-[#12141A] hf-card-frame">
        <button
          type="button"
          onClick={() => navigate('detail', { detailItemId: item.seriesId ?? item.id })}
          className="block w-full h-full text-left"
          aria-label={`Open ${title}`}
        >
          <ArtworkImg
            src={src}
            alt={title}
            loading="lazy"
            kind={artKind}
            className="w-full h-full object-cover"
          />
        </button>

        <div className="absolute inset-x-0 bottom-0 h-16 bg-gradient-to-t from-black/80 to-transparent pointer-events-none" />
        <div
          className="absolute top-2.5 left-3 text-[11px] font-bold tracking-wider uppercase drop-shadow pointer-events-none"
          style={{ color: 'var(--hf-accent)' }}
        >
          {eyebrow}
        </div>

        <button
          type="button"
          onClick={() => playItem(item)}
          className="hf-hover-play absolute bottom-3 right-3 w-9 h-9 rounded-full bg-[#F4F5F7] text-[#090A0D] flex items-center justify-center shadow-lg hover:scale-105"
          aria-label={`Play ${title}`}
        >
          <Play className="w-4 h-4 fill-current ml-0.5" />
        </button>

        {prog > 0 && (
          <div className="absolute left-3 right-3 bottom-2 h-[3px] rounded-full bg-white/25 overflow-hidden pointer-events-none">
            <div
              className="h-full rounded-full"
              style={{ width: `${Math.round(prog * 100)}%`, background: 'var(--hf-accent)' }}
            />
          </div>
        )}
      </div>

      <button
        type="button"
        onClick={() => navigate('detail', { detailItemId: item.seriesId ?? item.id })}
        className="mt-2 block w-full text-left"
      >
        <div className="text-sm font-medium text-[#F4F5F7] truncate">{title}</div>
        <div className="text-xs text-[#9CA3B2] truncate tabular">{subText}</div>
      </button>
    </div>
  );
}
