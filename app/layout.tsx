import type { Metadata, Viewport } from "next";
import { Noto_Color_Emoji, Noto_Sans_KR } from "next/font/google";
import "./globals.css";

const noto = Noto_Sans_KR({ subsets: ["latin"], weight: ["400", "600", "800"], display: "swap", preload: false, variable: "--font-kr" });
const emoji = Noto_Color_Emoji({ subsets: ["emoji"], weight: "400", display: "swap", preload: false, variable: "--font-emoji" });

export const metadata: Metadata = {
  metadataBase: new URL("https://menumate-gamma.vercel.app"),
  title: "MenuMate — Snap any menu. Get 3 dishes you'll love.",
  description:
    "Travel food buddy: photograph a menu in any language and MenuMate translates every dish and picks the 3 you'll love, based on your taste, allergies and what you ordered before.",
  applicationName: "MenuMate",
  openGraph: {
    title: "MenuMate — Snap any menu. Get 3 dishes you'll love.",
    description: "Photograph any menu, in any language. Get every dish translated and 3 personal picks.",
    type: "website",
  },
};

export const viewport: Viewport = { width: "device-width", initialScale: 1, themeColor: "#ea580c" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className={`${noto.variable} ${emoji.variable} min-h-dvh bg-orange-50 text-stone-900 antialiased`}>
        <main className="mx-auto flex min-h-dvh max-w-md flex-col px-5 pb-10">{children}</main>
      </body>
    </html>
  );
}
