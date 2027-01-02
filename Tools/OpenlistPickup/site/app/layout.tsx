import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Openlist Pickup",
  description: "Connect your dot to Openlist on this Mac.",
  robots: { index: false, follow: false },
  icons: { icon: "/openlist.png" },
};
export default function RootLayout({ children }: { children: React.ReactNode }) {
  return <html lang="en"><body>{children}</body></html>;
}
