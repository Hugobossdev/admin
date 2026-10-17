"use client";
import { useAdmin } from "../lib/use-admin";
import { modules } from "../lib/admin-contracts";
import { xof } from "../lib/format";
import { Login } from "./login";
import { Dispatch } from './dispatch';
import { Support } from './support';
import { Catalog } from './catalog';
import { Recipes } from './recipes';
export function AdminApp() {
  const {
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
  } = useAdmin();
  if (checking)
    return (
      <main className="login" aria-busy="true">
        <span className="brand">
          Miadounou <b>Admin</b>
        </span>
        <p>Vérification de la session…</p>
      </main>
    );
  if (!session) return <Login error={error} busy={busy} login={login} />;
  const selected = modules.find((m) => m[0] === module);
  const permitted = modules.filter((m) =>
    session.capabilities.permissions.includes(m[2]),
  );
  const listing =
    module === "orders" ? orders : module === "staff" ? staff : null;
  return (
    <div className="app">
      <aside>
        <span className="brand">
          Miadounou <b>Admin</b>
        </span>
        <p className="eyebrow">CENTRE DE CONTRÔLE</p>
        <nav aria-label="Navigation principale">
          {permitted.map(([id, label]) => (
            <button
              key={id}
              aria-current={module === id ? "page" : undefined}
              onClick={() => {
                generation.current++;
                setModule(id);
                setPage(1);
                setQuery("");
                setSearch("");
              }}
            >
              {label}
            </button>
          ))}
        </nav>
        <div className="account">
          <strong>{session.user.displayName ?? "Compte Admin"}</strong>
          <small>
            {session.capabilities.profile ?? session.capabilities.role}
          </small>
          <button className="secondary" onClick={() => void logout()}>
            Se déconnecter
          </button>
        </div>
      </aside>
      <div className="workspace">
        <header>
          <div>
            <p className="eyebrow">MIADOUNOU EXPRESS</p>
            <h1>{selected?.[1] ?? "Permissions"}</h1>
          </div>
          <label className="kitchen">
            Cuisine
            <select
              aria-label="Cuisine"
              value={kitchen}
              onChange={(e) => {
                generation.current++;
                setKitchen(e.target.value);
                setPage(1);
              }}
            >
              {kitchens.map((k) => (
                <option value={k.id} key={k.id}>
                  {k.name}
                </option>
              ))}
              {session.capabilities.globalScope && kitchens.length > 0 && (
                <option value="global">Toutes les cuisines · lecture</option>
              )}
            </select>
          </label>
        </header>
        <main>
          <section className="sync">
            <span>
              {sync ? "Dernière lecture : " + sync : "Lecture en attente"}
            </span>
            <label>
              <input
                type="checkbox"
                checked={automatic}
                onChange={(e) => setAutomatic(e.target.checked)}
              />{" "}
              Actualisation toutes les 60 s
            </label>
            <button
              className="secondary"
              disabled={loading}
              onClick={() => void load()}
            >
              Actualiser
            </button>
          </section>
          {error && (
            <div role="alert" className="error">
              {error}{" "}
              {sync && "Les dernières données vérifiées restent affichées."}
              <button className="secondary" onClick={() => void load()}>
                Réessayer
              </button>
            </div>
          )}
          {!kitchens.length && !(module === 'support' && session.capabilities.role === 'ADMIN') ? (
            <section className="panel">
              <h2>Aucune cuisine autorisée</h2>
              <p>
                Demandez une affectation ou la réactivation de votre cuisine.
              </p>
            </section>
          ) : (
            <>
              {loading && <p role="status">Chargement des données…</p>}
              {module === "dashboard" && dashboard && (
                <>
                  <p className="period">
                    {dashboard.period.label} · {dashboard.period.timeZone}
                  </p>
                  <div className="metrics">
                    {[
                      ["Commandes créées", String(dashboard.orders)],
                      [
                        "Valeur des commandes payées",
                        xof(dashboard.paidOrderValue),
                      ],
                      [
                        "Production en cours",
                        String(dashboard.pendingProduction),
                      ],
                      ["Stocks à surveiller", String(dashboard.lowStock)],
                    ].map(([label, value]) => (
                      <section className="panel" key={label}>
                        <p>{label}</p>
                        <strong>{value}</strong>
                      </section>
                    ))}
                  </div>
                  <section className="panel">
                    <h2>Une lecture commune des opérations</h2>
                    <p>
                      Les statuts de commande, paiement, production et livraison
                      sont suivis séparément. La valeur des commandes payées
                      précède les remboursements.
                    </p>
                    <p className="muted">
                      Calcul serveur : {dashboard.generatedAt}
                    </p>
                  </section>
                </>
              )}
              {["orders", "staff"].includes(module) && (
                <>
                  <form
                    className="search"
                    onSubmit={(e) => {
                      e.preventDefault();
                      generation.current++;
                      setQuery(search);
                      setPage(1);
                    }}
                  >
                    <label>
                      Rechercher
                      <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        placeholder={
                          module === "orders"
                            ? "Référence UUID, client ou zone"
                            : "Nom du membre"
                        }
                        maxLength={100}
                      />
                    </label>
                    <button>Rechercher</button>
                  </form>
                  {listing && (
                    <>
                      <p>
                        {listing.total} résultat(s) · Page {page}
                      </p>
                      {!listing.items.length ? (
                        <section className="panel">
                          Aucun résultat dans ce périmètre.
                        </section>
                      ) : module === "orders" && orders ? (
                        <div className="table-wrap">
                          <table>
                            <thead>
                              <tr>
                                <th>Commande / client</th>
                                <th>Commande</th>
                                <th>Paiement</th>
                                <th>Production</th>
                                <th>Livraison</th>
                                <th>Total</th>
                              </tr>
                            </thead>
                            <tbody>
                              {orders.items.map((o) => (
                                <tr key={o.id}>
                                  <td>
                                    <strong>
                                      {o.customer?.displayName ?? "Client"}
                                    </strong>
                                    <small>{o.id}</small>
                                  </td>
                                  <td>{o.status}</td>
                                  <td>{o.paymentStatus}</td>
                                  <td>{o.productionStatus}</td>
                                  <td>{o.deliveryStatus}</td>
                                  <td>{xof(o.total)}</td>
                                </tr>
                              ))}
                            </tbody>
                          </table>
                        </div>
                      ) : (
                        staff && (
                          <div className="staff-list">
                            {staff.items.map((person) => (
                              <section className="panel" key={person.id}>
                                <h2>{person.displayName ?? "Membre"}</h2>
                                <p>
                                  {person.role} ·{" "}
                                  {person.active ? "Actif" : "Inactif"} ·{" "}
                                  {person.kitchenId ?? "Périmètre ADMIN"}
                                </p>
                                <form
                                  onSubmit={(e) =>
                                    void updateProfile(e, person.id)
                                  }
                                >
                                  <label>
                                    Profil métier
                                    <select
                                      name="profile"
                                      defaultValue={person.adminProfile ?? ""}
                                      required
                                    >
                                      <option value="" disabled>
                                        Accès historique · choisir un profil
                                      </option>
                                      {session.capabilities.profiles
                                        .filter(
                                          (p) =>
                                            p !== "super_admin" ||
                                            person.role === "ADMIN",
                                        )
                                        .map((p) => (
                                          <option key={p} value={p}>
                                            {p}
                                          </option>
                                        ))}
                                    </select>
                                  </label>
                                  <label>
                                    Motif de la modification
                                    <input
                                      name="reason"
                                      required
                                      minLength={3}
                                      maxLength={500}
                                    />
                                  </label>
                                  <button
                                    disabled={busy || kitchen === "global"}
                                  >
                                    Appliquer les droits
                                  </button>
                                </form>
                              </section>
                            ))}
                          </div>
                        )
                      )}
                      <div className="pagination">
                        <button
                          className="secondary"
                          disabled={loading || page <= 1}
                          onClick={() => setPage((p) => p - 1)}
                        >
                          Précédent
                        </button>
                        <button
                          className="secondary"
                          disabled={loading || !listing.hasMore}
                          onClick={() => setPage((p) => p + 1)}
                        >
                          Suivant
                        </button>
                      </div>
                    </>
                  )}
                </>
              )}
              {module === 'dispatch' && <Dispatch key={kitchen} session={session} kitchen={kitchen} automatic={automatic} refresh={sync} expired={exit} />}
              {module === 'catalog' && <Catalog key={kitchen} session={session} kitchen={kitchen} refresh={sync} expired={exit} />}
              {module === 'inventory' && <Recipes key={kitchen} session={session} kitchen={kitchen} refresh={sync} expired={exit} />}
              {module === 'support' && <Support key={kitchen} session={session} kitchen={kitchen} refresh={sync} expired={exit} openOrder={(id, kitchenId) => { generation.current++; setKitchen(kitchenId); setModule('orders'); setPage(1); setSearch(id); setQuery(id); }} />}
              {!["dashboard", "orders", "staff", "dispatch", "support", "catalog", "inventory"].includes(module) && (
                <section className="panel">
                  <h2>Module non raccordé dans cette interface</h2>
                  <p>
                    Le prototype Flutter conserve les parcours déjà raccordés.
                    Leur portage sera vérifié module par module.
                  </p>
                  <button disabled>Action indisponible</button>
                </section>
              )}
            </>
          )}
        </main>
      </div>
    </div>
  );
}
