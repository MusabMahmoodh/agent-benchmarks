import type { ReactNode } from "react";
import "./globals.css";

export const metadata = { title: "Canvas", description: "A shared whiteboard" };

export default function RootLayout({ children }: { children: ReactNode }) {
  return (<html lang="en"><body>{children}</body></html>);
}
