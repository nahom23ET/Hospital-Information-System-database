"use client";
export default function Failed({ reset }: { error: Error; reset: () => void }) {
  return (
    <main className="mx-auto max-w-lg px-4 py-20">
      <h1 className="text-2xl font-bold">This page could not load</h1>
      <p className="mt-2 text-muted">The demo database may be waking up or resetting. Try again in a few seconds.</p>
      <button className="btn btn-primary mt-5" onClick={reset}>Try again</button>
    </main>
  );
}
