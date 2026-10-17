// Synthetic Core support fixture. No customer data or external provider calls.
const ticket = "60000000-0000-4000-8000-000000000001";
const accountId = "60000000-0000-4000-8000-000000000099";
const generalId = "60000000-0000-4000-8000-000000000100";
const customerId = "70000000-0000-4000-8000-000000000001";
let replies, receipts, stage, statuses;
export function resetSupport() {
  replies = [];
  receipts = new Map();
  stage = "RECEIVED";
  statuses = new Map();
}
resetSupport();
const row = (id, subject, account = false) => ({
  id,
  userId: customerId,
  orderId: account || id === generalId ? null : ticket,
  subject,
  status: statuses.get(id) ?? "OPEN",
  createdAt: "2026-10-17T10:00:00.000Z",
  updatedAt: "2026-10-17T11:00:00.000Z",
  deletionRequested: account,
});
export function supportFixture(url, method, input, key) {
  if (url.pathname === "/__fixture/support")
    return { data: { replies: replies.length, stage } };
  if (url.pathname.endsWith("/admin/support/tickets")) {
    const account = url.searchParams.get("kind") === "account";
    const page = Number(url.searchParams.get("page") ?? 1),
      search = url.searchParams.get("search"),
      status = url.searchParams.get("status");
    let all = account
      ? [
          row(accountId, "Demande de suppression du compte", true),
          row(generalId, "Assistance générale synthétique"),
        ]
      : Array.from({ length: 26 }, (_, i) =>
          row(
            "60000000-0000-4000-8000-" + String(i + 1).padStart(12, "0"),
            i === 0
              ? "Question commande synthétique"
              : "Ticket synthétique " + (i + 1),
          ),
        );
    if (search) all = all.filter((t) => (t.subject + t.id).includes(search));
    if (status) all = all.filter((t) => t.status === status);
    return {
      data: {
        items: all.slice((page - 1) * 25, page * 25),
        page,
        limit: 25,
        hasMore: all.length > page * 25,
      },
    };
  }
  const found = url.pathname.match(
    /\/(?:admin\/)?support\/tickets\/([0-9a-f-]{36})(?:\/(messages|status|account-review))?$/i,
  );
  if (!found) return null;
  const [, id, action] = found;
  if (method === "GET" && !action)
    return {
      data: {
        ticket: row(
          id,
          id === accountId
            ? "Demande de suppression du compte"
            : id === generalId
              ? "Assistance générale synthétique"
              : "Question commande synthétique",
          id === accountId,
        ),
        customer: {
          id: customerId,
          displayName: "Client synthétique du support",
        },
        order:
          id === accountId || id === generalId
            ? null
            : {
                id: ticket,
                kitchenId: "10000000-0000-4000-8000-000000000001",
                status: "CONFIRMED",
                paymentStatus: "SUCCEEDED",
                productionStatus: "QUEUED",
                deliveryStatus: "UNASSIGNED",
              },
        accountRequest:
          id === accountId
            ? {
                stage,
                reviewedAt: null,
                effectiveDeletion: false,
                confirmationAvailable: false,
              }
            : null,
      },
    };
  if (method === "GET" && action === "messages")
    return {
      data: {
        items: url.searchParams.has("cursor")
          ? [
              {
                id: "old-message",
                ticketId: id,
                body: "Message initial synthétique",
                fromUser: true,
                createdAt: "2026-10-17T09:00:00.000Z",
              },
            ]
          : [
              ...replies.filter((m) => m.ticketId === id),
              {
                id: "initial-message",
                ticketId: id,
                body: "Bonjour, je souhaite une réponse.",
                fromUser: true,
                createdAt: "2026-10-17T10:00:00.000Z",
              },
            ],
        nextCursor: url.searchParams.has("cursor")
          ? null
          : "80000000-0000-4000-8000-000000000001",
      },
    };
  if (receipts.has(key)) return receipts.get(key);
  let data;
  if (action === "messages" && method === "POST") {
    data = {
      id: "reply-" + replies.length,
      ticketId: id,
      body: input.body,
      fromUser: false,
      createdAt: new Date().toISOString(),
    };
    replies.unshift(data);
    statuses.set(id, "IN_PROGRESS");
  } else if (action === "status" && method === "PATCH") {
    statuses.set(id, input.status);
    data = row(id, "Ticket synthétique");
  } else if (action === "account-review" && method === "POST") {
    stage = input.stage;
    data = { stage, effectiveDeletion: false, confirmationAvailable: false };
  } else return { status: 404, data: {} };
  const result = { data };
  receipts.set(key, result);
  return result;
}
