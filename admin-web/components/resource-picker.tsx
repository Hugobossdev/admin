"use client";
import { useEffect, useRef, useState } from 'react';
import { request, RequestError } from '../lib/browser-api';
type Named = { id: string; name: string };
export function ResourcePicker<T extends Named>({ path, kitchen, label, choose, expired }: { path: string; kitchen: string; label: string; choose: (item: T) => void; expired: () => void }) {
  const [search, setSearch] = useState(''), [query, setQuery] = useState(''), [page, setPage] = useState(1);
  const [rows, setRows] = useState<{ items: T[]; total: number; hasMore: boolean } | null>(null), [error, setError] = useState('');
  const [version, setVersion] = useState(0);
  const generation = useRef(0);
  useEffect(() => {
    let active = true; const current = ++generation.current; setRows(null); setError('');
    const q = new URLSearchParams({ page: String(page), limit: '25', search: query });
    if (kitchen !== 'global') q.set('kitchenId', kitchen);
    void request<{ items: T[]; total: number; hasMore: boolean }>(path + '?' + q).then(data => { if (active && current === generation.current) setRows(data); }).catch(e => { if (!active || current !== generation.current) return; if (e instanceof RequestError && e.status === 401) expired(); else setError(e instanceof Error ? e.message : 'Choix indisponibles.'); });
    return () => { active = false; };
  }, [path, kitchen, page, query, expired, version]);
  return <section aria-label={label}><form className="search" onSubmit={e => { e.preventDefault(); generation.current++; setQuery(search); setPage(1); setVersion(v => v + 1); }}><label>{label}<input value={search} maxLength={100} onChange={e => setSearch(e.target.value)} /></label><button>Rechercher</button></form>
    {error && <p role="alert">{error}</p>}{rows ? <><p>Page {page} · {rows.total} résultat(s)</p>{!rows.items.length && <p>Aucun résultat.</p>}<ul>{rows.items.map(item => <li key={item.id}><button className="secondary" onClick={() => choose(item)}>Choisir {item.name}</button></li>)}</ul><div className="pagination"><button disabled={page <= 1} onClick={() => { generation.current++; setPage(p => p - 1); }}>Précédent</button><button disabled={!rows.hasMore} onClick={() => { generation.current++; setPage(p => p + 1); }}>Suivant</button></div></> : !error && <p role="status">Lecture des choix…</p>}
  </section>;
}
