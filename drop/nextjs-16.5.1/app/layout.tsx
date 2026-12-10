import type { ReactNode } from "react";
import "./globals.css";

export const metadata = { title: "Drop — tickets for limited events", description: "Ticket sales for events where demand is larger than supply" };

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
