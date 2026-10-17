import { NextRequest } from "next/server";
import { BffError } from "../../../../lib/bff";
import {
  core,
  failure,
  idFrom,
  protect,
  readBody,
  response,
} from "../../../../lib/route";
type Context = { params: Promise<{ path: string[] }> };
const reads = new Set([
  "admin/kitchens",
  "admin/dashboard",
  "admin/orders",
  "admin/staff",
  "admin/dispatch/jobs",
  "admin/drivers",
  "admin/mutation-intents",
  "admin/support/tickets",
  "admin/catalog/products",
  "admin/ingredients",
  "admin/recipes",
]);
export async function GET(req: NextRequest, context: Context) {
  try {
    const { path } = await context.params;
    const route = path.join("/");
    const uuid = '[0-9a-f-]{36}';
    if (!reads.has(route) && !new RegExp(`^admin/catalog/products/${uuid}$`, 'i').test(route) && !new RegExp(`^admin/dispatch/jobs/${uuid}(?:/(?:offers|tracking|map))?$`, 'i').test(route)
      && !new RegExp(`^admin/recipes/${uuid}$`, 'i').test(route)
      && !new RegExp(`^admin/drivers/${uuid}(?:/documents/${uuid}/download-url)?$`, 'i').test(route)
      && !new RegExp(`^admin/mutation-intents/${uuid}$`, 'i').test(route)
      && !new RegExp(`^admin/support/tickets/${uuid}$`, 'i').test(route)
      && !new RegExp(`^support/tickets/${uuid}/messages$`, 'i').test(route)) throw new BffError(404, "Module non raccordé.");
    const query = new URLSearchParams();
    for (const [key, value] of req.nextUrl.searchParams) {
      if (
        !["page", "limit", "offset", "status", "kitchenId", "search", "range", "view", "operationGroup", "kind", "cursor"].includes(
          key,
        ) ||
        value.length > 200
      )
        throw new BffError(400, "Filtre invalide.");
      query.set(key, value);
    }
    return response(
      await core().request(await idFrom(req), "/" + route + "?" + query),
    );
  } catch (e) {
    return failure(e, req);
  }
}
export async function POST(req: NextRequest, context: Context) {
  try {
    await protect(req);
    const { path } = await context.params;
    const route = path.join('/');
    if (route === 'admin/recipes') return await saveRecipeRequest(req, route, 'POST');
    const uuid = '[0-9a-f-]{36}';
    if (route !== 'admin/mutation-intents' && !new RegExp(`^admin/catalog/products/${uuid}/preview$`, 'i').test(route) && !new RegExp(`^admin/mutation-intents/${uuid}/(?:execute|abandon|acknowledge)$`, 'i').test(route)
      && !new RegExp(`^admin/dispatch/jobs/${uuid}/expire-offers$`, 'i').test(route)
      && !new RegExp(`^admin/dispatch/orders/${uuid}/pickup-code$`, 'i').test(route)
      && !new RegExp(`^admin/drivers/${uuid}/(?:approve|reject)$`, 'i').test(route)
      && !new RegExp(`^admin/support/tickets/${uuid}/account-review$`, 'i').test(route)
      && !new RegExp(`^support/tickets/${uuid}/messages$`, 'i').test(route)) throw new BffError(404, 'Action non raccordée.');
    const key = req.headers.get('idempotency-key');
    if (key && !/^[0-9a-f-]{36}$/i.test(key)) throw new BffError(400, 'Clé de mutation invalide.');
    return response(await core().request(await idFrom(req), '/' + route, 'POST', await readBody(req), key ?? undefined));
  } catch (e) { return failure(e, req); }
}
async function saveRecipeRequest(req: NextRequest, route: string, method: string) {
  const key = req.headers.get('idempotency-key');
  if (!key || !/^[0-9a-f-]{36}$/i.test(key)) throw new BffError(400, 'Clé de mutation requise.');
  const body = await readBody(req) as Record<string, unknown>;
  if (!Number.isInteger(body.expectedVersion) || typeof body.reason !== 'string' || body.reason.trim().length < 3) throw new BffError(400, 'Version et motif requis.');
  return response(await core().request(await idFrom(req), '/' + route, method, body, key));
}
export async function PUT(req: NextRequest, context: Context) {
  try {
    await protect(req);
    const { path } = await context.params;
    const route = path.join('/');
    if (!/^admin\/recipes\/[0-9a-f-]{36}$/i.test(route)) throw new BffError(404, 'Action non raccordée.');
    return await saveRecipeRequest(req, route, 'PUT');
  } catch (e) { return failure(e, req); }
}
export async function PATCH(req: NextRequest, context: Context) {
  try {
    await protect(req);
    const { path } = await context.params;
    if (/^admin\/catalog\/products\/[0-9a-f-]{36}\/configuration$/i.test(path.join('/'))) {
      const key = req.headers.get('idempotency-key');
      if (!key || !/^[0-9a-f-]{36}$/i.test(key)) throw new BffError(400, 'Clé de mutation requise.');
      return response(await core().request(await idFrom(req), '/' + path.join('/'), 'PATCH', await readBody(req), key));
    }
    if (
      !/^support\/tickets\/[0-9a-f-]{36}\/status$/i.test(path.join('/')) && (path.length !== 3 ||
      path[0] !== "admin" ||
      path[1] !== "staff" ||
      !/^[0-9a-f-]{36}$/i.test(path[2]))
    )
      throw new BffError(404, "Action non raccordée.");
    return response(
      await core().request(
        await idFrom(req),
        "/" + path.join("/"),
        "PATCH",
        await readBody(req),
      ),
    );
  } catch (e) {
    return failure(e, req);
  }
}
