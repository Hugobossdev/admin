"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import type {
  Session,
  KitchenPage,
  Dashboard,
  Orders,
  Staff,
} from "./admin-contracts";
import { modules } from "./admin-contracts";
import { request, RequestError } from "./browser-api";
export function useAdmin() {
  const [session, setSession] = useState<Session | null>(null),
    [checking, setChecking] = useState(true),
    [error, setError] = useState(""),
    [busy, setBusy] = useState(false),
    [module, setModule] = useState("dashboard"),
    [kitchens, setKitchens] = useState<KitchenPage["items"]>([]),
    [kitchen, setKitchen] = useState(""),
    [page, setPage] = useState(1),
    [search, setSearch] = useState(""),
    [query, setQuery] = useState(""),
    [automatic, setAutomatic] = useState(true),
    [sync, setSync] = useState(""),
    [loading, setLoading] = useState(false),
    [dashboard, setDashboard] = useState<Dashboard | null>(null),
    [orders, setOrders] = useState<Orders | null>(null),
    [staff, setStaff] = useState<Staff | null>(null);
  const authGeneration = useRef(0),
    generation = useRef(0),
    failures = useRef(0),
    flight = useRef(false),
    mutationFlight = useRef(false);
  const invalidate = useCallback(() => {
    generation.current++;
  }, []);
  const invalidateAuth = useCallback(() => {
    authGeneration.current++;
  }, []);
  const exit = useCallback(() => {
    authGeneration.current++;
    generation.current++;
    setSession(null);
    setDashboard(null);
    setOrders(null);
    setStaff(null);
    setKitchens([]);
    setKitchen("");
    setChecking(false);
  }, []);
  const onError = useCallback(
    (e: unknown) => {
      if (e instanceof RequestError && e.status === 401) {
        exit();
        setError("Session expirée. Reconnectez-vous.");
      } else setError(e instanceof Error ? e.message : "Service indisponible.");
    },
    [exit],
  );
  const initialize = useCallback(async () => {
    const revision = ++authGeneration.current;
    const data = await request<Session>("/api/session");
    let current = 1,
      all: KitchenPage["items"] = [];
    for (;;) {
      const rows = await request<KitchenPage>(
        "/api/core/admin/kitchens?limit=100&page=" + current,
      );
      all = [...all, ...rows.items];
      if (!rows.hasMore) break;
      if (++current > 100) throw Error("Trop de cuisines pour ce chargement.");
    }
    if (revision !== authGeneration.current) return;
    setSession(data);
    setKitchens(all);
    setKitchen(all[0]?.id ?? "");
    const first = modules.find((m) =>
      data.capabilities.permissions.includes(m[2]),
    );
    setModule(first?.[0] ?? "permissions");
    setError("");
    setChecking(false);
  }, []);
  useEffect(() => {
    let active = true;
    const expected = authGeneration.current + 1;
    void initialize().catch((e) => {
      if (active && expected === authGeneration.current) {
        if (!(e instanceof RequestError && e.status === 401))
          setError(e instanceof Error ? e.message : "Service indisponible.");
        setChecking(false);
      }
    });
    return () => {
      active = false;
      invalidateAuth();
    };
  }, [initialize, invalidateAuth]);
  const load = useCallback(async () => {
    if (!session || !kitchen) return;
    const revision = generation.current;
    while (flight.current) {
      await new Promise((resolve) => setTimeout(resolve, 20));
      if (revision !== generation.current) return;
    }
    flight.current = true;
    setLoading(true);
    try {
      const scope =
        kitchen === "global" ? "" : "&kitchenId=" + encodeURIComponent(kitchen);
      if (module === "dashboard") {
        const data = await request<Dashboard>(
          "/api/core/admin/dashboard?range=today" + scope,
        );
        if (revision !== generation.current) return;
        setDashboard(data);
      } else if (module === "orders") {
        const data = await request<Orders>(
          "/api/core/admin/orders?page=" +
            page +
            "&limit=25&search=" +
            encodeURIComponent(query) +
            scope,
        );
        if (revision !== generation.current) return;
        setOrders(data);
      } else if (module === "staff") {
        const data = await request<Staff>(
          "/api/core/admin/staff?page=" +
            page +
            "&limit=25&search=" +
            encodeURIComponent(query),
        );
        if (revision !== generation.current) return;
        setStaff(data);
      } else if (!['dispatch', 'support'].includes(module)) return;
      if (revision === generation.current) {
        setSync(new Date().toLocaleTimeString("fr-FR"));
        setError("");
        failures.current = 0;
      }
    } catch (e) {
      if (revision === generation.current) {
        failures.current++;
        onError(e);
      }
    } finally {
      flight.current = false;
      if (revision === generation.current) setLoading(false);
    }
  }, [session, kitchen, module, page, query, onError]);
  useEffect(() => {
    generation.current++;
    setDashboard(null);
    setOrders(null);
    setStaff(null);
    setSync("");
    setLoading(false);
    let stopped = false,
      ticking = false,
      again = false,
      timer: ReturnType<typeof setTimeout> | undefined;
    const tick = async () => {
      if (stopped || ticking) return;
      ticking = true;
      if (document.visibilityState === "visible") {
        await load();
      }
      ticking = false;
      if (!stopped && again && document.visibilityState === "visible") {
        again = false;
        void tick();
        return;
      }
      if (!stopped && automatic && document.visibilityState === "visible")
        timer = setTimeout(
          () => void tick(),
          Math.min(60000 * 2 ** Math.min(failures.current, 3), 300000),
        );
    };
    const visible = () => {
      generation.current++;
      if (document.visibilityState === "visible") {
        clearTimeout(timer);
        if (automatic) {
          if (ticking) again = true;
          else void tick();
        }
      } else clearTimeout(timer);
    };
    void tick();
    document.addEventListener("visibilitychange", visible);
    return () => {
      stopped = true;
      invalidate();
      clearTimeout(timer);
      document.removeEventListener("visibilitychange", visible);
    };
  }, [load, automatic, invalidate]);
  async function login(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    const form = new FormData(event.currentTarget);
    try {
      await request("/api/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: form.get("email"),
          password: form.get("password"),
          totp: form.get("totp"),
        }),
      });
      await initialize();
    } catch (e) {
      onError(e);
    } finally {
      setBusy(false);
    }
  }
  async function logout() {
    const csrf = session?.csrf;
    exit();
    setError("");
    try {
      await request("/api/logout", {
        method: "POST",
        headers: { "x-csrf-token": csrf ?? "" },
      });
    } catch {
      setError(
        "Sortie locale effectuée. La révocation distante n’a pas pu être confirmée.",
      );
    }
  }
  async function updateProfile(
    event: React.FormEvent<HTMLFormElement>,
    id: string,
  ) {
    event.preventDefault();
    if (!session || mutationFlight.current) return;
    mutationFlight.current = true;
    const revision = generation.current;
    setBusy(true);
    const form = new FormData(event.currentTarget);
    try {
      await request("/api/core/admin/staff/" + id, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          "x-csrf-token": session.csrf,
        },
        body: JSON.stringify({
          adminProfile: form.get("profile"),
          reason: form.get("reason"),
        }),
      });
      if (revision === generation.current) await load();
    } catch (e) {
      if (revision === generation.current) onError(e);
    } finally {
      mutationFlight.current = false;
      if (revision === generation.current) setBusy(false);
    }
  }
  return {
    session,
    checking,
    error,
    busy,
    module,
    kitchens,
    kitchen,
    page,
    search,
    automatic,
    sync,
    loading,
    dashboard,
    orders,
    staff,
    generation,
    load,
    login,
    logout,
    updateProfile,
    exit,
    setModule,
    setPage,
    setSearch,
    setQuery,
    setKitchen,
    setAutomatic,
  };
}
