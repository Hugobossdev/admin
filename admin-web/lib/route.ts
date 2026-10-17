import { cookiePolicy, nameForSession } from "./cookie-policy";
import "server-only";
import { NextRequest, NextResponse } from "next/server";
import { BffError, CoreClient, verifyOrigin, verifyCsrf } from "./bff";
import { sessionStore } from "./session-store";
const policy = cookiePolicy(process.env.NODE_ENV === "production");
export const cookieName = policy.prefix;
export function core() {
  if (
    process.env.NODE_ENV === "production" &&
    (!process.env.APP_ORIGIN?.startsWith("https://") ||
      !process.env.ADMIN_REDIS_URL ||
      !process.env.CORE_API_URL)
  )
    throw new BffError(503, "Configuration de production incomplète.");
  return new CoreClient(
    sessionStore(),
    process.env.CORE_API_URL ?? "http://127.0.0.1:3000/api/v1",
  );
}
export function sessionCookie(id: string) {
  return nameForSession(cookieName, id);
}
export function sessionCookies(req: NextRequest) {
  return req.cookies
    .getAll()
    .filter(
      (c) =>
        c.name.startsWith(cookieName + "-") &&
        /^[A-Za-z0-9_-]{43}$/.test(c.value),
    );
}
export async function idFrom(req: NextRequest) {
  const candidates = sessionCookies(req).slice(0, 16);
  const sessions = await Promise.all(
    candidates.map(async (c) => ({
      id: c.value,
      session: await sessionStore().get(c.value),
    })),
  );
  const current = sessions
    .filter((row) => row.session)
    .sort(
      (a, b) => (b.session?.createdAt ?? 0) - (a.session?.createdAt ?? 0),
    )[0];
  if (!current) throw new BffError(401, "Connexion requise.");
  return current.id;
}
export function cookieOptions() {
  return policy.options;
}
export function response(data: unknown, status = 200) {
  return NextResponse.json(
    { data },
    { status, headers: { "Cache-Control": "no-store" } },
  );
}
export function failure(error: unknown, req?: NextRequest) {
  const status = error instanceof BffError ? error.status : 503;
  const res = NextResponse.json(
    {
      error: {
        message:
          error instanceof BffError ? error.message : "Service indisponible.",
      },
    },
    { status, headers: { "Cache-Control": "no-store" } },
  );
  if (status === 401 && req)
    for (const old of sessionCookies(req))
      res.cookies.set(old.name, "", { ...cookieOptions(), maxAge: 0 });
  return res;
}
export async function protect(req: NextRequest, csrf = true) {
  verifyOrigin(
    req.headers.get("origin"),
    process.env.APP_ORIGIN ?? "http://127.0.0.1:3001",
  );
  if (csrf) {
    const s = await sessionStore().get(await idFrom(req));
    if (!s) throw new BffError(401, "Session expirée.");
    verifyCsrf(req.headers.get("x-csrf-token"), s.csrf);
  }
}
export async function readBody(req: NextRequest) {
  const reader = req.body?.getReader();
  if (!reader) throw new BffError(400, "Contenu requis.");
  let size = 0;
  const chunks: Uint8Array[] = [];
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > 16384) {
      await reader.cancel();
      throw new BffError(413, "Contenu trop volumineux.");
    }
    chunks.push(value);
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8")) as unknown;
  } catch {
    throw new BffError(400, "JSON invalide.");
  }
}
