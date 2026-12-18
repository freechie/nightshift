"use client";

import { useState } from "react";

export function WarmthDemo() {
  const [warmth, setWarmth] = useState(45);
  const [maxWarmth, setMaxWarmth] = useState(75);
  const [fullAt, setFullAt] = useState("8:30 PM");

  const overlayOpacity = (warmth / 100) * 0.24;

  return (
    <div className="relative mx-auto w-full max-w-md">
      {/* Live warmth preview overlay */}
      <div
        aria-hidden="true"
        className="pointer-events-none fixed inset-0 z-40 transition-opacity duration-150"
        style={{
          background:
            "radial-gradient(circle at 50% 25%, rgba(255, 149, 0, 0.9), rgba(255, 110, 0, 0.7))",
          opacity: overlayOpacity,
          mixBlendMode: "soft-light",
        }}
      />

      {/* macOS Menu Bar Strip */}
      <div className="flex items-center justify-between rounded-t-xl border border-b-0 border-black/10 bg-white/75 px-3.5 py-1.5 text-[11px] font-medium text-[#1d1d1f] backdrop-blur-xl dark:border-white/15 dark:bg-[#2c2c2e]/80 dark:text-[#f5f5f7]">
        <div className="flex items-center gap-3 opacity-70">
          <span className="font-semibold"></span>
          <span>Finder</span>
          <span>File</span>
          <span>Edit</span>
        </div>
        <div className="flex items-center gap-2.5">
          {/* Nightshift menu bar item: icon tinted amber, percent in menu bar text color */}
          <span className="inline-flex items-center gap-1 rounded bg-black/5 px-1.5 py-0.5 dark:bg-white/10">
            <span
              className="inline-block h-2 w-2 rounded-full bg-amber-500"
              aria-hidden="true"
            />
            <span className="tabular-nums">
              {warmth === 0 ? "Off" : `${warmth}%`}
            </span>
          </span>
          <span className="opacity-65">Thu 8:30 PM</span>
        </div>
      </div>

      {/* macOS Desktop Backdrop + Popover */}
      <div className="relative rounded-b-xl border border-black/10 bg-gradient-to-b from-black/[0.03] to-black/[0.06] p-4 sm:p-5 dark:border-white/15 dark:from-white/[0.03] dark:to-black/40">
        <div className="ml-auto w-full max-w-[300px] rounded-2xl border border-black/10 bg-white/85 p-4 shadow-xl shadow-black/10 backdrop-blur-2xl dark:border-white/15 dark:bg-[#2c2c2e]/90 dark:shadow-black/40">
          {/* Popover Header */}
          <div className="mb-3.5 flex items-center justify-between border-b border-black/8 pb-2.5 dark:border-white/10">
            <span className="text-[13px] font-semibold">Nightshift</span>
            <span className="text-xs font-medium tabular-nums text-black/50 dark:text-white/50">
              {warmth === 0 ? "Off" : `${warmth}%`}
            </span>
          </div>

          {/* Color temperature slider */}
          <div className="mb-4">
            <div className="mb-1.5 flex items-center justify-between text-xs">
              <label
                htmlFor="warmth-slider"
                className="font-medium text-black/80 dark:text-white/85"
              >
                Color temperature
              </label>
              <span className="tabular-nums text-amber-600 dark:text-amber-400">
                {warmth}%
              </span>
            </div>
            <input
              id="warmth-slider"
              type="range"
              min={0}
              max={100}
              value={warmth}
              onChange={(e) => setWarmth(Number(e.target.value))}
              className="h-1.5 w-full cursor-pointer appearance-none rounded-full bg-black/10 accent-amber-500 dark:bg-white/15"
            />
            <div className="mt-1 flex justify-between text-[10px] text-black/40 dark:text-white/40">
              <span>0%</span>
              <span>50%</span>
              <span>100%</span>
            </div>
          </div>

          {/* Evening Ramp (Pro) */}
          <div className="rounded-xl border border-black/8 bg-black/[0.03] p-3 dark:border-white/10 dark:bg-white/[0.04]">
            <div className="mb-1.5 flex items-center justify-between text-xs">
              <label
                htmlFor="max-slider"
                className="font-medium text-black/80 dark:text-white/85"
              >
                Max{" "}
                <span className="ml-1 rounded bg-amber-500/15 px-1.5 py-0.5 text-[10px] font-semibold text-amber-700 dark:text-amber-300">
                  Pro
                </span>
              </label>
              <span className="tabular-nums text-amber-600 dark:text-amber-400">
                {maxWarmth}%
              </span>
            </div>
            <input
              id="max-slider"
              type="range"
              min={1}
              max={100}
              value={maxWarmth}
              onChange={(e) => setMaxWarmth(Number(e.target.value))}
              className="h-1.5 w-full cursor-pointer appearance-none rounded-full bg-black/10 accent-amber-500 dark:bg-white/15"
            />

            <div className="mt-2.5 flex items-center justify-between border-t border-black/8 pt-2.5 text-xs dark:border-white/10">
              <span className="text-black/65 dark:text-white/65">Full at</span>
              <select
                aria-label="Full at time"
                value={fullAt}
                onChange={(e) => setFullAt(e.target.value)}
                className="rounded-md border border-black/10 bg-white px-2 py-0.5 text-xs text-[#1d1d1f] outline-none focus:border-amber-500 dark:border-white/15 dark:bg-[#3a3a3c] dark:text-[#f5f5f7]"
              >
                <option value="7:30 PM">7:30 PM</option>
                <option value="8:30 PM">8:30 PM</option>
                <option value="9:30 PM">9:30 PM</option>
                <option value="10:30 PM">10:30 PM</option>
              </select>
            </div>
          </div>

          <p className="mt-3 text-center text-[11px] text-black/45 dark:text-white/45">
            Drag Color temperature to preview warmth.
          </p>
        </div>
      </div>
    </div>
  );
}
