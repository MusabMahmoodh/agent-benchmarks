import type { Metadata } from "next";
import "./globals.css";
export const metadata: Metadata = { title: "Gridlock Courier", description: "Deliver packages across a gridlocked city." };
export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
