# mCLOUD : guide utilisateur

Version 1.0.15 · macOS 14 ou plus (Apple Silicon et Intel) · DESKTOP MAC TOOLKIT

mCLOUD ouvre vos comptes cloud comme des disques dans le Finder. L'application lance un serveur WebDAV local, animé par [rclone](https://rclone.org), que macOS monte lui-même : ni extension noyau ni macFUSE.

## Installer

1. Téléchargez `mCLOUD-<version>-macOS.zip` sur la page [Releases](https://github.com/starbudweiser/mCLOUD/releases).
2. Décompressez-le et glissez `mCLOUD.app` dans Applications.
3. Ouvrez l'application. Elle est signée et notarisée.

## Ajouter un compte

![Fenêtre des comptes](img/accounts-fr.png)

Dans **Comptes**, cliquez sur **Ajouter un compte**, choisissez le service, nommez le disque, remplissez les champs puis **Se connecter**. mCLOUD teste la connexion avant d'enregistrer le compte.

| Service | Ce qu'il faut |
| --- | --- |
| Google Drive, Dropbox, OneDrive, Box, pCloud | Autorisation dans le navigateur ; ID et secret client facultatifs |
| Infomaniak kDrive | ID du kDrive, puis autorisation dans le navigateur |
| iCloud Drive | Identifiant Apple, mot de passe, code de vérification |
| MEGA | Identifiant, mot de passe |
| Amazon S3, Wasabi | Clé d'accès, clé secrète, région facultative |
| Autre S3 | Point d'accès, clé d'accès, clé secrète, région facultative |
| Backblaze B2 | ID de compte, clé d'application |
| SFTP | Serveur, identifiant ; port, mot de passe ou fichier de clé privée |
| FTP | Serveur, identifiant, mot de passe ; port facultatif |
| Nextcloud | Adresse (URL), identifiant, mot de passe |
| WebDAV | Adresse (URL) ; identifiant et mot de passe facultatifs |

Si les réglages de CloudMounter sont présents sur le Mac, **Importer de CloudMounter** reprend la liste des comptes. Les jetons et mots de passe ne sont pas lus : chaque compte est à autoriser de nouveau.

## Utiliser les disques

- **Monter** puis **Ouvrir** : le disque apparaît dans le Finder sous `/Volumes`.
- Le menu **…** d'un compte donne ses réglages et le démontage.
- Fermer la fenêtre laisse les disques montés. Quitter mCLOUD les démonte.

## Réglages d'un compte

![Réglages du compte](img/edit-fr.png)

- Nom du disque, montage au démarrage.
- Cache **Minimal** (par défaut) : 1 Go au plus, vidé au démontage ; il faut du réseau.
- Cache **Équilibré** : derniers fichiers ouverts, 2 Go et 6 h au plus.
- Cache **Hors ligne** : les fichiers ouverts restent sur le Mac et se synchronisent au retour du réseau (1 à 500 Go, 1 à 365 jours).
- **Identifiant d'application** (Google Drive, Dropbox, OneDrive, Box, pCloud) : avec le vôtre, le service bride moins les accès. Bouton **Réautoriser**.
- **Supprimer ce compte** le retire de mCLOUD sans toucher aux fichiers en ligne.

## Chiffrement

Cochez **Chiffrer les fichiers avant l'envoi** à la création du compte. Les fichiers et leurs noms sont chiffrés et rangés dans un dossier `mcloud-crypt` du compte. Le mot de passe est gardé dans le Trousseau. Sans lui, les fichiers sont illisibles.

## Copier un lien de partage

1. Dans **Réglages**, **Gérer l'extension…** et activez l'extension Finder.
2. Sur un disque monté, clic droit sur un fichier, puis **mCLOUD : copier le lien de partage** (aussi dans le menu Services).

Toute personne qui a ce lien peut ouvrir le fichier. Les comptes chiffrés n'en donnent pas. Si le service ne sait pas créer de lien, son message d'erreur s'affiche.

## Reconnexion et veille

![Onglet Veille](img/watch-fr.png)

- Un disque monté est vérifié toutes les trois minutes, au réveil du Mac et au retour du réseau, puis remonté s'il est tombé.
- Une fois par jour, mCLOUD lit les notes de version de rclone sur GitHub et teste chaque compte.
- Les signalements (**Code à corriger**, **Reconnexion**, **Information**) s'affichent sans notification : compteur sur l'onglet, point sur l'icône.
- **Ouvrir le rapport** affiche un fichier Markdown, rédigé en français.

## Réglages de l'application

![Onglet Réglages](img/settings-fr.png)

- Lancement à l'ouverture de session.
- Présence dans le Dock, la barre de menus ou les deux. L'icône du nuage est pleine quand un disque est monté ; son menu monte et démonte les comptes.
- Mises à jour : recherche quotidienne sur GitHub, installation automatique par défaut après vérification de la signature.
- Langues : français, anglais, espagnol, italien, selon la langue du système (anglais sinon).

## En cas de problème

| Situation | À faire |
| --- | --- |
| Erreur à l'ajout d'un compte | Vérifiez les champs et le réseau, puis recommencez |
| « Reconnexion » dans la veille | Réautorisez avec votre identifiant d'application, ou supprimez le compte et ajoutez-le de nouveau |
| Google Drive lent ou limité | Créez votre propre identifiant d'application (lien dans les réglages du compte) |
| Pas de commande au clic droit | Activez l'extension Finder depuis Réglages |
| Plus d'icône à l'écran | Ouvrez mCLOUD depuis Applications |

Licence MIT, fourni en l'état. Application indépendante, sans lien avec les services cloud cités.
