# TP Docker : Niveau 3, Architect

Toute la stack (MySQL, WordPress et phpMyAdmin) décrite dans un seul fichier `docker-compose.yml`, lancée et arrêtée avec une seule commande.

Les niveaux précédents sont sur les branches [`novice`](../../tree/novice) (WordPress et MySQL en ligne de commande) et [`engineer`](../../tree/engineer) (Dockerfile, health check, restart policy, limite mémoire, `.env`).

## Sommaire

1. [Objectif](#objectif)
2. [Environnement](#environnement)
3. [Fichiers du projet](#fichiers-du-projet)
4. [Architecture](#architecture)
5. [Déroulement](#déroulement)
6. [Du niveau 2 au niveau 3](#du-niveau-2-au-niveau-3)
7. [Commandes utilisées](#commandes-utilisées)
8. [Points retenus](#points-retenus)

## Objectif

Consignes du niveau :

- décrire toute la stack dans un `docker-compose.yml` ;
- lancer et arrêter la stack avec `docker compose up` et `docker compose down` ;
- ajouter phpMyAdmin sur le port 8081 ;
- ne pas publier le port de MySQL sur l'hôte.

Tout le travail du niveau 2 est conservé : image personnalisée, health check, restart policy, limite mémoire et fichier `.env`.

## Environnement

| Élément | Détail |
|---|---|
| Hyperviseur | Proxmox VE |
| Machine | VM Ubuntu Desktop, réseau de lab `10.10.10.0/24` derrière OPNsense |
| Dossier de travail | `/home/mehdi/tp-architect` sur la VM |
| Docker Compose | v5.7.2 |
| Accès WordPress | `http://192.168.1.6:3000` |
| Accès phpMyAdmin | `http://192.168.1.6:8081`, via une redirection du port 8081 sur OPNsense |
| Images | `mysql:8.4`, `wordpress-tp` (construite depuis le Dockerfile) et `phpmyadmin` |

## Fichiers du projet

```
.
├── docker-compose.yml    description de toute la stack
├── Dockerfile            recette de l'image wordpress-tp (niveau 2)
├── uploads.ini           configuration PHP copiée dans l'image (niveau 2)
├── .env                  mots de passe réels, non versionné
├── .env.example          modèle du .env
└── .gitignore            exclut .env du dépôt
```

### docker-compose.yml

```yaml
services:
  db:
    image: mysql:8.4
    env_file: .env
    volumes:
      - dbdata:/var/lib/mysql
    networks:
      - app
    restart: unless-stopped
    healthcheck:
      test: ["CMD-SHELL", "mysqladmin ping -h localhost -u root -p$$MYSQL_ROOT_PASSWORD --silent"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

  web:
    build: .
    image: wordpress-tp
    env_file: .env
    volumes:
      - wpdata:/var/www/html
    ports:
      - "3000:80"
    networks:
      - app
    restart: unless-stopped
    mem_limit: 512m
    depends_on:
      db:
        condition: service_healthy

  phpmyadmin:
    image: phpmyadmin
    environment:
      PMA_HOST: db
    ports:
      - "8081:80"
    networks:
      - app
    restart: unless-stopped
    depends_on:
      db:
        condition: service_healthy

volumes:
  dbdata:
    external: true
  wpdata:
    external: true

networks:
  app:
```

### Service `db` (MySQL)

| Clé | Rôle |
|---|---|
| `image: mysql:8.4` | image officielle MySQL, version fixée |
| `env_file: .env` | mots de passe et base `wordpress` lus depuis le fichier `.env` |
| `volumes` | données stockées dans le volume `dbdata` |
| pas de `ports` | MySQL n'est pas publié sur l'hôte : seuls les conteneurs du réseau `app` peuvent le joindre |
| `restart: unless-stopped` | relance automatique, sauf arrêt volontaire |
| `healthcheck` | `mysqladmin ping` vérifie toutes les 10 secondes que MySQL accepte les connexions |

Dans un fichier Compose, `$` sert à insérer des variables. `$$` permet d'écrire un vrai `$`, pour que la variable `MYSQL_ROOT_PASSWORD` soit lue dans le conteneur au moment du test, et non par Compose au lancement.

### Service `web` (WordPress)

| Clé | Rôle |
|---|---|
| `build: .` | construit l'image à partir du Dockerfile du dossier, comme `docker build` au niveau 2 |
| `image: wordpress-tp` | nom donné à l'image construite |
| `ports: "3000:80"` | WordPress accessible sur le port 3000 de la VM |
| `mem_limit: 512m` | équivalent de `--memory 512m` |
| `depends_on` avec `service_healthy` | WordPress ne démarre qu'une fois MySQL déclaré `healthy` |

Le health check de WordPress n'apparaît pas dans le fichier : il est défini dans le Dockerfile, donc inclus dans l'image `wordpress-tp`.

### Service `phpmyadmin`

| Clé | Rôle |
|---|---|
| `image: phpmyadmin` | image officielle de phpMyAdmin |
| `PMA_HOST: db` | phpMyAdmin se connecte au serveur MySQL par le nom du service |
| `ports: "8081:80"` | interface accessible sur le port 8081 de la VM |
| `depends_on` avec `service_healthy` | attend aussi que MySQL soit prêt |

### Volumes et réseau

| Élément | Rôle |
|---|---|
| `dbdata` et `wpdata` en `external: true` | Compose réutilise les volumes existants des niveaux précédents au lieu d'en créer de nouveaux : le site et son contenu sont conservés |
| réseau `app` | Compose crée un réseau dédié, nommé `tp-architect_app` (nom du dossier suivi du nom du réseau) |

## Architecture

```
                 PC (réseau de la box)
                          |
           :3000          |          :8081
                          v
            OPNsense (redirections 3000 et 8081)
                          |
                          v
   VM Ubuntu 10.10.10.146
   +-----------------------------------------------------------+
   |  Réseau Compose "tp-architect_app"                        |
   |                                                           |
   |  +----------------+   +-------------+   +--------------+  |
   |  | web            |   | db          |   | phpmyadmin   |  |
   |  | wordpress-tp   |-->| mysql:8.4   |<--| phpmyadmin   |  |
   |  | 3000 -> 80     |   | non publié  |   | 8081 -> 80   |  |
   |  +-------+--------+   +------+------+   +--------------+  |
   |          |                   |                            |
   +----------|-------------------|----------------------------+
              v                   v
        volume wpdata       volume dbdata
```

| Service | Conteneur | Port publié | Volume | Health check | Restart | Mémoire |
|---|---|---|---|---|---|---|
| `db` | `tp-architect-db-1` | aucun | `dbdata` | `mysqladmin ping` | `unless-stopped` | non limitée |
| `web` | `tp-architect-web-1` | `3000` | `wpdata` | `curl` sur `wp-login.php` | `unless-stopped` | 512 Mo |
| `phpmyadmin` | `tp-architect-phpmyadmin-1` | `8081` | aucun | non | `unless-stopped` | non limitée |

## Déroulement

### 1. Fichiers sur la VM

Le `docker-compose.yml`, le `Dockerfile`, `uploads.ini` et `.env` sont placés dans le dossier de travail.

```bash
cd /home/mehdi/tp-architect
ls -la
docker compose version
```

![Fichiers présents sur la VM](captures/01-fichiers-vm.png)

### 2. Suppression des conteneurs du niveau 2

Les conteneurs `web` et `db` lancés à la main au niveau 2 sont supprimés, Compose va créer les siens. Les volumes ne sont pas touchés.

```bash
docker stop web db
docker rm web db
docker ps -a
```

![Suppression des conteneurs du niveau 2](captures/02-suppression.png)

### 3. Lancement de la stack

```bash
docker compose up -d --build
```

`--build` force la construction de l'image `wordpress-tp` à partir du Dockerfile.

![Lancement de la stack](captures/03-up.png)

Ordre des opérations visible dans la sortie :

1. téléchargement de l'image `phpmyadmin` ;
2. construction de `wordpress-tp` : l'étape `COPY uploads.ini` est marquée `CACHED`, Docker réutilise la couche déjà construite au niveau 2 ;
3. création du réseau `tp-architect_app` ;
4. démarrage de `db`, qui passe à l'état `Healthy` au bout de 6,1 s ;
5. démarrage de `web` (6,5 s) et `phpmyadmin` (7,2 s), seulement après que `db` soit `Healthy`, grâce à `depends_on`.

### 4. État des services

```bash
docker compose ps
```

![État des services](captures/04-ps.png)

- les trois services sont `Up` ;
- `db` et `web` sont `(healthy)` ;
- `db` affiche `3306/tcp, 33060/tcp` sans adresse devant : **MySQL n'est pas publié sur l'hôte** ;
- `phpmyadmin` est publié sur `0.0.0.0:8081` et `web` sur `0.0.0.0:3000`.

### 5. Vérification de WordPress

![Site WordPress](captures/05-site.png)

Le site fonctionne et l'article créé au niveau 1 est toujours présent, grâce aux volumes externes.

### 6. Vérification de phpMyAdmin

Page de connexion sur `http://192.168.1.6:8081` :

![Connexion à phpMyAdmin](captures/06-phpmyadmin-connexion.png)

Connexion avec l'utilisateur `wp` :

![Accueil de phpMyAdmin](captures/07-phpmyadmin.png)

- `Serveur : db via TCP/IP` : phpMyAdmin joint MySQL par le nom du service `db` ;
- `Utilisateur : wp@172.19.0.4` : `172.19.0.4` est l'adresse de phpMyAdmin sur le réseau `tp-architect_app`, différent du réseau `app` des niveaux 1 et 2 (`172.18.0.0/16`) ;
- la base `wordpress` apparaît dans la liste.

### 7. Contenu de la base

Base `wordpress`, table `wp_posts` :

![Table wp_posts](captures/08-wp-posts.png)

- la ligne d'ID 7, au statut `publish`, est l'article « Test docker tp travail » ;
- les lignes 8 et 9, avec le même titre et le statut `inherit`, sont des révisions : WordPress enregistre une copie de l'article à chaque modification ;
- les autres lignes sont les contenus créés par WordPress à l'installation (article et page d'exemple, politique de confidentialité, styles).

### 8. Arrêt de la stack

```bash
docker compose down
docker ps -a
docker volume ls
```

![Arrêt de la stack](captures/09-down.png)

`docker compose down` supprime les trois conteneurs et le réseau `tp-architect_app`. Les volumes `dbdata` et `wpdata` sont conservés.

### 9. Relance de la stack

```bash
docker compose up -d
docker compose ps
```

![Relance de la stack](captures/10-relance.png)

Le réseau et les trois conteneurs sont recréés, avec le même ordre de démarrage : `db` passe `Healthy` avant le lancement de `web` et `phpmyadmin`. L'image n'est pas reconstruite puisqu'elle existe déjà.

### 10. Vérification finale

![Site après relance](captures/11-site-final.png)

L'article est toujours présent après un `down` puis un `up` complet : toute la stack est jetable, seules les données des volumes persistent.

## Du niveau 2 au niveau 3

| Niveau 2 (commandes) | Niveau 3 (Compose) |
|---|---|
| `docker network create app` | section `networks`, réseau créé automatiquement |
| `docker build -t wordpress-tp .` | `build: .` |
| `--env-file .env` | `env_file: .env` |
| `-v dbdata:/var/lib/mysql` | `volumes:` |
| `-p 3000:80` | `ports:` |
| `--restart unless-stopped` | `restart: unless-stopped` |
| `--memory 512m` | `mem_limit: 512m` |
| lancer `db`, attendre, puis lancer `web` | `depends_on` avec `condition: service_healthy` |
| `docker stop` et `docker rm` de chaque conteneur | `docker compose down` |
| deux longues commandes `docker run` | `docker compose up -d` |

## Commandes utilisées

| Commande | Rôle |
|---|---|
| `docker compose version` | vérifie que Docker Compose est installé |
| `docker compose up -d --build` | construit les images si besoin et lance toute la stack en arrière-plan |
| `docker compose up -d` | relance la stack avec les images existantes |
| `docker compose ps` | affiche l'état des services de la stack |
| `docker compose down` | arrête et supprime les conteneurs et le réseau de la stack |
| `docker ps -a` | liste tous les conteneurs |
| `docker volume ls` | liste les volumes |

## Points retenus

- **Un seul fichier décrit toute l'infrastructure.** La stack est reproductible sur n'importe quelle machine avec `docker compose up -d`.
- **`depends_on` avec `service_healthy`** règle l'ordre de démarrage : WordPress et phpMyAdmin ne démarrent pas tant que MySQL n'accepte pas les connexions.
- **Ne pas publier un port suffit à isoler un service.** MySQL reste joignable par `web` et `phpmyadmin` sur le réseau interne, mais pas depuis l'extérieur.
- **`docker compose down` ne supprime pas les volumes** : les données survivent à la destruction complète de la stack.
- **Compose préfixe les noms** des conteneurs et des réseaux avec le nom du dossier (`tp-architect-...`), ce qui évite les conflits entre plusieurs projets sur la même machine.
- **phpMyAdmin donne un accès direct à la base**, pratique pour vérifier les données, mais à ne jamais exposer publiquement en production.
