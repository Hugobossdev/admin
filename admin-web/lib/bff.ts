import { randomBytes, timingSafeEqual } from "node:crypto";
import type { Session, Store } from "./session-store";
export class BffError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}
export function verifyOrigin(origin: string | null, expected: string) {
  if (origin !== new URL(expected).origin)
    throw new BffError(403, "Origine refusée.");
}
export function verifyCsrf(value: string | null, expected: string) {
  const a = Buffer.from(value ?? ""),
    b = Buffer.from(expected);
  if (a.length !== b.length || !timingSafeEqual(a, b))
    throw new BffError(403, "Protection de session invalide.");
}
export type Tokens = {
  accessToken: string;
  refreshToken: string;
  refreshExpiresAt: string;
};
export class CoreClient {
  constructor(
    readonly store: Store,
    readonly base: string,
    readonly transport: typeof fetch = fetch,
  ) {
    const url = new URL(base);
    if (
      !["http:", "https:"].includes(url.protocol) ||
      url.username ||
      url.password
    )
      throw Error("CORE_API_URL invalide");
    if (
      process.env.NODE_ENV === "production" &&
      url.protocol !== "https:" &&
      !["127.0.0.1", "localhost", "api"].includes(url.hostname)
    )
      throw Error("HTTPS Core API requis hors réseau interne explicite.");
  }
  async raw(path: string, access?: string, method = "GET", body?: unknown, key?: string) {
    try {
      return await this.transport(this.base + path, {
        method,
        headers: {
          "Content-Type": "application/json",
          ...(access ? { Authorization: "Bearer " + access } : {}),
          ...(key ? { 'Idempotency-Key': key } : {}),
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
        cache: "no-store",
        redirect: "error",
        signal: AbortSignal.timeout(20000),
      });
    } catch {
      throw new BffError(503, "Core API indisponible.");
    }
  }
  async decode<T>(r: Response): Promise<T> {
    if (!r.ok) {
      let message =
        r.status === 401
          ? "Session expirée."
          : r.status === 403
            ? "Accès refusé."
            : "La requête a échoué.";
      if (
        [400, 409, 422, 429].includes(r.status) &&
        r.headers.get("content-type")?.includes("application/json")
      ) {
        const body = (await r.json()) as { error?: { message?: unknown } };
        if (
          typeof body.error?.message === "string" &&
          body.error.message.length <= 500
        )
          message = body.error.message;
      }
      throw new BffError(r.status, message);
    }
    const value = (await r.json()) as { data: T };
    return value.data;
  }
  async login(body: unknown) {
    const tokens = await this.decode<Tokens>(
      await this.raw("/admin/auth/login", undefined, "POST", body),
    );
    if (
      !tokens.accessToken ||
      !tokens.refreshToken ||
      !Number.isFinite(Date.parse(tokens.refreshExpiresAt)) ||
      Date.parse(tokens.refreshExpiresAt) <= Date.now()
    )
      throw new BffError(502, "Session serveur invalide.");
    const id = randomBytes(32).toString("base64url");
    const session: Session = {
      createdAt: Date.now(),
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken,
      csrf: randomBytes(32).toString("base64url"),
      expiresAt: Math.min(
        Date.parse(tokens.refreshExpiresAt),
        Date.now() + 8 * 3600000,
      ),
    };
    await this.store.create(id, session);
    return { id, session };
  }
  async refresh(id: string, stale: Session) {
    const owner = randomBytes(16).toString("hex");
    if (!(await this.store.lock(id, owner))) {
      for (let i = 0; i < 30; i++) {
        await new Promise((resolve) => setTimeout(resolve, 100));
        const current = await this.store.get(id);
        if (!current) throw new BffError(401, "Session expirée.");
        if (
          current.accessToken !== stale.accessToken ||
          current.refreshToken !== stale.refreshToken
        )
          return current;
      }
      throw new BffError(503, "Renouvellement en cours. Réessayez.");
    }
    try {
      const current = await this.store.get(id);
      if (!current) throw new BffError(401, "Session expirée.");
      if (
        current.accessToken !== stale.accessToken ||
        current.refreshToken !== stale.refreshToken
      )
        return current;
      let tokens: Tokens;
      try {
        tokens = await this.decode<Tokens>(
          await this.raw("/auth/refresh", undefined, "POST", {
            refreshToken: current.refreshToken,
          }),
        );
      } catch {
        await this.store.remove(id);
        throw new BffError(401, "Reconnectez-vous pour renouveler la session.");
      }
      if (!tokens.accessToken || !tokens.refreshToken) {
        await this.store.remove(id);
        throw new BffError(401, "Renouvellement invalide.");
      }
      const next = {
        ...current,
        accessToken: tokens.accessToken,
        refreshToken: tokens.refreshToken,
      };
      if (!(await this.store.replace(id, current.accessToken, next)))
        throw new BffError(401, "Session terminée.");
      return next;
    } finally {
      await this.store.unlock(id, owner);
    }
  }
  async request<T>(
    id: string,
    path: string,
    method = "GET",
    body?: unknown,
    key?: string,
  ): Promise<T> {
    let session = await this.store.get(id);
    if (!session) throw new BffError(401, "Session expirée.");
    let response = await this.raw(path, session.accessToken, method, body, key);
    if (response.status === 401) {
      session = await this.refresh(id, session);
      response = await this.raw(path, session.accessToken, method, body, key);
    }
    if (response.status === 401) await this.store.remove(id);
    return this.decode<T>(response);
  }
  async logout(id: string) {
    const current = await this.store.get(id);
    await this.store.remove(id);
    if (current) {
      try {
        const r = await this.raw("/auth/logout", current.accessToken, "POST");
        if (!r.ok) return false;
      } catch {
        return false;
      }
    }
    return true;
  }
}
