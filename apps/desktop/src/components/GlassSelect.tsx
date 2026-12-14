import { useEffect, useId, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Check, ChevronDown } from 'lucide-react';

export interface GlassSelectOption {
  value: string | number;
  label: string;
  description?: string;
}

export function GlassSelect({
  value,
  onChange,
  options,
  ariaLabel,
  pill = false,
  className = '',
  placeholder = 'Select…',
}: {
  value: string | number;
  onChange: (value: string) => void;
  options: GlassSelectOption[];
  ariaLabel?: string;
  pill?: boolean;
  className?: string;
  placeholder?: string;
}) {
  const [open, setOpen] = useState(false);
  const [coords, setCoords] = useState<{
    top: number;
    left: number;
    minWidth: number;
    maxHeight: number;
  }>({ top: 0, left: 0, minWidth: 160, maxHeight: 256 });
  const triggerRef = useRef<HTMLButtonElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const listboxId = useId();

  const selected = options.find((o) => String(o.value) === String(value));
  const selectedIndex = options.findIndex((o) => String(o.value) === String(value));

  const updatePosition = () => {
    const el = triggerRef.current;
    if (!el) return;
    const rect = el.getBoundingClientRect();
    const minWidth = Math.max(168, Math.round(rect.width));
    const estHeight = Math.min(260, options.length * 36 + 14);
    const spaceBelow = window.innerHeight - rect.bottom - 12;
    const spaceAbove = rect.top - 12;
    const openUp = spaceBelow < estHeight && spaceAbove > spaceBelow;
    const maxHeight = Math.max(120, Math.min(260, openUp ? spaceAbove : spaceBelow));
    const top = openUp
      ? Math.max(12, rect.top - Math.min(estHeight, maxHeight) - 6)
      : Math.min(window.innerHeight - 12 - Math.min(estHeight, maxHeight), rect.bottom + 6);
    const left = Math.max(
      12,
      Math.min(rect.left, window.innerWidth - minWidth - 12),
    );
    setCoords({ top, left, minWidth, maxHeight });
  };

  useEffect(() => {
    if (!open) return;
    updatePosition();
    const onPointerDown = (e: PointerEvent) => {
      const target = e.target as Node | null;
      if (
        target &&
        (triggerRef.current?.contains(target) || menuRef.current?.contains(target))
      ) {
        return;
      }
      setOpen(false);
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || e.key === 'Tab') {
        setOpen(false);
        if (e.key === 'Escape') triggerRef.current?.focus();
      } else if (e.key === 'ArrowDown') {
        e.preventDefault();
        if (options.length === 0) return;
        const nextIdx = (selectedIndex + 1) % options.length;
        onChange(String(options[nextIdx].value));
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        if (options.length === 0) return;
        const nextIdx = (selectedIndex - 1 + options.length) % options.length;
        onChange(String(options[nextIdx].value));
      } else if (e.key === 'Home' && options[0]) {
        e.preventDefault();
        onChange(String(options[0].value));
      } else if (e.key === 'End' && options.length > 0) {
        e.preventDefault();
        onChange(String(options[options.length - 1].value));
      } else if (e.key === 'Enter') {
        e.preventDefault();
        setOpen(false);
        triggerRef.current?.focus();
      }
    };
    const onRelayout = () => updatePosition();
    document.addEventListener('pointerdown', onPointerDown);
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('resize', onRelayout);
    window.addEventListener('scroll', onRelayout, true);
    return () => {
      document.removeEventListener('pointerdown', onPointerDown);
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('resize', onRelayout);
      window.removeEventListener('scroll', onRelayout, true);
    };
  }, [open, selectedIndex, options, onChange]);

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        role="combobox"
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-controls={open ? listboxId : undefined}
        aria-label={ariaLabel}
        data-glass-select="true"
        onClick={() => setOpen((prev) => !prev)}
        onKeyDown={(e) => {
          if (!open && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) {
            e.preventDefault();
            setOpen(true);
          }
        }}
        className={`glass-control inline-flex items-center justify-between gap-2.5 text-xs text-[#F4F5F7] font-medium select-none ${
          pill ? 'rounded-full px-3.5 py-1.5' : 'rounded-[10px] px-3 py-2'
        } ${className}`}
      >
        <span className="truncate">{selected ? selected.label : placeholder}</span>
        <ChevronDown
          className={`w-3.5 h-3.5 text-[#9CA3B2] shrink-0 transition-transform duration-150 ${
            open ? 'rotate-180 text-[#F4F5F7]' : ''
          }`}
        />
      </button>

      {open &&
        createPortal(
          <div
            ref={menuRef}
            id={listboxId}
            role="listbox"
            aria-label={ariaLabel ?? 'Options'}
            data-glass-select="true"
            style={{
              position: 'fixed',
              top: `${coords.top}px`,
              left: `${coords.left}px`,
              minWidth: `${coords.minWidth}px`,
              maxHeight: `${coords.maxHeight}px`,
            }}
            className="z-[9999] rounded-[14px] liquid-glass-strong p-1.5 overflow-y-auto hf-scroll"
          >
            {options.map((opt) => {
              const active = String(opt.value) === String(value);
              return (
                <button
                  key={String(opt.value)}
                  type="button"
                  role="option"
                  aria-selected={active}
                  onClick={() => {
                    onChange(String(opt.value));
                    setOpen(false);
                    triggerRef.current?.focus();
                  }}
                  className={`w-full flex items-center justify-between gap-3 px-2.5 py-1.5 rounded-[9px] text-left text-xs transition-colors ${
                    active
                      ? 'bg-white/[0.14] text-[#F4F5F7] font-semibold'
                      : 'text-[#C7CEDB] hover:text-[#F4F5F7] hover:bg-white/[0.08]'
                  }`}
                >
                  <div className="min-w-0 flex-1">
                    <div className="truncate">{opt.label}</div>
                    {opt.description && (
                      <div className="text-[11px] text-[#7C8496] truncate">{opt.description}</div>
                    )}
                  </div>
                  {active && (
                    <Check
                      className="w-3.5 h-3.5 shrink-0"
                      style={{ color: 'var(--hf-accent)' }}
                    />
                  )}
                </button>
              );
            })}
          </div>,
          document.body,
        )}
    </>
  );
}
