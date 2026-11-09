# Miadounou Admin

Interface officielle Flutter Web/Dart, connectée au backend central NestJS.

Ouvrir le dossier admin/ pour Flutter ou Dreamflow (APP_SCOPE=ADMIN). Voir [le guide de lancement et les modules raccordés](admin/README.md), [les règles](AGENTS.md) et [ADR 0002](docs/decisions/0002-admin-flutter-web.md).

Le dossier Next.js admin-web/ est supprimé à la demande du propriétaire. Les contrats partagés restent dans packages/ ; les fonctions sans API ne sont pas simulées en session réelle.

Backend central : [Hugobossdev/backend](https://github.com/Hugobossdev/backend). Applications : [Express](https://github.com/Hugobossdev/express), [Dely](https://github.com/Hugobossdev/dely).


## Configuration par environnement

Copier `.env.example` vers `.env` seulement si le fichier n’existe pas, puis
renseigner `API_BASE_URL` avec l’URL du Core API accessible depuis l’appareil.
Aucune URL de secours n’est conservée dans le code. Une configuration absente
ou invalide empêche le démarrage d’une session et affiche un message explicite.
Les tokens de connexion sont reçus du backend à l’exécution, jamais stockés
comme constantes de configuration. Ne pas placer de secrets serveur dans ce fichier frontend.

Depuis la racine commune :

```bash
bash scripts/project.sh admin
```

Ou depuis `admin/` :

```bash
flutter run -d web-server --web-hostname=localhost --web-port=3001 --dart-define-from-file=.env
flutter build web --dart-define-from-file=.env
```

Le fichier `.env` est ignoré par Git. Toute modification exige une relance ou
recompilation Flutter. Les paramètres publics compilés restent lisibles dans
le client. Les URL de test et tokens synthétiques des tests ne sont pas des
valeurs utilisées par l’application.

Ouvrir http://localhost:3001. Un lancement avec seulement `flutter run -d web-server`
ne charge pas le `.env`. Arrêter ce lancement avec `q`, puis utiliser la commande
ci-dessus ou le profil VS Code **Admin Web — configuration locale** (F5), disponible
depuis la racine commune et depuis le dossier `admin/`.

Pour une API locale sur le réseau, renseigner aussi `DEV_API_HOST` avec le même
hôte que `API_BASE_URL`, sans protocole ni port. Cet hôte précis est autorisé en
HTTP uniquement en debug ; les builds release exigent HTTPS. Le port fixe 3001
doit figurer dans `CORS_ALLOWED_ORIGINS` côté backend pour l’origine du navigateur.
