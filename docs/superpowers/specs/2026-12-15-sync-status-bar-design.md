# Barre d'état de synchronisation et déconnexion sans risque — conception

Date : 2026-12-15 · État : approuvée (après relecture d'un développeur)

## Intention

Deux questions de tous les jours auxquelles l'appli ne sait pas répondre aujourd'hui :

1. **« Pourquoi ça rame ? »** Quand un disque semble lent, l'utilisateur veut voir s'il se passe vraiment quelque chose (un envoi ou un téléchargement en cours, et à quelle vitesse) ou si le disque attend simplement.
2. **« Puis-je fermer l'écran / me déconnecter / démonter maintenant ? »** L'utilisateur veut un signal clair *entièrement synchronisé* avant de se déconnecter ou de démonter.

Aujourd'hui l'appli ne connaît que l'état de chaque montage (`MountState` : off / starting / on / healing / error). Elle ne voit ni la file d'envoi de rclone, ni son cache, ni ses transferts.

### Un risque de perte de données corrigé au passage

Tous les modes de cache utilisent `--vfs-cache-mode full` : les écritures vont d'abord dans le cache local, puis sont envoyées. `Mounter.unmount` ([Sources/Mounter.swift](../../../Sources/Mounter.swift)) éjecte, arrête rclone puis, en mode **minimal**, supprime le dossier de cache du compte (`purgeCache`). Les fichiers encore en attente d'envoi se trouvent dans ce dossier : démonter un disque en mode minimal pendant des envois en attente peut donc perdre ces modifications sans prévenir. Quitter (`applicationShouldTerminate` → `unmountAll`) et la mise à jour automatique (`Updater.install` → `NSApp.terminate` puis `exit(0)` après 1 s) passent par le même chemin ou le court-circuitent.

## Objectifs

- État de synchronisation en direct pour chaque compte, dans une barre en bas de la fenêtre principale.
- Un signal global « déconnexion sans risque », dans la barre et sur l'icône de la barre des menus et son menu.
- Démonter, quitter, réautoriser et mettre à jour ne perdent jamais de fichiers non envoyés : on attend la fin des envois, avec un « Arrêter quand même » explicite. Supprimer un compte avertit avant d'abandonner des fichiers non envoyés.
- Une case dans les Réglages pour afficher ou masquer la barre (cochée par défaut).

## Hors sujet

- Pas de liste « en attente de téléchargement » : la VFS de rclone lit à la demande et n'a pas de file de téléchargement. Les téléchargements actifs n'apparaissent que comme transferts et vitesse en direct.
- Aucun changement des modes de cache, des tailles ou des réglages de rclone.
- Pas d'explorateur du cache fichier par fichier, pas d'historique des transferts, pas de notifications.
- Ne pas empêcher la veille à la fermeture de l'écran (macOS se met en veille de toute façon ; les envois s'interrompent et reprennent au réveil).

## À éviter absolument (échec même si « ça marche »)

- Afficher « synchronisé » / « sans risque » alors que des fichiers sont encore en attente ou en échec.
- Tout chemin (éjection, éjection depuis la barre des menus, quitter, mise à jour automatique) qui puisse encore supprimer ou abandonner des fichiers non envoyés sans que l'utilisateur ait choisi « Arrêter quand même ».
- Une interrogation de l'état qui ralentirait sensiblement l'appli ou les disques.
- Des textes d'interface non traduits dans les quatre langues (fr, en, es, it) — règle du projet (CONTRIBUTING.md).

## Approches envisagées

| | Approche | Compromis |
|---|---|---|
| **Retenue** | **API de contrôle à distance de rclone, par montage.** Chaque `rclone serve webdav` démarre avec `--rc` sur son propre port `127.0.0.1`, avec un utilisateur et un mot de passe aléatoires par montage ; l'appli l'interroge en HTTP. | Précise, en direct, API officielle. Coûte un port local de plus par montage et une interrogation légère. |
| Écartée | Parcourir les dossiers de cache de rclone sur le disque pour repérer les fichiers modifiés. | rclone reste inchangé, mais dépend d'un format interne non documenté qui peut changer à chaque mise à jour de rclone (l'appli met rclone à jour régulièrement) ; ne voit ni la vitesse ni les transferts actifs, donc n'explique pas les lenteurs. |
| Écartée | Activer les statistiques périodiques de rclone et analyser sa sortie d'erreur. | Analyse de texte fragile ; ne distingue pas de façon fiable « en attente » et « en cours d'envoi », donc « entièrement synchronisé » serait une supposition. |

