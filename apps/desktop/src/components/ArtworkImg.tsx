import { useEffect, useState } from 'react';
import { BookOpen, Film, Music, Sparkles, Tv } from 'lucide-react';

export function ArtworkImg({
  src,
  alt,
  className = '',
  loading,
  kind = 'movie',
}: {
  src: string;
  alt: string;
  className?: string;
  loading?: 'lazy' | 'eager';
  kind?: 'movie' | 'show' | 'book' | 'music' | 'generic';
}) {
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    setFailed(false);
  }, [src]);

  if (!src || failed) {
    const Icon =
      kind === 'book'
        ? BookOpen
        : kind === 'music'
          ? Music
          : kind === 'show'
            ? Tv
            : kind === 'generic'
              ? Sparkles
              : Film;
    return (
      <div
        role="img"
        aria-label={alt}
        className={`${className} bg-gradient-to-br from-[#1B202C] via-[#12151E] to-[#090A0D] flex flex-col items-center justify-center gap-1.5 text-white/25 select-none`}
      >
        <Icon className="w-6 h-6" />
      </div>
    );
  }

  return (
    <img
      src={src}
      alt={alt}
      loading={loading}
      onError={() => setFailed(true)}
      className={className}
    />
  );
}
