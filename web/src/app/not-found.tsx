import Link from "next/link";
export default function NotFound() {
  return (
    <main className="mx-auto max-w-lg px-4 py-20">
      <h1 className="text-2xl font-bold">We can&apos;t find that page</h1>
      <p className="mt-2 text-muted">It may have been removed when the demo was reset.</p>
      <Link className="btn btn-primary mt-5" href="/">Go to the start page</Link>
    </main>
  );
}
