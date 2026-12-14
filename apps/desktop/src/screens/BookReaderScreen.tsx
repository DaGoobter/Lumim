import { useEffect, useRef, useState } from 'react';
import { BookOpen, ChevronLeft, ChevronRight, Minus, Plus, X } from 'lucide-react';
import { huefinCbzPageUrl, huefinEpubAssetUrl, ipc, isTauri } from '../ipc/bridge';
import type { BaseItem, OpenedBook } from '../ipc/types';
import { useAppStore } from '../state/useAppStore';
import { PosterCard } from '../components/MediaCard';

export function BookReaderScreen() {
  const { appearance, readerBookItem, navigate } = useAppStore();
  const [books, setBooks] = useState<BaseItem[]>([]);
  const [opened, setOpened] = useState<OpenedBook | null>(null);
  const [pageIdx, setPageIdx] = useState(0);
  const [fontScale, setFontScale] = useState(1.0);
  const [loading, setLoading] = useState(false);
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    ipc.readerFontScale().then(setFontScale).catch(() => {});
    if (!readerBookItem) {
      ipc.getItems({ types: 'Book,AudioBook', recursive: true, limit: 100 }).then((r) => setBooks(r.items));
      return;
    }
    setLoading(true);
    ipc
      .readerOpenBook(readerBookItem)
      .then((b) => {
        setOpened(b);
        setPageIdx(b.initialPage);
      })
      .finally(() => setLoading(false));
  }, [readerBookItem]);

  useEffect(() => {
    if (!opened) return;
    const total =
      opened.format === 'cbz'
        ? opened.pages.length
        : opened.format === 'epub'
          ? opened.spine.length
          : 1;
    const frac = total > 1 ? pageIdx / (total - 1) : 0;
    ipc.readerSavePosition(opened.itemId, pageIdx, frac).catch(() => {});
  }, [opened, pageIdx]);

  // Render PDF page via pdfjs-dist canvas when opened.format === 'pdf'
  useEffect(() => {
    if (!opened || opened.format !== 'pdf' || !opened.pdfBytesBase64 || !canvasRef.current) return;
    let cancelled = false;
    (async () => {
      const pdfjs = await import('pdfjs-dist');
      if (!pdfjs.GlobalWorkerOptions.workerSrc) {
        const workerMod = await import('pdfjs-dist/build/pdf.worker.min.mjs?url');
        pdfjs.GlobalWorkerOptions.workerSrc = workerMod.default;
      }
      const bin = atob(opened.pdfBytesBase64!);
      const bytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      const doc = await pdfjs.getDocument({ data: bytes }).promise;
      if (cancelled) return;
      const pNum = Math.max(1, Math.min(doc.numPages, pageIdx + 1));
      const page = await doc.getPage(pNum);
      const viewport = page.getViewport({ scale: 1.4 * fontScale });
      const canvas = canvasRef.current;
      if (!canvas || cancelled) return;
      canvas.width = viewport.width;
      canvas.height = viewport.height;
      const ctx = canvas.getContext('2d');
      if (ctx) {
        await page.render({ canvasContext: ctx, viewport, canvas }).promise;
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [opened, pageIdx, fontScale]);

  const topPad = appearance.navMode === 'topbar' ? 'pt-[78px]' : 'pt-7';

  if (!readerBookItem) {
    return (
      <div className={`h-full overflow-y-auto hf-scroll ${topPad} pb-14 hf-page-pad space-y-6`}>
        <div>
          <h1 className="text-2xl font-bold text-[#F4F5F7]">Books</h1>
          <p className="text-xs text-[#9CA3B2] mt-0.5">Read EPUB, CBZ, and PDF books from your library</p>
        </div>
        {books.length === 0 ? (
          <div className="py-16 text-center text-sm text-[#9CA3B2]">No books in this library.</div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-4 md:grid-cols-6 gap-4">
            {books.map((b) => (
              <PosterCard key={b.id} item={b} compact />
            ))}
          </div>
        )}
      </div>
    );
  }

  return (
    <div className={`h-full flex flex-col ${topPad} pb-6 hf-page-pad space-y-4`}>
      <div className="flex items-center justify-between gap-4 shrink-0">
        <div className="flex items-center gap-2.5 min-w-0">
          <BookOpen className="w-5 h-5 shrink-0" style={{ color: 'var(--hf-accent)' }} />
          <h1 className="text-lg font-bold text-[#F4F5F7] truncate">
            {opened?.title ?? readerBookItem.name}
          </h1>
        </div>
        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => {
              const s = Math.max(0.75, +(fontScale - 0.1).toFixed(2));
              setFontScale(s);
              ipc.readerSetFontScale(s);
            }}
            className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
            aria-label="Decrease scale"
          >
            <Minus className="w-3.5 h-3.5" />
          </button>
          <span className="text-xs tabular text-[#9CA3B2]">{Math.round(fontScale * 100)}%</span>
          <button
            type="button"
            onClick={() => {
              const s = Math.min(2.0, +(fontScale + 0.1).toFixed(2));
              setFontScale(s);
              ipc.readerSetFontScale(s);
            }}
            className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
            aria-label="Increase scale"
          >
            <Plus className="w-3.5 h-3.5" />
          </button>
          <button
            type="button"
            onClick={() => navigate('books', { readerBookItem: undefined })}
            className="glass-control w-8 h-8 rounded-full flex items-center justify-center"
            aria-label="Close book"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      </div>

      <div className="flex-1 min-h-0 rounded-[18px] bg-[#12141A] border border-white/[0.09] overflow-hidden flex flex-col">
        {loading || !opened ? (
          <div className="flex-1 flex items-center justify-center text-xs text-[#9CA3B2]">Opening book…</div>
        ) : opened.format === 'cbz' ? (
          <div className="flex-1 flex items-center justify-center p-4 overflow-auto">
            <img
              src={huefinCbzPageUrl(opened.itemId, opened.pages[pageIdx] ?? '')}
              alt={`Page ${pageIdx + 1}`}
              style={{ transform: `scale(${fontScale})` }}
              className="max-h-full object-contain rounded-md"
            />
          </div>
        ) : opened.format === 'pdf' ? (
          <div className="flex-1 flex items-center justify-center p-4 overflow-auto">
            <canvas ref={canvasRef} className="rounded shadow-xl max-w-full" />
          </div>
        ) : isTauri() && opened.spine[pageIdx] ? (
          <iframe
            title={opened.title}
            src={huefinEpubAssetUrl(opened.itemId, opened.spine[pageIdx].resolvedPath)}
            className="w-full h-full bg-[#12141A] border-0"
          />
        ) : (
          <div
            className="flex-1 overflow-y-auto hf-scroll p-8 max-w-2xl mx-auto leading-relaxed text-[#E6ECF5]"
            style={{ fontSize: `${Math.round(16 * fontScale)}px` }}
          >
            <h2 className="text-xl font-bold mb-4">{opened.spine[pageIdx]?.title ?? 'Chapter 1'}</h2>
            <p className="text-[#B8BFCE]">
              Cinema architecture relies on deliberate restraint: luminance belongs to the frame while
              chrome stays quiet in brushed glass. Scroll and page positions sync back to SQLite for
              instant resume across reading sessions.
            </p>
          </div>
        )}

        {opened && (
          <div className="px-4 py-2.5 border-t border-white/[0.08] flex items-center justify-between">
            <button
              type="button"
              disabled={pageIdx <= 0}
              onClick={() => setPageIdx((p) => Math.max(0, p - 1))}
              className="glass-control px-3 py-1.5 rounded-full text-xs disabled:opacity-40 flex items-center gap-1"
            >
              <ChevronLeft className="w-3.5 h-3.5" />
              <span>Previous</span>
            </button>
            <span className="text-xs text-[#9CA3B2] tabular">
              Page / Chapter {pageIdx + 1}
              {opened.format === 'cbz'
                ? ` of ${opened.pages.length}`
                : opened.format === 'epub'
                  ? ` of ${opened.spine.length}`
                  : ''}
            </span>
            <button
              type="button"
              onClick={() => setPageIdx((p) => p + 1)}
              className="glass-control px-3 py-1.5 rounded-full text-xs flex items-center gap-1"
            >
              <span>Next</span>
              <ChevronRight className="w-3.5 h-3.5" />
            </button>
          </div>
        )}
      </div>
    </div>
  );
}
