"use client";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Volume2 } from "lucide-react";

/** Looks for news every few seconds while the page is in view. It gives up after ten minutes, so a forgotten tab stays quiet. */
export function Refresh({ again, every = 5 }: { again: string; every?: number }) {
  const router = useRouter();
  const [round, setRound] = useState(0), [stopped, setStopped] = useState(false);
  useEffect(() => {
    let left = 600 / every;
    const timer = setInterval(() => {
      if (document.hidden) return;
      if (left-- <= 0) { clearInterval(timer); setStopped(true); return; }
      router.refresh();
    }, every * 1000);
    return () => clearInterval(timer);
  }, [router, round, every]);
  return stopped ? <button type="button" className="btn btn-plain" onClick={() => { setStopped(false); setRound(round + 1); router.refresh(); }}>{again}</button> : null;
}

/** Counts up from the seconds the server gives, so a wrong clock on the device does no harm. */
export function Timer({ from }: { from: number }) {
  const start = useRef(0);
  const [n, setN] = useState(from);
  useEffect(() => {
    start.current = performance.now();
    const timer = setInterval(() => setN(from + Math.floor((performance.now() - start.current) / 1000)), 1000);
    return () => clearInterval(timer);
    // The first value counts. Later refreshes must not make the clock jump.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  return <span role="timer" className="num">{Math.floor(n / 60)}:{String(n % 60).padStart(2, "0")}</span>;
}

export function SoundTest({ label }: { label: string }) {
  return (
    <button type="button" className="btn btn-plain" onClick={() => {
      const ctx = new AudioContext(), gain = ctx.createGain();
      gain.gain.setValueAtTime(0.15, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 1.2);
      gain.connect(ctx.destination);
      for (const [i, f] of [523, 659].entries()) { const o = ctx.createOscillator(); o.frequency.value = f; o.connect(gain); o.start(ctx.currentTime + i * 0.25); o.stop(ctx.currentTime + 1.2); }
      setTimeout(() => void ctx.close(), 1500);
    }}><Volume2 size={18} aria-hidden />{label}</button>
  );
}
