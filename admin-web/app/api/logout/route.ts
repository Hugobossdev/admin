import { NextRequest } from "next/server";
import {
  cookieOptions,
  core,
  failure,
  idFrom,
  protect,
  response,
  sessionCookies,
} from "../../../lib/route";
export async function POST(req: NextRequest) {
  let authorized = false;
  try {
    await protect(req);
    authorized = true;
    const client = core(),
      id = await idFrom(req);
    await Promise.all(
      sessionCookies(req)
        .filter((c) => c.value !== id)
        .map((c) => client.store.remove(c.value)),
    );
    await client.logout(id);
    const res = response({ success: true });
    for (const old of sessionCookies(req))
      res.cookies.set(old.name, "", { ...cookieOptions(), maxAge: 0 });
    return res;
  } catch (e) {
    const res = failure(e, req);
    if (authorized)
      for (const old of sessionCookies(req))
        res.cookies.set(old.name, "", { ...cookieOptions(), maxAge: 0 });
    return res;
  }
}
