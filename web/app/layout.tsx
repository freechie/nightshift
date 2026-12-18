import type { Metadata } from "next";
import { Google_Sans, Geist_Mono } from "next/font/google";
import "./globals.css";

const googleSans = Google_Sans({
  variable: "--font-google-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  title: "Nightshift for macOS — Menu Bar & CLI Night Shift Control",
  description:
    "Control macOS Night Shift warmth from your menu bar or terminal, and glide to your peak warmth automatically with Evening Ramp.",
  openGraph: {
    title: "Nightshift for macOS",
    description:
      "Menu bar & CLI Night Shift control for macOS. Warmth control is free forever; Pro unlocks Evening Ramp for up to 3 Macs.",
    type: "website",
  },
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="en"
      className={`${googleSans.variable} ${geistMono.variable} h-full scroll-smooth antialiased`}
    >
      <body className="min-h-full bg-[#f5f5f7] font-sans text-[#1d1d1f] selection:bg-amber-500/25 dark:bg-[#1c1c1e] dark:text-[#f5f5f7]">
        {children}
      </body>
    </html>
  );
}
