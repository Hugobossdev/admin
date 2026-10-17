"use client";
export function Login({
  error,
  busy,
  login,
}: {
  error: string;
  busy: boolean;
  login: (event: React.FormEvent<HTMLFormElement>) => Promise<void>;
}) {
  return (
    <main className="login">
      <section className="login-card">
        <span className="brand">
          Miadounou <b>Admin</b>
        </span>
        <p className="eyebrow">ESPACE D’EXPLOITATION</p>
        <h1>Bienvenue dans votre cuisine.</h1>
        <p>
          Connectez-vous avec votre compte et votre code d’authentification.
        </p>
        {error && (
          <p role="alert" className="error">
            {error}
          </p>
        )}
        <form onSubmit={login}>
          <label>
            Adresse e-mail
            <input name="email" type="email" autoComplete="username" required />
          </label>
          <label>
            Mot de passe
            <input
              name="password"
              type="password"
              autoComplete="current-password"
              maxLength={128}
              required
            />
          </label>
          <label>
            Code MFA
            <input
              name="totp"
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]{6}"
              maxLength={6}
              required
            />
          </label>
          <button disabled={busy}>
            {busy ? "Connexion…" : "Se connecter"}
          </button>
        </form>
      </section>
    </main>
  );
}
