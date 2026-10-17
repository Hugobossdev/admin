export function cookiePolicy(production: boolean) {
  return {
    prefix: production ? "__Host-miadounou-admin" : "miadounou-admin",
    options: {
      httpOnly: true,
      secure: production,
      sameSite: "strict" as const,
      path: "/",
      maxAge: 8 * 3600,
    },
  };
}
export function nameForSession(prefix: string, id: string) {
  return prefix + "-" + id.slice(0, 16);
}
