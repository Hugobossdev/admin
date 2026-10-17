"use client";
import type { Session } from "../lib/admin-contracts";
import { useDispatch } from "../lib/use-dispatch";
import { xof } from "../lib/format";
import { useState } from "react";
import Image from "next/image";
function Pager({
  offset,
  more,
  busy,
  change,
  label,
}: {
  offset: number;
  more: boolean;
  busy: boolean;
  change: (n: number) => void;
  label: string;
}) {
  return (
    <nav className="pagination" aria-label={label}>
      <button
        className="secondary"
        disabled={busy || offset === 0}
        onClick={() => change(offset - 25)}
      >
        Précédent
      </button>
      <span>Page {offset / 25 + 1}</span>
      <button
        className="secondary"
        disabled={busy || !more}
        onClick={() => change(offset + 25)}
      >
        Suivant
      </button>
    </nav>
  );
}
const date = (value: string | null | undefined) =>
  value ? new Date(value).toLocaleString("fr-FR") : "Non confirmé";
export function Dispatch({
  session,
  kitchen,
  automatic,
  refresh,
  expired,
}: {
  session: Session;
  kitchen: string;
  automatic: boolean;
  refresh: string;
  expired: () => void;
}) {
  const d = useDispatch(session, kitchen, automatic, refresh, expired);
  const [operation, setOperation] = useState("dispatch.offer");
  const write =
    session.capabilities.permissions.includes("dispatch.write") &&
    kitchen !== "global";
  const review =
    session.capabilities.role === "ADMIN" &&
    session.capabilities.permissions.includes("drivers.write");
  const detail = d.detail;
  const selectedOperation = detail?.delivery.driverId
    ? "dispatch.reassign"
    : operation;
  const activeIntent = d.intents.some(
    (i) =>
      i.resourceId === d.selected &&
      ["PREPARED", "IN_PROGRESS", "UNKNOWN"].includes(i.state),
  );
  return (
    <div className="dispatch">
      <p>
        Les offres restent des propositions jusqu’à leur acceptation. Le retrait
        et la remise sont confirmés par Dely.
      </p>
      {kitchen === "global" && (
        <p className="period">
          Lecture de toutes les cuisines. Choisissez une cuisine pour
          intervenir.
        </p>
      )}
      {d.error && (
        <div role="alert" className="error">
          {d.error}{" "}
          <button className="secondary" onClick={() => void d.load()}>
            Réessayer le dispatch
          </button>
        </div>
      )}
      {d.notice && <p role="status">{d.notice}</p>}
      {d.loading && <p role="status">Lecture des missions…</p>}
      <section className="panel">
        <h2>Missions en cours</h2>
        {!d.jobs.length && !d.loading ? (
          <p>Aucune mission dans ce périmètre.</p>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Mission / commande</th>
                  <th>Livraison</th>
                  <th>Livreur</th>
                  <th>Offres actives</th>
                  <th>Rémunération prévue</th>
                  <th>Détail</th>
                </tr>
              </thead>
              <tbody>
                {d.jobs.map((j) => (
                  <tr key={j.id}>
                    <td>
                      {j.id}
                      <small>{j.orderId}</small>
                    </td>
                    <td>{j.status}</td>
                    <td>{j.driverId ?? "Non attribuée"}</td>
                    <td>{j.offers.length}</td>
                    <td>{xof(j.fee)}</td>
                    <td>
                      <button
                        className="secondary"
                        disabled={d.busy}
                        onClick={() => d.choose(j.id)}
                        aria-label={"Ouvrir la mission " + j.id}
                      >
                        Ouvrir
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Pager
          offset={d.offset}
          more={d.hasMore}
          busy={d.loading || d.busy}
          change={d.setOffset}
          label="Pages des missions"
        />
      </section>
      {detail && (
        <section className="panel" aria-label="Détail de mission">
          <h2>Mission {detail.delivery.id}</h2>
          <div className="dispatch-facts">
            <p>
              Commande : <strong>{detail.order.status}</strong>
            </p>
            <p>
              Paiement : <strong>{detail.order.paymentStatus}</strong>
            </p>
            <p>
              Production : <strong>{detail.order.productionStatus}</strong>
            </p>
            <p>
              Livraison : <strong>{detail.delivery.status}</strong>
            </p>
          </div>
          <p>
            Retrait : {date(detail.delivery.pickedUpAt)} · Remise :{" "}
            {date(detail.delivery.deliveredAt)}
          </p>
          <h3>Offres et historique</h3>
          {d.offers.length ? (
            <ul>
              {d.offers.map((o) => (
                <li key={o.id}>
                  {o.driverId} · {o.status} · Échéance {date(o.expiresAt)}
                </li>
              ))}
            </ul>
          ) : (
            <p>Aucune offre enregistrée.</p>
          )}
          <Pager
            offset={d.offerOffset}
            more={d.moreOffers}
            busy={d.loading || d.busy}
            change={d.setOfferOffset}
            label="Pages des offres"
          />
          {write && (
            <button
              className="secondary"
              disabled={d.busy}
              onClick={() => void d.expire()}
            >
              Vérifier les offres expirées
            </button>
          )}
          {write &&
            [
              "UNASSIGNED",
              "OFFERED",
              "ASSIGNED",
              "TO_PICKUP",
              "AT_PICKUP",
            ].includes(detail.delivery.status) && (
              <form className="dispatch-form" onSubmit={d.submit}>
                <fieldset disabled={d.busy || !!d.draft || activeIntent}>
                  <legend>Préparer une intervention</legend>
                  <label>
                    Opération
                    <select
                      name="operation"
                      value={selectedOperation}
                      onChange={(e) => setOperation(e.target.value)}
                    >
                      {!detail.delivery.driverId ? (
                        <>
                          <option value="dispatch.offer">
                            Proposer une mission
                          </option>
                          <option value="dispatch.assign">
                            Attribuer directement
                          </option>
                        </>
                      ) : (
                        <option value="dispatch.reassign">
                          Réattribuer avant retrait
                        </option>
                      )}
                    </select>
                  </label>
                  <label>
                    Identifiant du livreur
                    <input
                      name="driverId"
                      required
                      pattern="[0-9a-fA-F-]{36}"
                      maxLength={36}
                      placeholder="UUID du livreur"
                    />
                  </label>
                  <p className="muted">
                    Le serveur vérifie son approbation, sa disponibilité et
                    l’absence d’autre mission active.
                  </p>
                  <label>
                    Durée de l’offre (secondes)
                    <input
                      name="expiresInSeconds"
                      type="number"
                      min={15}
                      max={300}
                      defaultValue={60}
                      required
                    />
                  </label>
                  {selectedOperation !== "dispatch.offer" && (
                    <label>
                      Motif d’attribution ou de transfert
                      <input
                        name="reason"
                        minLength={3}
                        maxLength={500}
                        required
                      />
                    </label>
                  )}
                  <button>Préparer l’action</button>
                </fieldset>
              </form>
            )}
          {d.draft && (
            <p role="alert">
              Préparation non confirmée.{" "}
              <button disabled={d.busy} onClick={() => void d.retryPrepare()}>
                Reprendre la même préparation
              </button>
            </p>
          )}
          {write &&
            ["ASSIGNED", "TO_PICKUP", "AT_PICKUP"].includes(
              detail.delivery.status,
            ) && (
              <div>
                <button
                  className="secondary"
                  disabled={d.busy}
                  onClick={() => void d.pickupCode()}
                >
                  Générer le code de retrait
                </button>
                {d.pickup && (
                  <p role="status">
                    Code à remettre au livreur :{" "}
                    <strong>{d.pickup.code}</strong> · Usage unique jusqu’au
                    retrait ou à une nouvelle génération ; ne confirme pas le
                    retrait.
                  </p>
                )}
              </div>
            )}
          <h3>Incidents opérationnels</h3>
          {detail.incidents.length ? (
            <ul>
              {detail.incidents.map((i) => (
                <li key={i.id}>
                  <strong>
                    {i.type} · {i.status}
                  </strong>
                  <p>{i.description}</p>
                  <small>{date(i.createdAt)}</small>
                </li>
              ))}
            </ul>
          ) : (
            <p>Aucun incident signalé sur cette page.</p>
          )}
          <Pager
            offset={d.incidentOffset}
            more={d.moreIncidents}
            busy={d.loading || d.busy}
            change={d.setIncidentOffset}
            label="Pages des incidents"
          />
          <h3>Position autorisée</h3>
          <p>
            Lecture ponctuelle du livreur affecté, avec consentement et mission
            active. Les positions anciennes ne sont pas affichées.
          </p>
          <div className="dispatch-actions">
            <button
              className="secondary"
              disabled={d.busy}
              onClick={() => void d.locate(false)}
            >
              Vérifier la position
            </button>
            <button
              className="secondary"
              disabled={d.busy}
              onClick={() => void d.locate(true)}
            >
              Afficher la carte Mapbox
            </button>
          </div>
          {d.tracking && (
            <p role="status">
              {
                (
                  {
                    FRESH: "Position récente",
                    STALE: "Position ancienne",
                    INACTIVE: "Mission inactive",
                    NOT_AUTHORIZED: "Localisation non autorisée",
                    UNAVAILABLE: "Position indisponible",
                  } as Record<string, string>
                )[d.tracking.state]
              }
            </p>
          )}
          {d.tracking?.point && (
            <p>
              {d.tracking.point.latitude}, {d.tracking.point.longitude} ·{" "}
              {date(d.tracking.point.recordedAt)}
            </p>
          )}
          {/* Server-produced private snapshot. No Mapbox token or remote browser request. */}
          {d.map && (
            <Image
              unoptimized
              className="dispatch-map"
              src={d.map.imageDataUrl}
              width={640}
              height={360}
              alt="Carte Mapbox de la dernière position autorisée du livreur"
            />
          )}
        </section>
      )}
      {session.capabilities.permissions.includes("dispatch.write") && (
        <section className="panel">
          <h2>Actions enregistrées et reprises</h2>
          <p>
            Une coupure ne prouve pas l’échec. Relisez l’état avant de reprendre
            avec la même clé.
          </p>
          {!d.intents.length && <p>Aucune action dispatch sur cette page.</p>}
          {d.intents.map((i) => (
            <article className="intent" key={i.key}>
              <strong>
                {i.operation} · {i.state}
              </strong>
              <small>
                {i.resourceId} · Clé {i.key}
              </small>
              <p>Contenu enregistré : {JSON.stringify(i.payload)}</p>
              {write && i.kitchenId === kitchen && (
                <div className="dispatch-actions">
                  {["PREPARED", "UNKNOWN", "IN_PROGRESS"].includes(i.state) && (
                    <button
                      disabled={d.busy}
                      onClick={() => void d.intentAction(i, "execute")}
                    >
                      Exécuter / reprendre la même action
                    </button>
                  )}
                  {i.state === "PREPARED" && (
                    <button
                      className="secondary"
                      disabled={d.busy}
                      onClick={() => void d.intentAction(i, "abandon")}
                    >
                      Abandonner avant exécution
                    </button>
                  )}
                  {["CONFIRMED", "FAILED"].includes(i.state) && (
                    <button
                      className="secondary"
                      disabled={d.busy}
                      onClick={() => void d.intentAction(i, "acknowledge")}
                    >
                      Classer le résultat
                    </button>
                  )}
                </div>
              )}
            </article>
          ))}
          <div className="pagination">
            <button
              className="secondary"
              disabled={d.loading || d.intentPage === 1}
              onClick={() => d.setIntentPage(d.intentPage - 1)}
            >
              Actions précédentes
            </button>
            <span>Page {d.intentPage}</span>
            <button
              className="secondary"
              disabled={d.loading || !d.moreIntents}
              onClick={() => d.setIntentPage(d.intentPage + 1)}
            >
              Actions suivantes
            </button>
          </div>
        </section>
      )}
      {session.capabilities.role === "ADMIN" &&
        session.capabilities.permissions.includes("drivers.read") && (
          <section className="panel">
            <h2>Livreurs et candidatures</h2>
            {!d.drivers.length && <p>Aucun livreur sur cette page.</p>}
            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>Livreur</th>
                    <th>Dossier</th>
                    <th>Disponibilité</th>
                    <th>Véhicule</th>
                    <th>Détail</th>
                  </tr>
                </thead>
                <tbody>
                  {d.drivers.map((p) => (
                    <tr key={p.userId}>
                      <td>
                        {p.fullName}
                        <small>{p.userId}</small>
                      </td>
                      <td>{p.status}</td>
                      <td>{p.availability}</td>
                      <td>{p.vehicleType}</td>
                      <td>
                        <button
                          className="secondary"
                          disabled={d.busy}
                          onClick={() => d.chooseDriver(p.userId)}
                        >
                          Consulter {p.fullName}
                        </button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <Pager
              offset={d.driverOffset}
              more={d.moreDrivers}
              busy={d.loading || d.busy}
              change={d.setDriverOffset}
              label="Pages des livreurs"
            />
            {d.driver && (
              <article className="driver-detail">
                <h3>
                  {d.driver.profile.fullName} · {d.driver.profile.status}
                </h3>
                <p>
                  {d.driver.profile.city} · {d.driver.profile.vehicleType} ·{" "}
                  {d.driver.profile.vehiclePlate}
                </p>
                <p>
                  Consentement GPS :{" "}
                  {d.driver.profile.consentTracking ? "accordé" : "refusé"}
                </p>
                {d.driver.profile.rejectionReason && (
                  <p>Motif : {d.driver.profile.rejectionReason}</p>
                )}
                <h4>Documents privés</h4>
                {d.driver.profile.documents.length ? (
                  d.driver.profile.documents.map((doc) => (
                    <p key={doc.fileId}>
                      {doc.kind}{" "}
                      {review && (
                        <button
                          className="secondary"
                          disabled={d.busy}
                          onClick={() => void d.document(doc.fileId)}
                        >
                          Ouvrir le document {doc.kind}
                        </button>
                      )}
                    </p>
                  ))
                ) : (
                  <p>Aucun document enregistré.</p>
                )}
                {d.documentLink && (
                  <p>
                    <a
                      href={d.documentLink.url}
                      target="_blank"
                      rel="noopener noreferrer"
                      referrerPolicy="no-referrer"
                    >
                      Télécharger le document · lien valable 120 secondes
                    </a>
                  </p>
                )}
                {review &&
                  kitchen !== "global" &&
                  d.driver.profile.status === "SUBMITTED" && (
                    <form
                      onSubmit={(e) =>
                        d.review(
                          e,
                          (
                            e.nativeEvent as SubmitEvent
                          ).submitter?.getAttribute("value") === "approve",
                        )
                      }
                    >
                      <label>
                        Motif de décision
                        <input
                          name="reason"
                          minLength={3}
                          maxLength={500}
                          required
                          disabled={d.busy}
                        />
                      </label>
                      <div className="dispatch-actions">
                        <button value="approve" disabled={d.busy}>
                          Approuver le dossier
                        </button>
                        <button
                          className="secondary"
                          value="reject"
                          disabled={d.busy}
                        >
                          Refuser le dossier
                        </button>
                      </div>
                    </form>
                  )}
                <h4>Historique dans le périmètre sélectionné</h4>
                {d.driver.history.length ? (
                  <ul>
                    {d.driver.history.map((j) => (
                      <li key={j.id}>
                        {j.orderId} · {j.status} · Retrait {date(j.pickedUpAt)}{" "}
                        · Remise {date(j.deliveredAt)}
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p>Aucune mission sur cette page.</p>
                )}
                <Pager
                  offset={d.historyOffset}
                  more={d.moreHistory}
                  busy={d.loading || d.busy}
                  change={d.setHistoryOffset}
                  label="Pages de l’historique livreur"
                />
              </article>
            )}
          </section>
        )}
    </div>
  );
}
