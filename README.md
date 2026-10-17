# Miadounou Admin

Interface officielle Flutter Web/Dart, connectée au backend central NestJS.

Ouvrir le dossier admin/ pour Flutter ou Dreamflow (APP_SCOPE=ADMIN). Voir [le guide de lancement et les modules raccordés](admin/README.md), [les règles](AGENTS.md) et [ADR 0002](docs/decisions/0002-admin-flutter-web.md).

Le dossier Next.js admin-web/ est supprimé à la demande du propriétaire. Les contrats partagés restent dans packages/ ; les fonctions sans API ne sont pas simulées en session réelle.

Backend central : [Hugobossdev/backend](https://github.com/Hugobossdev/backend). Applications : [Express](https://github.com/Hugobossdev/express), [Dely](https://github.com/Hugobossdev/dely).
