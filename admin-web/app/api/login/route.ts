import { NextRequest } from "next/server";
import {
  cookieOptions,
  core,
  failure,
  protect,
  readBody,
  response,
  sessionCookie,
  sessionCookies,
} from "../../../lib/route";
export async function POST(req: NextRequest) {
  try {
    await protect(req, false);
    const client = core(),
      previous = sessionCookies(req);
    await Promise.all(previous.map((c) => client.store.remove(c.value)));
    const { id, session } = await client.login(await readBody(req));
    const res = response({ success: true });
    for (const old of previous)
      res.cookies.set(old.name, "", { ...cookieOptions(), maxAge: 0 });
    res.cookies.set(sessionCookie(id), id, {
      ...cookieOptions(),
      maxAge: Math.floor((session.expiresAt - Date.now()) / 1000),
    });
    return res;
  } catch (e) {
    return failure(e, req);
  }
}