Vérifié avec le rclone v1.76.1 embarqué : `serve webdav … --rc --rc-addr 127.0.0.1:<port> --rc-user u --rc-pass p` répond à `vfs/stats`, `vfs/queue` et `core/stats` pendant qu'il sert.

## Conception

### 1. Source des données (par compte monté)

- Dans `Mounter.mount`, ajouter aux arguments de serve : `--rc`, `--rc-addr 127.0.0.1:<freePort()>`, `--rc-user mcloud`, `--rc-pass <aléatoire>` (généré comme le mot de passe WebDAV actuel, gardé en mémoire seulement, jamais écrit sur le disque). **Ne pas** ajouter `--rc-serve` ni `--rc-web-gui`.
- Garder le port rc et le mot de passe de chaque compte à côté de `procs`.
- Un interrogateur (nouveau type, par exemple `SyncStatus`, `@MainActor ObservableObject`, valeurs publiées par compte) interroge chaque montage `.on` environ toutes les 2 s quand la fenêtre principale est visible ou qu'un compte a du travail en attente, et toutes les 10 s environ sinon. Les requêtes sont des POST HTTP vers `http://127.0.0.1:<port rc>/<commande>` avec authentification basique, délai court (~2 s), hors du fil principal.
- Champs utilisés :
  - `vfs/stats` → `diskCache.uploadsQueued`, `uploadsInProgress`, `erroredFiles`, `bytesUsed`, `files`, `outOfSpace`.
  - `core/stats` → `speed`, `transferring[]` (nom, pourcentage, taille) pour le détail « ce qui bouge ».
  - `vfs/queue` → noms des fichiers en attente (pour l'infobulle et le panneau d'attente).
- État déduit par compte :
  - **synchronisé** : en attente = 0, en cours = 0, en échec = 0, pas de manque d'espace.
  - **envoi** : en attente + en cours > 0 (afficher le nombre et la vitesse).
  - **attention** : en échec > 0 ou manque d'espace.
  - **inconnu** : rc n'a pas répondu (garder les dernières valeurs pendant un ou deux échecs, puis afficher inconnu). Inconnu n'est **jamais** traité comme synchronisé.
- Comptes sans rclone en marche :
  - **Arrêté proprement** (le dernier démontage a vu une file vide, ou jamais monté) : ne compte pas, absent de la barre.
  - **Arrêté avec des fichiers non envoyés** (après **Arrêter quand même**, un délai d'extinction dépassé, ou rc muet au démontage) : état **non envoyés conservés** — « N fichiers en attente du prochain montage ». *(Décidé à la relecture : enregistré par compte dans UserDefaults, par exemple sous l'UUID du compte, sous forme d'un petit indicateur ou d'un nombre ; effacé quand le prochain montage de ce compte signale une file vide. Ce n'est pas un secret, l'enregistrer est donc acceptable.)*
  - **En démarrage / en reconnexion / en erreur** alors que l'utilisateur le veut monté : **inconnu**. Pas sans risque.

### 2. « Déconnexion sans risque » globale

- Sans risque = aucun compte en envoi / attention / inconnu / non envoyés conservés.
- Aucun compte monté et aucun compte avec des non envoyés conservés → sans risque.
- Nuance de formulation : « non envoyés conservés » signifie que les fichiers sont en sécurité en local mais pas encore dans le nuage. La ligne globale dit « Pas entièrement synchronisé », sans laisser entendre que se déconnecter ferait perdre des données.

### 3. Barre d'état en bas (fenêtre principale)

- Une barre fine en bas de `RootView`, visible sur tous les onglets, stylée avec les jetons Socle (`Socle.C`, `Socle.T.meta`, etc.) comme le reste de l'interface.
- La barre n'affiche que l'état global (`✓ Déconnexion sans risque` / `↑ Synchronisation… déconnexion déconseillée`).
- L'état de chaque compte s'affiche sur sa carte, dans l'onglet Comptes, au-dessus de l'état du montage (`synchronisé · cache 120 Mo`, `↑ 3 en attente · 2,1 Mo/s`, `2 en échec`). Au survol, une infobulle détaille : fichiers en cours de transfert avec leur pourcentage, noms des fichiers en attente (les premiers), taille du cache et nombre de fichiers.
- Masquée quand la case des Réglages est décochée (les cartes gardent leur état). Quand aucun compte n'est monté, la barre affiche un neutre « Aucun disque monté » plutôt que de disparaître, pour que la mise en page ne saute pas.
- Aspect approximatif :

