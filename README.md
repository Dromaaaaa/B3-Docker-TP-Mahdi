# TP Docker : Niveau 1, Novice

Déploiement de WordPress et MySQL en ligne de commande avec Docker, sur un réseau dédié et avec des volumes persistants.

## Sommaire

1. [Objectif](#objectif)
2. [Environnement](#environnement)
3. [Architecture](#architecture)
4. [Déroulement](#déroulement)
5. [Récapitulatif des erreurs](#récapitulatif-des-erreurs)
6. [Commandes utilisées](#commandes-utilisées)
7. [Points retenus](#points-retenus)

## Objectif

Faire tourner un site WordPress relié à une base MySQL, chacun dans son propre conteneur, puis prouver que le contenu du site survit à la suppression complète des conteneurs.

Consignes du niveau :

- créer un réseau Docker dédié ;
- lancer MySQL avec un volume et un mot de passe ;
- lancer WordPress sur le même réseau, avec son propre volume et le port 3000 ouvert ;
- connecter WordPress à MySQL via le réseau ;
- installer WordPress et créer un article ;
- arrêter puis supprimer les conteneurs ;
- relancer et vérifier que l'article est toujours présent.

## Environnement

| Élément | Détail |
|---|---|
| Hyperviseur | Proxmox VE |
| Machine | VM Ubuntu Desktop |
| Réseau | Réseau de lab `10.10.10.0/24`, isolé derrière un pare-feu OPNsense |
| IP de la VM | `10.10.10.146` |
| Accès depuis le PC | `http://192.168.1.6:3000`, via une redirection de port sur le WAN d'OPNsense |
| Images | `mysql:8.4` et `wordpress` (Docker Hub, images officielles) |

## Architecture

```
            PC (réseau de la box)
                    |
                    |  http://192.168.1.6:3000
                    v
          OPNsense (redirection de port 3000)
                    |
                    v
   VM Ubuntu 10.10.10.146 : port 3000 publié
   +----------------------------------------------+
   |  Réseau Docker "app"                         |
   |                                              |
   |   +-----------------+    +---------------+   |
   |   |  web            |    |  db           |   |
   |   |  wordpress      |--->|  mysql:8.4    |   |
   |   |  port 80        |    |  port 3306    |   |
   |   +--------+--------+    +-------+-------+   |
   |            |                     |           |
   +------------|---------------------|-----------+
                v                     v
         volume wpdata          volume dbdata
         /var/www/html          /var/lib/mysql
```

| Conteneur | Image | Réseau | Volume | Port publié |
|---|---|---|---|---|
| `db` | `mysql:8.4` | `app` | `dbdata` sur `/var/lib/mysql` | aucun |
| `web` | `wordpress` | `app` | `wpdata` sur `/var/www/html` | `3000` vers `80` |

WordPress joint MySQL par le nom du conteneur, `db`, grâce au DNS interne du réseau `app`. MySQL n'est pas exposé en dehors de Docker : seul WordPress est accessible depuis l'extérieur.

Les deux volumes n'ont pas le même rôle :

- `dbdata` contient la base de données : articles, utilisateurs, réglages du site ;
- `wpdata` contient les fichiers de WordPress : thèmes, extensions, médias envoyés.

## Déroulement

### 1. Création des volumes et premier lancement de MySQL

Création d'un volume pour MySQL et d'un volume pour WordPress, puis premier essai de lancement de la base de données.

```bash
docker volume create dbdata
docker volume create wpdata
docker volume ls
```

![Création des volumes et échec du lancement de MySQL](image.png)

Cette première tentative contient trois erreurs.

> [!WARNING]
> **`pull access denied for wpdata`**
>
> J'ai tapé `docker create wpdata` au lieu de `docker volume create wpdata`. `docker create` sert à créer un conteneur à partir d'une image : Docker a donc cherché une image nommée `wpdata` sur Docker Hub, qui n'existe pas. La commande corrigée a ensuite bien créé le volume.

> [!WARNING]
> **`volume : commande introuvable`**
>
> Commande tapée sans le préfixe `docker`. Corrigé avec `docker volume ls`.

> [!WARNING]
> **`failed to set up container networking: network app not found`**
>
> Le réseau `app` n'existait pas. Ma première commande `docker network create app` avait échoué à cause d'une erreur de droits (`permission denied`), et une fois passé en root je ne l'avais jamais relancée. Docker a quand même créé le conteneur `db`, mais n'a pas pu le démarrer.
>
> Autre problème dans cette commande : il manquait le volume `-v dbdata:/var/lib/mysql`. Sans lui, les données de MySQL seraient restées dans le conteneur et auraient été perdues à sa suppression.

### 2. Création du réseau et lancement correct de MySQL

Suppression du conteneur `db` créé à moitié, création du réseau, puis relance de MySQL avec le volume.

```bash
docker rm db
docker network create app
docker run -d --name db --network app \
 -e MYSQL_ROOT_PASSWORD=root123 \
 -e MYSQL_DATABASE=wordpress \
 -e MYSQL_USER=wp \
 -e MYSQL_PASSWORD=pass123 \
 -v dbdata:/var/lib/mysql \
 mysql:8.4
docker ps
```

| Option | Rôle |
|---|---|
| `-d` | lance le conteneur en arrière-plan |
| `--name db` | nomme le conteneur, ce nom sert aussi d'adresse sur le réseau |
| `--network app` | branche le conteneur sur le réseau dédié |
| `-e MYSQL_...` | crée le mot de passe root, la base `wordpress` et l'utilisateur `wp` au premier démarrage |
| `-v dbdata:/var/lib/mysql` | stocke les données de MySQL dans le volume `dbdata` |

![Création du réseau et lancement de MySQL](image-1.png)

Le conteneur `db` est `Up`. Les ports `3306/tcp` et `33060/tcp` apparaissent sans `0.0.0.0:` devant : ils ne sont accessibles que depuis le réseau Docker, pas depuis l'hôte.

### 3. Lancement de WordPress

Premier essai :

![Premier lancement de WordPress sur le port 8080](image-2.png)

> [!WARNING]
> **Mauvais port et volume manquant**
>
> J'ai repris la commande de l'exemple du cours sans l'adapter à la consigne : WordPress était publié sur le port 8080 au lieu de 3000, et n'avait pas son propre volume. Le conteneur a été arrêté et supprimé avec `docker stop web` puis `docker rm web`.

Commande corrigée :

```bash
docker run -d --name web --network app \
 -e WORDPRESS_DB_HOST=db:3306 \
 -e WORDPRESS_DB_USER=wp \
 -e WORDPRESS_DB_PASSWORD=pass123 \
 -e WORDPRESS_DB_NAME=wordpress \
 -v wpdata:/var/www/html \
 -p 3000:80 wordpress
```

| Option | Rôle |
|---|---|
| `-e WORDPRESS_DB_HOST=db:3306` | adresse de la base : le nom du conteneur MySQL et son port |
| `-e WORDPRESS_DB_USER`, `PASSWORD`, `NAME` | identifiants créés au lancement de MySQL |
| `-v wpdata:/var/www/html` | stocke les fichiers de WordPress dans le volume `wpdata` |
| `-p 3000:80` | publie le port 80 du conteneur sur le port 3000 de la VM |

![Lancement de WordPress](image-3.png)

### 4. Vérification des conteneurs

```bash
docker ps
```

![Les deux conteneurs tournent](image-4.png)

Les deux conteneurs sont `Up`. La ligne de `web` affiche `0.0.0.0:3000->80/tcp` : WordPress est joignable sur le port 3000 de la VM.

### 5. Installation de WordPress et création d'un article

WordPress a été installé depuis le navigateur du PC sur `http://192.168.1.6:3000` (langue, nom du site « Docker-TP », compte administrateur), puis un article a été rédigé pour servir de témoin pendant le test de persistance.

![Rédaction de l'article](image-5.png)

Après publication, la liste contient deux articles : l'article d'exemple créé par WordPress à l'installation, et l'article « Test docker tp travail ».

![Liste des articles](image-6.png)

![Article publié sur le site](image-7.png)

### 6. Arrêt et suppression des conteneurs

```bash
docker stop web db
docker rm web db
docker ps -a
docker volume ls
```

![Arrêt et suppression des conteneurs](image-8.png)

`docker ps -a` ne montre plus `web` ni `db` : il ne reste que l'ancien conteneur `hello-world` du test d'installation de Docker. Les volumes `dbdata` et `wpdata`, eux, sont toujours présents.

![Les volumes sont conservés](image-9.png)

Les deux volumes au nom aléatoire viennent des conteneurs lancés sans `-v` lors des erreurs précédentes. Les images `mysql` et `wordpress` déclarent un dossier de données : quand aucun volume n'est précisé, Docker crée automatiquement un volume anonyme pour ce dossier. Ils ne sont pas utilisés par la stack finale.

### 7. Relance des conteneurs

Relance avec exactement les mêmes commandes qu'aux étapes 2 et 3, donc avec les mêmes volumes.

```bash
docker run -d --name db --network app \
 -e MYSQL_ROOT_PASSWORD=root123 \
 -e MYSQL_DATABASE=wordpress \
 -e MYSQL_USER=wp \
 -e MYSQL_PASSWORD=pass123 \
 -v dbdata:/var/lib/mysql \
 mysql:8.4

docker run -d --name web --network app \
 -e WORDPRESS_DB_HOST=db:3306 \
 -e WORDPRESS_DB_USER=wp \
 -e WORDPRESS_DB_PASSWORD=pass123 \
 -e WORDPRESS_DB_NAME=wordpress \
 -v wpdata:/var/www/html \
 -p 3000:80 wordpress

docker ps
```

![Relance des conteneurs](image-10.png)

Les identifiants des conteneurs ont changé (`fb910453d4cc` et `dd6e6144dac8` au lieu de `3b4840347d9c` et `e2629ee840f9`) : ce sont bien de nouveaux conteneurs, créés de zéro.

### 8. Vérification finale

![L'article est toujours présent](image-11.png)

L'article « Test docker tp travail » est toujours là et WordPress ne redemande pas son installation. Les conteneurs ont été détruits puis recréés, mais les données sont restées dans les volumes : la persistance fonctionne.

## Récapitulatif des erreurs

| Erreur | Cause | Correction |
|---|---|---|
| `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock` | L'utilisateur `mehdi` n'a pas les droits sur le socket Docker, réservé à root et au groupe `docker` | Passage en root avec `sudo -i` |
| `su: Échec de l'authentification` | Sur Ubuntu, le compte root est verrouillé par défaut et n'a pas de mot de passe | `sudo -i`, qui demande le mot de passe de l'utilisateur courant |
| `pull access denied for wpdata` | `docker create` au lieu de `docker volume create` : Docker a cherché une image `wpdata` | `docker volume create wpdata` |
| `volume : commande introuvable` | Préfixe `docker` oublié | `docker volume ls` |
| `network app not found` | Création du réseau échouée à cause des droits et jamais relancée | `docker rm db` puis `docker network create app` |
| MySQL lancé sans volume | Option `-v` oubliée, les données auraient été perdues | Ajout de `-v dbdata:/var/lib/mysql` |
| WordPress sur le port 8080 sans volume | Exemple du cours repris sans l'adapter à la consigne | Relance avec `-p 3000:80` et `-v wpdata:/var/www/html` |

## Commandes utilisées

| Commande | Rôle |
|---|---|
| `docker network create app` | crée le réseau dédié |
| `docker volume create <nom>` | crée un volume nommé |
| `docker volume ls` | liste les volumes |
| `docker run -d --name ... --network ... -e ... -v ... -p ... <image>` | crée et démarre un conteneur |
| `docker ps` | liste les conteneurs en cours d'exécution |
| `docker ps -a` | liste tous les conteneurs, y compris arrêtés |
| `docker logs <nom>` | affiche la sortie d'un conteneur |
| `docker stop <nom>` | arrête un conteneur |
| `docker rm <nom>` | supprime un conteneur |

## Points retenus

- **Le conteneur est jetable, le volume persiste.** Sans `-v`, toutes les données disparaissent au `docker rm`.
- **Les conteneurs se joignent par leur nom** sur un réseau Docker dédié, sans avoir besoin de connaître leurs adresses IP.
- **Dans `-p 3000:80`**, le port de gauche est celui de l'hôte, celui de droite celui du conteneur.
- **Une commande `docker run` qui échoue peut quand même créer le conteneur.** Il faut le supprimer avant de relancer avec le même nom.
- **Un port non publié reste interne** : MySQL n'est joignable que par les conteneurs du réseau `app`, ce qui limite la surface d'exposition.
