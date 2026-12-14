import type { ReactNode } from "react";
import AppShell from "../components/AppShell";
import { DashboardAuthProvider } from "./DashboardAuthProvider";

export default function DashboardLayout({ children }: { children: ReactNode }) {
  return (
    <DashboardAuthProvider>
      <AppShell>{children}</AppShell>
    </DashboardAuthProvider>
  );
}
