import { useCallback, useEffect, useRef, useState } from 'react';
import BeerDemo from './BeerDemo.jsx';
import { createMusic } from './music.js';

const MESSAGE =
  '*** HAVE A PINT! ***   FRESHLY POURED IN 240 GLORIOUS SCANLINES ...   ' +
  'IPAS, DIPAS AND QUADRUPLES ... SOURS, PASTRY STOUTS AND WEIßBIERS ... AND A PILS FOR DR MARTIN!   ' +
  'GREETINGS TO ALL BREWERS, BARTENDERS AND BEER LOVERS OUT THERE ...   CHEERS FROM THE BEERZERKER!  ' +
  '                    ';

export default function App() {
  const musicRef = useRef(null);
  const [playing, setPlaying] = useState(false);

  // Browsers only allow audio after a user gesture, so the synth is created lazily.
  const playingRef = useRef(false);
  const toggle = useCallback(() => {
    musicRef.current ??= createMusic();
    if (playingRef.current) musicRef.current.stop();
    else musicRef.current.start();
    playingRef.current = !playingRef.current;
    setPlaying(playingRef.current);
  }, []);

  // Kick-drum pulse for the visuals; none while muted, so the skulls just float.
  const getPulse = useCallback(() => {
    if (playingRef.current && musicRef.current) return musicRef.current.kickPulse();
    return 0;
  }, []);

  useEffect(() => {
    const onKey = (e) => {
      if (e.key === 'm' || e.key === 'M' || e.key === ' ') toggle();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [toggle]);

  useEffect(() => () => {
    musicRef.current?.dispose();
    musicRef.current = null;
  }, []);

  return (
    <div className="stage" onClick={toggle}>
      <BeerDemo message={MESSAGE} virtualHeight={240} getPulse={getPulse} />
      <div className={`hint ${playing ? 'playing' : ''}`}>
        {playing ? '♪ CLICK OR [M] TO MUTE' : '♪ CLICK FOR MUSIC ♪'}
      </div>
    </div>
  );
}
