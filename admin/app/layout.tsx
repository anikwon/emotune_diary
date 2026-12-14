import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "EmoTune 관리자",
  robots: { index: false, follow: false }, // 검색 엔진에 노출하지 않음
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ko">
      <body>{children}</body>
    </html>
  );
}
