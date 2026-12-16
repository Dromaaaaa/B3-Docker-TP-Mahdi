# TP Docker : Niveau 2, Engineer

Image WordPress personnalisée avec un Dockerfile, health check, restart policy, limite mémoire et mots de passe sortis des commandes dans un fichier `.env`.

Le niveau 1 (WordPress et MySQL en ligne de commande) est sur la branche [`novice`](../../tree/novice).

## Sommaire

1. [Objectif](#objectif)
2. [Environnement](#environnement)
3. [Fichiers du projet](#fichiers-du-projet)
4. [Architecture](#architecture)
5. [Déroulement](#déroulement)
6. [Récapitulatif des erreurs](#récapitulatif-des-erreurs)
7. [Commandes utilisées](#commandes-utilisées)
8. [Points retenus](#points-retenus)

## Objectif

Reprendre la stack du niveau 1 et la rendre plus solide et plus propre.

Consignes du niveau :

- créer un Dockerfile basé sur l'image WordPress ;
- ajouter un health check pour connaître l'état du conteneur ;
- ajouter une restart policy ;
- limiter la mémoire de WordPress à 512 Mo ;
- inspecter le réseau avec `docker network inspect` ;
- mettre les mots de passe dans un fichier `.env`.

## Environnement

| Élément | Détail |
|---|---|
| Hyperviseur | Proxmox VE |
| Machine | VM Ubuntu Desktop, réseau de lab `10.10.10.0/24` derrière OPNsense |
| Rédaction et git | VS Code et Git Bash sur le PC |
| Exécution Docker | Session SSH sur la VM, dossier `/home/mehdi/tp-engineer` |
| Accès au site | `http://192.168.1.6:3000` |
| Images | `mysql:8.4` et `wordpress-tp`, construite à partir de `wordpress` |

Les fichiers sont écrits et versionnés sur le PC, puis copiés sur la VM avec `scp` pour être exécutés.

## Fichiers du projet

```
.
├── Dockerfile        recette de l'image wordpress-tp
├── uploads.ini       configuration PHP copiée dans l'image
├── .env              mots de passe réels, non versionné
├── .env.example      modèle du .env, versionné
├── .gitignore        exclut .env du dépôt
└── captures/         captures d'écran du TP
```

### Dockerfile

```dockerfile
# Image de base : WordPress officiel
FROM wordpress

# Configuration PHP personnalisée (taille d'upload des médias)
COPY uploads.ini /usr/local/etc/php/conf.d/uploads.ini

# Port HTTP utilisé par Apache
EXPOSE 80

# Vérifie toutes les 30 s que WordPress répond
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -fs -o /dev/null http://localhost/wp-login.php || exit 1
```

| Instruction | Rôle |
|---|---|
| `FROM wordpress` | part de l'image officielle WordPress (Apache et PHP déjà configurés) |
| `COPY uploads.ini ...` | ajoute un fichier de configuration PHP dans le dossier lu automatiquement par PHP au démarrage |
| `EXPOSE 80` | documente le port utilisé par Apache dans le conteneur |
| `HEALTHCHECK` | définit le test que Docker lance régulièrement pour savoir si le conteneur fonctionne |

Paramètres du health check :

| Paramètre | Valeur | Signification |
|---|---|---|
| `--interval` | 30 s | délai entre deux tests |
| `--timeout` | 5 s | au-delà, le test est considéré comme échoué |
| `--start-period` | 30 s | temps laissé au démarrage, les échecs n'y sont pas comptés |
| `--retries` | 3 | nombre d'échecs consécutifs avant de passer en `unhealthy` |

Le test appelle `wp-login.php` avec `curl`. L'option `-f` fait échouer `curl` si le serveur répond par une erreur HTTP, ce qui arrive par exemple quand WordPress n'arrive plus à joindre sa base de données. Le test vérifie donc à la fois Apache, PHP et la connexion à MySQL.

### uploads.ini

```ini
upload_max_filesize = 64M
post_max_size = 64M
```

Augmente la taille maximale des fichiers envoyés dans la médiathèque de WordPress, très basse par défaut.

### .env.example

```env
MYSQL_ROOT_PASSWORD=changeme
MYSQL_DATABASE=wordpress
MYSQL_USER=wp
MYSQL_PASSWORD=changeme

WORDPRESS_DB_HOST=db:3306
WORDPRESS_DB_USER=wp
WORDPRESS_DB_PASSWORD=changeme
WORDPRESS_DB_NAME=wordpress
```

Le vrai fichier `.env` a la même structure avec les mots de passe réels. Il n'est pas versionné grâce au `.gitignore` :

```
.env
```

Pour reproduire le projet : copier `.env.example` en `.env` et remplacer les `changeme`.

Les mots de passe du `.env` sont les mêmes qu'au niveau 1. MySQL n'applique les variables `MYSQL_*` qu'au premier démarrage, quand le volume est vide. Le volume `dbdata` contient déjà la base du niveau 1 : avec d'autres mots de passe, WordPress n'aurait plus pu s'y connecter.

## Architecture

| Conteneur | Image | Réseau | Volume | Port publié | Restart policy | Mémoire | Health check |
|---|---|---|---|---|---|---|---|
| `db` | `mysql:8.4` | `app` | `dbdata` sur `/var/lib/mysql` | aucun | `unless-stopped` | non limitée | non |
| `web` | `wordpress-tp` | `app` | `wpdata` sur `/var/www/html` | `3000` vers `80` | `unless-stopped` | 512 Mo | oui |

Le réseau `app` et les volumes `dbdata` et `wpdata` sont ceux du niveau 1 : le site et son contenu sont conservés.

## Déroulement

### 1. Envoi des fichiers sur la VM

Création du dossier de travail sur la VM :

```bash
mkdir -p /home/mehdi/tp-engineer
```

Premier essai d'envoi depuis le PC :

```bash
scp Dockerfile uploads.ini .env mehdi@192.168.1.6:/home/mehdi/tp-engineer/
```

![Fichiers créés dans le mauvais dossier](captures/erreur-01-scp-fichier-introuvable.png)

> [!WARNING]
> **`scp: stat local "Dockerfile": No such file or directory`**
>
> Les fichiers avaient été créés dans VS Code dans un autre dossier que celui du dépôt (on le voit dans le fil d'Ariane, en haut de l'éditeur). `scp`, lancé depuis le dépôt, ne trouvait donc pas le `Dockerfile`. Correction : déplacement des fichiers dans le dépôt avec `mv`, puis création du `.gitignore` qui manquait.

Deuxième essai :

![Permission refusée sur la VM](captures/erreur-02-scp-permission.png)

> [!WARNING]
> **`scp: dest open "/home/mehdi/tp-engineer/Dockerfile": Permission denied`**
>
> Le dossier `/home/mehdi/tp-engineer` avait été créé dans une session root (`sudo -i`) : il appartenait donc à root. `scp` se connecte avec le compte `mehdi`, qui n'avait pas le droit d'y écrire.

![chown lancé sur le PC](captures/erreur-03-chown-sur-le-pc.png)

> [!WARNING]
> **`chown: invalid user: 'mehdi:mehdi'`**
>
> La commande de correction a d'abord été tapée dans Git Bash, sur le PC Windows, au lieu de la session SSH. Le PC ne connaît ni l'utilisateur `mehdi` ni le dossier de la VM. Correction : même commande lancée dans la session SSH sur la VM.

Correction sur la VM :

```bash
chown mehdi:mehdi /home/mehdi/tp-engineer
ls -ld /home/mehdi/tp-engineer
```

Envoi réussi depuis le PC :

![Envoi réussi](captures/01-scp.png)

Vérification sur la VM, le dossier et les trois fichiers appartiennent à `mehdi` :

```bash
cd /home/mehdi/tp-engineer
ls -la
```

![Fichiers présents sur la VM](captures/02-fichiers-vm.png)

### 2. Suppression des conteneurs du niveau 1

Les conteneurs `db` et `web` du niveau 1 doivent être supprimés pour libérer leurs noms. Les volumes ne sont pas touchés.

```bash
docker stop web db
docker rm web db
docker ps -a
```

![Suppression des conteneurs](captures/03-suppression.png)

### 3. Construction de l'image

```bash
docker build -t wordpress-tp .
```

![Build de l'image](captures/04-build.png)

Le build exécute les deux étapes du Dockerfile :

- `[1/2] FROM docker.io/library/wordpress:latest` : récupération de l'image de base ;
- `[2/2] COPY uploads.ini /usr/local/etc/php/conf.d/uploads.ini` : ajout de la configuration PHP.

L'image est ensuite nommée `wordpress-tp:latest`.

```bash
docker images
```

![Liste des images](captures/05-images.png)

`wordpress-tp` apparaît à côté de l'image d'origine `wordpress`.

### 4. Lancement de MySQL

```bash
docker run -d --name db --network app \
 --env-file .env \
 -v dbdata:/var/lib/mysql \
 --restart unless-stopped \
 mysql:8.4
```

![Lancement de MySQL](captures/06-mysql.png)

Par rapport au niveau 1, les quatre options `-e` sont remplacées par `--env-file .env`, et `--restart unless-stopped` est ajouté.

### 5. Lancement de WordPress depuis l'image personnalisée

```bash
docker run -d --name web --network app \
 --env-file .env \
 -v wpdata:/var/www/html \
 -p 3000:80 \
 --restart unless-stopped \
 --memory 512m \
 wordpress-tp
```

| Option | Rôle |
|---|---|
| `--env-file .env` | charge les variables depuis le fichier, les mots de passe n'apparaissent plus dans la commande ni dans l'historique du shell |
| `--restart unless-stopped` | relance le conteneur s'il s'arrête de lui-même ou au redémarrage du démon Docker, sauf s'il a été arrêté volontairement avec `docker stop` |
| `--memory 512m` | limite la mémoire vive utilisable par le conteneur à 512 Mo |
| `wordpress-tp` | image construite à l'étape 3, à la place de `wordpress` |

![Lancement de WordPress](captures/07-wordpress.png)

Le même fichier `.env` sert aux deux conteneurs : chacun lit les variables qui le concernent et ignore les autres.

### 6. Health check

```bash
docker ps
```

![Conteneur healthy](captures/08-healthy.png)

La colonne `STATUS` de `web` affiche `(healthy)` : le test du Dockerfile réussit. Le statut est passé à `healthy` au bout de 12 secondes seulement, car pendant la période de démarrage Docker lance les tests plus souvent que l'intervalle de 30 secondes. `db` n'affiche pas de statut de santé, car aucun health check n'est défini pour lui.

```bash
docker inspect --format '{{.State.Health.Status}}' web
```

![Statut de santé](captures/09-health-inspect.png)

### 7. Limite mémoire

```bash
docker stats --no-stream web
```

![Consommation mémoire](captures/10-memoire.png)

La colonne `MEM USAGE / LIMIT` affiche `177.5MiB / 512MiB` : la limite de 512 Mo est bien appliquée, et WordPress en utilise environ 35 %.

### 8. Restart policy

Premier essai : redémarrer le démon Docker pour vérifier que les conteneurs reviennent seuls.

```bash
docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' web
systemctl restart docker
docker ps
```

![Service Docker introuvable](captures/erreur-04-docker-service.png)

> [!WARNING]
> **`Failed to restart docker.service: Unit docker.service not found.`**
>
> La policy `unless-stopped` est bien enregistrée, mais le démon Docker de cette VM ne tourne pas sous l'unité systemd `docker.service`. Le nom du service dépend de la méthode d'installation de Docker (par exemple `snap.docker.dockerd` pour une installation via snap). Correction : test de la restart policy en simulant un plantage du conteneur, ce qui ne dépend pas du nom du service.

Simulation d'un plantage : le processus principal du conteneur est tué brutalement depuis la VM.

```bash
docker inspect --format '{{.RestartCount}}' web
kill -9 $(docker inspect --format '{{.State.Pid}}' web)
sleep 5
docker ps
docker inspect --format '{{.RestartCount}}' web
```

`docker inspect --format '{{.State.Pid}}' web` renvoie le PID du processus Apache du conteneur, vu depuis la VM. `kill -9` le termine sans lui laisser le temps de s'arrêter proprement, comme lors d'un vrai plantage.

![Redémarrage automatique](captures/11-restart.png)

Résultat :

- le compteur `RestartCount` passe de `0` à `1` : Docker a relancé le conteneur tout seul ;
- `web` est `Up 4 seconds` alors que `db` est toujours `Up 14 minutes` : seul WordPress a été relancé ;
- `web` repasse en `(health: starting)` : le health check repart de zéro à chaque redémarrage du conteneur.

### 9. Inspection du réseau

```bash
docker network inspect app
```

![Inspection du réseau](captures/12-network-inspect.png)

| Information | Valeur |
|---|---|
| Driver | `bridge` |
| Sous-réseau | `172.18.0.0/16` |
| Passerelle | `172.18.0.1` |
| `db` | `172.18.0.2` |
| `web` | `172.18.0.3` |

Ces adresses ne sont jamais utilisées directement : WordPress se connecte à `db:3306`, et le DNS interne de Docker traduit `db` en `172.18.0.2`.

Le même réseau est visible côté VM avec `ip a` :

![Bridge du réseau app sur la VM](captures/13-bridge-ip-a.png)

- l'interface `br-c61625ff7894` porte l'adresse de la passerelle `172.18.0.1`, et son nom reprend le début de l'identifiant du réseau `app` (`c61625ff7894...`) ;
- les deux interfaces `veth...` rattachées à ce bridge relient chacune un conteneur au réseau ;
- `docker0` (`172.17.0.1`) est le réseau par défaut de Docker, inutilisé ici, d'où son état `DOWN`.

### 10. Vérification du site

![Site fonctionnel](captures/14-site.png)

Le site fonctionne avec l'image personnalisée, et l'article créé au niveau 1 est toujours présent grâce aux volumes.

## Récapitulatif des erreurs

| Erreur | Cause | Correction |
|---|---|---|
| `scp: stat local "Dockerfile": No such file or directory` | Fichiers créés dans un autre dossier que le dépôt | Déplacement des fichiers dans le dépôt avec `mv` |
| `scp: dest open ...: Permission denied` | Dossier de destination créé par root, `scp` connecté en `mehdi` | `chown mehdi:mehdi /home/mehdi/tp-engineer` sur la VM |
| `chown: invalid user: 'mehdi:mehdi'` | Commande tapée dans Git Bash sur le PC au lieu de la session SSH | Même commande dans la session SSH |
| `Unit docker.service not found` | Le démon Docker de la VM ne tourne pas sous ce nom d'unité systemd | Test de la restart policy par un plantage simulé avec `kill -9` |

## Commandes utilisées

| Commande | Rôle |
|---|---|
| `scp <fichiers> mehdi@<ip>:<dossier>` | copie des fichiers du PC vers la VM |
| `chown <user>:<groupe> <dossier>` | change le propriétaire d'un dossier |
| `docker build -t <nom> .` | construit une image à partir du Dockerfile du dossier courant |
| `docker images` | liste les images |
| `docker run ... --env-file .env` | charge les variables d'environnement depuis un fichier |
| `docker run ... --restart unless-stopped` | définit la restart policy |
| `docker run ... --memory 512m` | limite la mémoire du conteneur |
| `docker inspect --format '{{.State.Health.Status}}' <nom>` | affiche l'état de santé |
| `docker inspect --format '{{.HostConfig.RestartPolicy.Name}}' <nom>` | affiche la restart policy |
| `docker inspect --format '{{.RestartCount}}' <nom>` | affiche le nombre de redémarrages automatiques |
| `docker stats --no-stream <nom>` | affiche la consommation de ressources |
| `docker network inspect <réseau>` | affiche la configuration du réseau et les conteneurs connectés |

## Points retenus

- **Un Dockerfile part toujours d'une image existante.** Ici, une seule instruction `COPY` suffit pour adapter WordPress sans tout reconstruire.
- **Un conteneur `Up` n'est pas forcément un conteneur qui fonctionne.** Le health check vérifie que l'application répond vraiment.
- **`unless-stopped` relance le conteneur après un plantage**, mais respecte un arrêt volontaire fait avec `docker stop`.
- **La limite mémoire protège l'hôte** : un WordPress qui s'emballe ne peut pas consommer toute la RAM de la VM.
- **Les mots de passe ne doivent pas être dans les commandes ni dans le dépôt.** Le `.env` reste local, seul `.env.example` est versionné.
- **Les variables `MYSQL_*` ne servent qu'à l'initialisation** : changer le `.env` ne change pas les mots de passe d'une base déjà créée.
