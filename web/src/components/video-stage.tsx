import type { ReactNode } from "react";
import type { T } from "@/lib/i18n";
import { Timer } from "./video-client";

const initials = (n: string) => n.split(" ").map((w) => w[0]).slice(0, 2).join("");

/** Stands in for the call. Nothing here uses a camera or a microphone, and it says so. */
export function VideoStage({ other, self, seconds, t, children }: { other: string; self: string; seconds: number; t: T; children: ReactNode }) {
  return (
    <section aria-label={t("Video visit")} className="overflow-hidden rounded-2xl bg-hero text-white">
      <div className="relative grid min-h-[22rem] place-items-center px-4 py-10 sm:min-h-[28rem]">
        <p className="absolute left-4 top-4 rounded-full bg-black/30 px-3 py-1 font-semibold"><Timer from={seconds} /></p>
        <div className="text-center">
          <span aria-hidden className="mx-auto grid size-32 place-items-center rounded-full bg-white/15 text-5xl font-bold">{initials(other)}</span>
          <p className="mt-4 text-2xl font-bold">{other}</p>
          <p className="mx-auto mt-2 max-w-sm text-white/90">{t("The picture would be here. This demo does not use your camera or microphone.")}</p>
        </div>
        <p className="absolute bottom-4 right-4 grid h-24 w-20 place-items-center rounded-lg border border-white/40 bg-black/30 text-xl font-bold"><span aria-hidden>{initials(self)}</span><span className="sr-only">{t("You")}</span></p>
      </div>
      <div className="flex flex-wrap items-center justify-center gap-3 bg-black/25 px-4 py-4">{children}</div>
    </section>
  );
}
