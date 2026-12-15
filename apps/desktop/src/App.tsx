import { useEffect } from 'react';
import { ipc } from './ipc/bridge';
import { useAppStore } from './state/useAppStore';
import { ShellChrome } from './components/ShellChrome';
import { SpotlightModal } from './components/SpotlightModal';
import { startRequestWatcher } from './components/AdminRequests';
import { PinGateModal, WatchTogetherModal } from './components/Modals';
import { MiniPlayer, NoticeBanner } from './components/MiniPlayer';
import { NowPlayingScreen } from './components/NowPlaying';
import { LoginScreen, ProfilePickerScreen } from './screens/AuthScreens';
import { HomeScreen } from './screens/HomeScreen';
import { LibraryScreen, StudiosScreen } from './screens/LibraryScreen';
import { DetailScreen } from './screens/DetailScreen';
import { LiveTvScreen } from './screens/LiveTvScreen';
import { PlayerScreen } from './screens/PlayerScreen';
import { MusicScreen } from './screens/MusicScreen';
import { BookReaderScreen } from './screens/BookReaderScreen';
import { DownloadsScreen } from './screens/DownloadsScreen';
import { RequestsScreen } from './screens/RequestsScreen';
import { RewindScreen } from './screens/RewindScreen';
import { AdminScreen } from './screens/AdminScreen';
import { SettingsScreen } from './screens/SettingsScreen';

export function App() {
  const { view, searchOpen, booted, boot, openSpotlight, navigate, nowPlayingOpen } = useAppStore();

  useEffect(() => {
    boot();
  }, [boot]);

  // New requests waiting for approval (for people who can approve): a notice or Windows notification.
  useEffect(() => startRequestWatcher(useAppStore.getState().pushNotice), []);

  // Type-anywhere Spotlight trigger (no shortcut hints)
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.isComposing || e.keyCode === 229) return;
      if (searchOpen) return;
      if (view === 'login' || view === 'profiles' || view === 'player') return;
      if (useAppStore.getState().nowPlayingOpen) return;   // Now Playing has its own keys
      // Ctrl+K or Ctrl+F opens search from anywhere (even while typing in a box).
      if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && (e.key === 'k' || e.key === 'K' || e.key === 'f' || e.key === 'F')) {
        e.preventDefault();
        openSpotlight('');
        return;
      }
      const rawTarget = e.target;
      const el = rawTarget instanceof Element ? rawTarget : null;
      const tag = el?.tagName?.toLowerCase();
      if (
        tag === 'input' ||
        tag === 'textarea' ||
        tag === 'select' ||
        (el instanceof HTMLElement && el.isContentEditable) ||
        Boolean(el?.closest('[role="listbox"], [data-glass-select]'))
      ) {
        return;
      }
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key.length === 1 && /\S/.test(e.key)) {
        e.preventDefault();
        openSpotlight(e.key);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [view, searchOpen, openSpotlight]);

  if (!booted) {
    return (
      <div className="h-screen w-screen bg-[#0B0C0F] flex items-center justify-center text-xs text-[#9CA3B2]">
        Starting Huefin…
      </div>
    );
  }

  return (
    <ShellChrome>
      {view === 'login' && <LoginScreen />}
      {view === 'profiles' && <ProfilePickerScreen />}
      {view === 'family' && <ProfilePickerScreen embedded />}
      {view === 'home' && <HomeScreen />}
      {view === 'library' && <LibraryScreen />}
      {view === 'studios' && <StudiosScreen />}
      {view === 'detail' && <DetailScreen />}
      {view === 'livetv' && <LiveTvScreen />}
      {view === 'player' && <PlayerScreen />}
      {view === 'music' && <MusicScreen />}
      {view === 'books' && <BookReaderScreen />}
      {view === 'downloads' && <DownloadsScreen />}
      {view === 'requests' && <RequestsScreen />}
      {view === 'rewind' && <RewindScreen />}
      {view === 'admin' && <AdminScreen />}
      {(view === 'settings' || view === 'quickconnect') && <SettingsScreen />}

      <SpotlightModal />
      <WatchTogetherModal />
      <PinGateModal
        onUnlocked={async (key) => {
          await ipc.switchAccount(key);
          await boot();
          navigate('home');
        }}
      />
      <MiniPlayer />
      {nowPlayingOpen && <NowPlayingScreen />}
      <NoticeBanner />
    </ShellChrome>
  );
}

export default App;
