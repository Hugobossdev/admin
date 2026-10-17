import type { Metadata } from "next";
import "./globals.css";
export const metadata: Metadata = {
  title: "Miadounou Admin",
  description: "Pilotage de Miadounou Express",
};
export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="fr">
      <body>{children}</body>
    </html>
  );
}
