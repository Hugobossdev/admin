"use client";
export default function ErrorPage({ reset }: { reset: () => void }) {
  return (
    <main className="login">
      <h1>Page indisponible</h1>
      <p>Les données n’ont pas pu être chargées.</p>
      <button onClick={reset}>Réessayer</button>
    </main>
  );
}
