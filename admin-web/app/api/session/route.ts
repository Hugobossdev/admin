import { BffError } from "../../../lib/bff";
import { NextRequest } from "next/server";
import { core, failure, idFrom, response } from "../../../lib/route";
import type { components } from "../../../../packages/api-contracts/core";
export async function GET(req: NextRequest) {
  try {
    const client = core(),
      id = await idFrom(req);
    const capabilities = await client.request<
      components["schemas"]["CapabilitiesContract"]
    >(id, "/admin/capabilities");
    const user = await client.request<{ displayName: string | null }>(
      id,
      "/me",
    );
    const session = await client.store.get(id);
    if (!session) throw new BffError(401, "Session terminée.");
    return response({
      user: { displayName: user.displayName },
      capabilities,
      csrf: session.csrf,
    });
  } catch (e) {
    return failure(e, req);
  }
}