```
┌─ Photos ─────────────── ⋯ ┐ ┌─ Archives ─────────────── ⋯ ┐
│ ↑ 3 en attente · 2,1 Mo/s │ │ synchronisé · cache 120 Mo  │
│ ● Monté          [Ouvrir] │ │ ● Monté           [Ouvrir]  │
└───────────────────────────┘ └─────────────────────────────┘
┌──────────────────────────────────────────────────────────┐
│ ↑ Synchronisation… déconnexion déconseillée              │
└──────────────────────────────────────────────────────────┘
```

### 4. Icône de la barre des menus et son menu

- Icône (`Presence.icon`) : ajouter une variante « envoi » — une petite flèche vers le haut — dès que l'état global n'est pas sans risque à cause d'envois en attente ; garder le nuage plein/contour et le point d'alerte de la veille tels quels. Un état attention (échec / manque d'espace) peut reprendre le point ou la flèche ; au choix du développeur, tant qu'il se distingue de « synchronisé ».
- Menu (`Presence.makeMenu`) : une première ligne désactivée avec l'état global, par exemple `✓ Tout est synchronisé — déconnexion sans risque` ou `↑ 3 fichiers en cours d'envoi (Dropbox)`, puis un séparateur, puis les éléments actuels. Le menu est reconstruit à chaque clic, il est donc à jour à l'ouverture. L'icône se rafraîchit quand `SyncStatus` publie.
- Infobulle de l'icône : la même ligne globale.

### 5. Démontage, sortie et mise à jour protégés

La protection vit à un seul endroit : une étape de « démontage sûr » dans `Mounter`, par laquelle passent tous les appelants. Ce sont le menu « … » de la carte, l'élément de la barre des menus, quitter, supprimer le compte et réautoriser, qui appellent tous `Mounter.unmount` aujourd'hui. Chaque appelant décide de ce que propose le panneau.

**Démonter** (menu « … » de la carte et élément de la barre des menus) :
- Si le compte a des envois en attente ou en cours, ne pas éjecter tout de suite. D'abord appeler rc `vfs/queue-set-expiry` (expiration 0 pour chaque élément en attente, ou équivalent) pour que les envois partent immédiatement au lieu d'attendre le délai d'écriture différée.
- Afficher un petit panneau d'attente : « Envoi de 3 fichiers vers Dropbox… » avec le nombre restant et un bouton **Arrêter quand même**. Quand le nombre atteint 0 (et que rien n'est en échec), éjecter automatiquement et fermer le panneau.
- **Arrêter quand même** : éjecter immédiatement, et **ne pas vider** le cache — les fichiers non envoyés restent et rclone les envoie au prochain montage de ce compte.
- Si des envois ont **échoué** (en échec > 0), le panneau le dit et propose **Arrêter quand même** (cache conservé) ou **Réessayer / continuer d'attendre** ; il n'éjecte jamais automatiquement vers un vidage.
- Si rc ne répond pas, traiter comme « inconnu » : avertir et proposer **Arrêter quand même** (cache conservé) plutôt que supposer que tout est synchronisé.

**Règle de vidage du cache** (mode minimal) : vider au démontage **seulement** si la dernière réponse rc avant l'arrêt indiquait en attente = 0, en cours = 0, en échec = 0. Sinon garder le dossier et marquer le compte **non envoyés conservés**. Un cache conservé est vidé au prochain démontage propre de ce compte (la règle normale, appliquée à nouveau). *(Choix du développeur, tranché à la relecture.)*

**Quitter**, à la demande de l'utilisateur (Quitter dans la barre des menus, ⌘Q, menu de l'appli) : `applicationShouldTerminate` affiche le même panneau, pour tous les comptes (« Envoi de 5 fichiers (Dropbox, Google Drive)… »). Ses boutons :
- **Arrêter quand même** : tout démonter, garder les caches qui contiennent encore des fichiers non envoyés, quitter.
- **Annuler** : ne pas quitter (`reply(toApplicationShouldTerminate: false)`).

Quand tout est synchronisé, l'appli démonte tout et quitte d'elle-même. Un compte en reconnexion ou inconnu ne peut pas indiquer sa progression : le panneau le dit et **Arrêter quand même** reste disponible. L'appli n'attend jamais indéfiniment sans le dire.

**Fermeture de session / extinction / redémarrage** *(décision de l'utilisateur)* : les distinguer d'une sortie normale grâce à la raison de sortie de l'événement Apple (`kAEQuitReason` sur l'événement Apple courant). Afficher le même panneau, mais retenir l'extinction **au plus ~30 secondes**. Ensuite, quitter comme si **Arrêter quand même** avait été choisi : les fichiers non envoyés restent dans le cache et le compte est marqué **non envoyés conservés**. Pas de bouton Annuler ici.

**Supprimer le compte** *(décision de l'utilisateur : avertir seulement)* : si le compte a des envois en attente, en cours ou en échec, ou est marqué non envoyés conservés, la confirmation de suppression affiche un avertissement : « N fichiers n'ont pas encore été envoyés et seront perdus. » **Supprimer** poursuit et **Annuler** abandonne. Pas de panneau d'attente. La suppression efface le dossier de cache du compte et son indicateur non envoyés conservés, quel que soit leur contenu.

**Réautoriser** (feuille de modification → `reauthorize()`) : cela fait passer le compte à un **nouveau nom de remote rclone** et supprime l'ancien. Le chemin du cache de rclone contient le nom du remote : les fichiers encore en attente sous l'ancien nom ne seraient jamais envoyés. Avant de basculer, la réautorisation attend la fin des envois de ce compte. La feuille affiche « Envoi de N fichiers avant de basculer… » dans son état occupé, avec **Annuler**, qui abandonne la réautorisation et laisse l'ancien remote intact. Des envois en échec bloquent la bascule avec un message ; l'utilisateur peut annuler ou réessayer. *(Tranché à la relecture.)*

**Mise à jour automatique** :
- La fonction `busy` du programme de mise à jour (App.swift) renvoie aussi vrai tant qu'un compte a des envois en attente, en cours ou en échec. Les installations automatiques attendent alors la vérification suivante.
- Une **installation manuelle** (« Installer ») ignore la partie « envois » de ce contrôle. Elle garde la partie démarrage / reconnexion. Avant de remplacer l'appli, elle passe par le même panneau qu'une sortie demandée par l'utilisateur.
- **L'installation est bloquée aujourd'hui :** `Updater.install()` s'arrête sur `guard !isBusy()` et revérifie avant `swapAndRelaunch`. La partie « envois » doit donc être exclue des deux contrôles pour les installations manuelles.
- **Moment du script :** `swapAndRelaunch` ne doit lancer `swap.sh` qu'une fois la sortie vraiment engagée (envois terminés, ou Arrêter quand même). Si l'utilisateur choisit **Annuler**, aucun script ne doit rester en attente pour remplacer l'appli lors d'une sortie ultérieure.
- **Sortie forcée :** le `exit(0)` de secours après 1 seconde ne doit pas se déclencher tant que le panneau est ouvert. Ne l'armer qu'une fois la sortie confirmée.

**Reconnexion automatique** : inchangée — elle ne vide déjà pas le cache, et rclone reprend les envois en attente au redémarrage.

### 6. Réglages

- Nouvelle case dans la carte Général : « Afficher la barre d'état de synchronisation » (fr/en/es/it), enregistrée dans UserDefaults par `@AppStorage`, cochée par défaut.
- La case masque seulement la barre. L'indicateur de la barre des menus et la protection au démontage / à la sortie restent toujours actifs.

### 7. Textes

Tous les nouveaux textes vont dans `Sources/L10n.swift`, dans les quatre langues. Clés attendues (noms au choix du développeur) : états de la barre (synchronisé, N en envoi, N en échec, inconnu, aucun disque monté), global sans risque / déconseillé, ligne du menu, titre / texte / nombre restant du panneau d'attente, Arrêter quand même, continuer d'attendre, message d'échec des envois, case des Réglages.

## Contraintes

- macOS 14+, mode Swift 5, compilé par `swiftc` depuis `build_app.sh` (pas de projet Xcode). Remarque : avec les Command Line Tools de macOS 27.3, le greffon de la macro `@State` manque ; la compilation demande pour l'instant `SDKROOT=…/MacOSX26.5.sdk` ou Xcode complet.
- Aucune nouvelle dépendance ; `URLSession` pour les appels rc.
- Point d'accès rc lié à `127.0.0.1` seulement, authentifié, mot de passe aléatoire par montage, jamais enregistré.
- Suivre le système de design Socle et le style du code (SwiftUI compact, commentaires en français).

## Laissé au développeur

- Intervalles d'interrogation et temporisations exacts, dans la limite de « assez léger pour passer inaperçu ».
- Rendu exact des éléments de la barre et de la pastille de l'icône, dans le style Socle.
- Présentation du panneau d'attente (feuille sur la fenêtre principale ou petite fenêtre indépendante quand la fenêtre est fermée — il doit fonctionner lors d'un démontage depuis la barre des menus, fenêtre fermée).
- Débordement quand beaucoup de comptes sont montés (noms tronqués, défilement, ou regroupement en un nombre).
- Interrogation de `vfs/queue` en continu, ou seulement pour les infobulles et le panneau d'attente.
