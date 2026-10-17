"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import type { components } from "../../packages/api-contracts/core";
import type { Session } from "../lib/admin-contracts";
import { request, RequestError } from "../lib/browser-api";
type TicketPage = components["schemas"]["SupportPageContract"];
type Detail = components["schemas"]["SupportDetailContract"];
type Messages = components["schemas"]["SupportMessagesContract"];
type Pending = { path: string; method: string; body: object; key: string };
const labels = { OPEN: "Ouvert", IN_PROGRESS: "En cours", RESOLVED: "Résolu" };
export function Support({
  session,
  kitchen,
  refresh,
  expired,
  openOrder,
}: {
  session: Session;
  kitchen: string;
  refresh: string;
  expired: () => void;
  openOrder: (id: string, kitchenId: string) => void;
}) {
  const [kind, setKind] = useState("tickets"),
    [status, setStatus] = useState(""),
    [search, setSearch] = useState(""),
    [query, setQuery] = useState(""),
    [page, setPage] = useState(1);
  const [rows, setRows] = useState<TicketPage | null>(null),
    [selected, setSelected] = useState(""),
    [detail, setDetail] = useState<Detail | null>(null),
    [messages, setMessages] = useState<Messages | null>(null),
    [cursors, setCursors] = useState<string[]>([]);
  const [body, setBody] = useState(""),
    [reason, setReason] = useState(""),
    [error, setError] = useState(""),
    [notice, setNotice] = useState(""),
    [busy, setBusy] = useState(false),
    [loading, setLoading] = useState(false),
    [version, setVersion] = useState(0),
    [pending, setPending] = useState<Pending | null>(null);
  const revision = useRef(0),
    flight = useRef(false),
    mounted = useRef(true);
  const invalidate = useCallback(() => {
    revision.current++;
  }, []);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);
  const account = kind === "account",
    global = kitchen === "global" || !kitchen;
  const canWrite =
    session.capabilities.permissions.includes("support.write") &&
    (!global || account);
  const onError = useCallback(
    (e: unknown) => {
      if (e instanceof RequestError && e.status === 401) expired();
      else setError(e instanceof Error ? e.message : "Support indisponible.");
    },
    [expired],
  );
  useEffect(() => {
    const current = ++revision.current;
    setLoading(true);
    setError("");
    const params = new URLSearchParams({
      page: String(page),
      limit: "25",
      kind,
      search: query,
    });
    if (status) params.set("status", status);
    if (!account && !global) params.set("kitchenId", kitchen);
    void (async () => {
      const list = await request<TicketPage>(
        "/api/core/admin/support/tickets?" + params,
      );
      if (current !== revision.current) return;
      setRows(list);
      if (selected) {
        const [next, conversation] = await Promise.all([
          request<Detail>("/api/core/admin/support/tickets/" + selected),
          request<Messages>(
            "/api/core/support/tickets/" + selected + "/messages?limit=25",
          ),
        ]);
        if (current !== revision.current) return;
        setDetail(next);
        setMessages(conversation);
        setCursors([]);
      }
    })()
      .catch((e) => {
        if (current === revision.current) {
          setRows(null);
          setDetail(null);
          setMessages(null);
          onError(e);
        }
      })
      .finally(() => {
        if (current === revision.current) setLoading(false);
      });
    return invalidate;
  }, [
    account,
    global,
    kitchen,
    kind,
    page,
    query,
    refresh,
    selected,
    status,
    version,
    onError,
    invalidate,
  ]);
  const reset = () => {
    revision.current++;
    setRows(null);
    setSelected("");
    setDetail(null);
    setMessages(null);
    setPage(1);
    setError("");
    setNotice("");
  };
  async function mutate(action: Pending) {
    if (flight.current) return;
    flight.current = true;
    setBusy(true);
    setPending(action);
    setError("");
    setNotice("");
    try {
      await request("/api/core/" + action.path, {
        method: action.method,
        headers: {
          "Content-Type": "application/json",
          "x-csrf-token": session.csrf,
          "idempotency-key": action.key,
        },
        body: JSON.stringify(action.body),
      });
      if (!mounted.current) return;
      setPending(null);
      setBody("");
      setReason("");
      setNotice("Action confirmée par le serveur.");
      setVersion((v) => v + 1);
    } catch (e) {
      if (!mounted.current) return;
      // Keep the exact payload and key after an ambiguous transport/server failure.
      if (
        e instanceof RequestError &&
        e.status >= 400 &&
        e.status < 500 &&
        e.status !== 408 &&
        e.status !== 429
      )
        setPending(null);
      onError(e);
    } finally {
      flight.current = false;
      setBusy(false);
    }
  }
  function send(path: string, method: string, payload: object) {
    void mutate({ path, method, body: payload, key: crypto.randomUUID() });
  }
  async function older() {
    const cursor = messages?.nextCursor;
    if (!cursor || flight.current) return;
    if (cursors.includes(cursor)) {
      setError("Pagination interrompue : curseur répété.");
      return;
    }
    flight.current = true;
    setBusy(true);
    const current = revision.current;
    try {
      const next = await request<Messages>(
        "/api/core/support/tickets/" +
          selected +
          "/messages?limit=25&cursor=" +
          encodeURIComponent(cursor),
      );
      if (current !== revision.current) return;
      setMessages((old) =>
        old
          ? {
              items: [
                ...old.items,
                ...next.items.filter(
                  (m) => !old.items.some((x) => x.id === m.id),
                ),
              ],
              nextCursor: next.nextCursor,
            }
          : next,
      );
      setCursors((old) => [...old, cursor]);
    } catch (e) {
      if (current === revision.current) onError(e);
    } finally {
      flight.current = false;
      setBusy(false);
    }
  }
  const locked = busy || !!pending;
  return (
    <div className="support">
      <p>
        Conversations partagées avec Express. Les réponses et statuts sont
        enregistrés par le Core API.
      </p>
      <form
        className="search"
        onSubmit={(e) => {
          e.preventDefault();
          reset();
          setQuery(search.trim());
        }}
      >
        <label>
          File de support
          <select
            aria-label="File de support"
            value={kind}
            disabled={locked}
            onChange={(e) => {
              reset();
              setKind(e.target.value);
            }}
          >
            <option value="tickets">Tickets de la cuisine</option>
            {session.capabilities.role === "ADMIN" && (
              <option value="account">
                Assistance et demandes du compte · globales
              </option>
            )}
          </select>
        </label>
        <label>
          Statut du ticket
          <select
            aria-label="Statut du ticket"
            value={status}
            disabled={locked}
            onChange={(e) => {
              reset();
              setStatus(e.target.value);
            }}
          >
            <option value="">Tous</option>
            {Object.entries(labels).map(([v, text]) => (
              <option key={v} value={v}>
                {text}
              </option>
            ))}
          </select>
        </label>
        <label>
          Rechercher un ticket
          <input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            maxLength={100}
            placeholder="Sujet ou identifiant ticket, client, commande"
            disabled={locked}
          />
        </label>
        <button disabled={locked}>Rechercher</button>
      </form>
      {account && (
        <p className="panel">
          Périmètre global du compte, indépendant de la cuisine sélectionnée.
          Assistance générale sans commande et demandes officielles identifiées
          par leur reçu. Fermer un ticket ne supprime aucune donnée.
        </p>
      )}
      {loading && <p role="status">Lecture du support…</p>}
      {error && (
        <div className="error" role="alert">
          {error}{" "}
          <button
            className="secondary"
            onClick={() => setVersion((v) => v + 1)}
            disabled={busy}
          >
            Relire les données
          </button>
        </div>
      )}
      {notice && <p role="status">{notice}</p>}
      {pending && (
        <section className="panel">
          <h2>Confirmation de l’action en attente</h2>
          <p>
            La réponse réseau ne prouve pas un échec. Reprenez exactement la
            même action avant de créer une autre réponse. Une fermeture de cette
            page interrompt ce suivi local.
          </p>
          <button disabled={busy} onClick={() => void mutate(pending)}>
            Reprendre la même action
          </button>
        </section>
      )}
      {rows && (
        <>
          <p>
            Page {rows.page} · {rows.items.length} ticket(s) affiché(s)
          </p>
          {!rows.items.length && (
            <p className="panel">Aucun ticket dans ce périmètre.</p>
          )}
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Ticket</th>
                  <th>Statut</th>
                  <th>Dernière modification</th>
                  <th>Conversation</th>
                </tr>
              </thead>
              <tbody>
                {rows.items.map((t) => (
                  <tr key={t.id}>
                    <td>
                      {t.subject}
                      <small>{t.id}</small>
                      {t.deletionRequested && (
                        <small>Demande de suppression enregistrée</small>
                      )}
                    </td>
                    <td>{labels[t.status]}</td>
                    <td>{new Date(t.updatedAt).toLocaleString("fr-FR")}</td>
                    <td>
                      <button
                        className="secondary"
                        disabled={locked}
                        onClick={() => {
                          setDetail(null);
                          setMessages(null);
                          setNotice("");
                          setBody("");
                          setReason("");
                          setSelected(t.id);
                          setVersion((v) => v + 1);
                        }}
                        aria-label={"Ouvrir le ticket " + t.id}
                      >
                        Ouvrir
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="pagination">
            <button
              disabled={loading || locked || page === 1}
              onClick={() => {
                reset();
                setPage(page - 1);
              }}
            >
              Précédent
            </button>
            <button
              disabled={loading || locked || !rows.hasMore}
              onClick={() => {
                reset();
                setPage(page + 1);
              }}
            >
              Suivant
            </button>
          </div>
        </>
      )}
      {detail && (
        <section className="panel support-detail">
          <h2>{detail.ticket.subject}</h2>
          <p>
            Ticket {detail.ticket.id} · {labels[detail.ticket.status]}
          </p>
          {detail.customer && (
            <p>
              Client autorisé : {detail.customer.displayName ?? "Client"} ·{" "}
              {detail.customer.id}
            </p>
          )}
          {detail.order && (
            <section aria-label="Commande liée autorisée">
              <h3>Commande liée</h3>
              <p>{detail.order.id}</p>
              <button
                className="secondary"
                disabled={locked}
                onClick={() => {
                  if (detail.order)
                    openOrder(detail.order.id, detail.order.kitchenId);
                }}
              >
                Voir la commande
              </button>
              <p>
                Commande : {detail.order.status} · Paiement :{" "}
                {detail.order.paymentStatus} · Production :{" "}
                {detail.order.productionStatus} · Livraison :{" "}
                {detail.order.deliveryStatus}
              </p>
            </section>
          )}
          {detail.accountRequest && (
            <section className="account-request">
              <h3>Suivi de la demande du compte</h3>
              <ol>
                <li>Réception enregistrée</li>
                <li>
                  Vérification :{" "}
                  {detail.accountRequest.stage === "RECEIVED"
                    ? "à effectuer"
                    : "enregistrée"}
                </li>
                <li>
                  Traitement :{" "}
                  {detail.accountRequest.stage === "PROCESSING"
                    ? "en cours"
                    : "non démarré"}
                </li>
                <li>Confirmation de suppression : indisponible</li>
              </ol>
              <p>
                Aucune suppression ni anonymisation effectuée. Politique de
                conservation et procédure de traitement à valider, notamment
                pour les opérations ou contentieux ouverts.
              </p>
              {canWrite && detail.accountRequest.stage !== "PROCESSING" && (
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    send(
                      "admin/support/tickets/" + selected + "/account-review",
                      "POST",
                      {
                        stage:
                          detail.accountRequest?.stage === "RECEIVED"
                            ? "VERIFIED"
                            : "PROCESSING",
                        reason: reason.trim(),
                      },
                    );
                  }}
                >
                  <label>
                    Motif et vérifications effectuées
                    <textarea
                      required
                      minLength={3}
                      maxLength={500}
                      value={reason}
                      onChange={(e) => setReason(e.target.value)}
                      disabled={locked}
                    />
                  </label>
                  <button disabled={locked || loading}>
                    {detail.accountRequest.stage === "RECEIVED"
                      ? "Enregistrer la vérification"
                      : "Démarrer le traitement"}
                  </button>
                </form>
              )}
            </section>
          )}
          <h3>Messages · plus récents en premier</h3>
          {messages && (
            <>
              <ol className="support-messages">
                {messages.items.map((m) => (
                  <li key={m.id}>
                    <strong>{m.fromUser ? "Client" : "Équipe support"}</strong>
                    <time dateTime={m.createdAt}>
                      {new Date(m.createdAt).toLocaleString("fr-FR")}
                    </time>
                    <p>{m.body}</p>
                  </li>
                ))}
              </ol>
              {!messages.items.length && <p>Aucun message.</p>}
              {messages.nextCursor && (
                <button
                  className="secondary"
                  disabled={busy || loading}
                  onClick={() => void older()}
                >
                  Messages plus anciens
                </button>
              )}
            </>
          )}
          {canWrite ? (
            <>
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  send("support/tickets/" + selected + "/messages", "POST", {
                    body: body.trim(),
                  });
                }}
              >
                <label>
                  Réponse au client
                  <textarea
                    required
                    minLength={1}
                    maxLength={4000}
                    value={body}
                    onChange={(e) => setBody(e.target.value)}
                    disabled={locked}
                  />
                </label>
                <button disabled={locked || loading || !body.trim()}>
                  Envoyer la réponse
                </button>
              </form>
              <div className="support-actions">
                {Object.entries(labels)
                  .filter(([v]) => v !== detail.ticket.status)
                  .map(([v, text]) => (
                    <button
                      className="secondary"
                      key={v}
                      disabled={locked || loading}
                      onClick={() =>
                        send(
                          "support/tickets/" + selected + "/status",
                          "PATCH",
                          { status: v },
                        )
                      }
                    >
                      Marquer {text.toLowerCase()}
                    </button>
                  ))}
              </div>
            </>
          ) : (
            <p>Lecture seule dans ce périmètre ou avec vos permissions.</p>
          )}
        </section>
      )}
    </div>
  );
}
