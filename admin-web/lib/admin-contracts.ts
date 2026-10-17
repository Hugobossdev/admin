import type { components } from "../../packages/api-contracts/core";
export type Capability = components["schemas"]["CapabilitiesContract"];
export type KitchenPage = components["schemas"]["KitchenPageContract"];
export type Dashboard = components["schemas"]["DashboardContract"];
export type Orders = components["schemas"]["OrderPageContract"];
export type Staff = components["schemas"]["StaffPageContract"];
export type Session = {
  user: { displayName: string | null };
  capabilities: Capability;
  csrf: string;
};
export const modules = [
  ["dashboard", "Tableau de bord", "dashboard.read"],
  ["orders", "Commandes", "orders.read"],
  ["kds", "Poste de cuisine", "production.read"],
  ["catalog", "Catalogue", "catalog.read"],
  ["inventory", "Stocks et recettes", "inventory.read"],
  ["dispatch", "Dispatch", "dispatch.read"],
  ["finance", "Finances", "finance.read"],
  ["support", "Support et comptes", "support.read"],
  ["staff", "Personnel et droits", "iam.manage"],
] as const;
