"""mCLOUD, document « Guide d'utilisation » (FR | EN)."""
from socle_pdf import *

d = Doc("guide", ("Guide d'utilisation", "User Guide"), "cover-guide.jpg")
d.cover(("Ajouter vos comptes cloud, les ouvrir comme des disques dans le Finder, partager un fichier et régler l'application.",
         "Add your cloud accounts, open them as drives in the Finder, share a file and set up the app."))
d.toc()

# 1
d.opener("1", ("Installer et ajouter un compte", "Install and add an account"),
         ("De la première ouverture au premier disque.", "From first launch to your first drive."),
         "install.jpg", ("Premiers pas", "Getting started"))

d.add(title(("Premiers pas", "Getting started"), ("Installer mCLOUD", "Install mCLOUD")) +
      steps([("Téléchargez <b>mCLOUD-&lt;version&gt;-macOS.zip</b> sur la page Releases de github.com/starbudweiser/mCLOUD.",
              "Download <b>mCLOUD-&lt;version&gt;-macOS.zip</b> from the Releases page at github.com/starbudweiser/mCLOUD."),
             ("Décompressez-le et glissez mCLOUD.app dans le dossier Applications.", "Unzip it and drag mCLOUD.app to the Applications folder."),
             ("Ouvrez l'application. Elle est signée et notarisée.", "Open the app. It is signed and notarized.")]) +
      note(("Il faut macOS 14 ou plus récent, sur Mac Apple Silicon ou Intel. Aucune extension système ni macFUSE à installer.",
            "You need macOS 14 or later, on an Apple Silicon or Intel Mac. There is no kernel extension and no macFUSE to install.")) +
      h3(("Ajouter un compte", "Add an account")) +
      steps([("Dans <b>Comptes</b>, cliquez sur <b>Ajouter un compte</b> et choisissez le service.", "In <b>Accounts</b>, click <b>Add an account</b> and pick the service."),
             ("Donnez un nom au disque, puis remplissez les champs demandés.", "Name the drive, then fill in the requested fields."),
             ("Cochez au besoin le chiffrement et le montage au démarrage, puis cliquez sur <b>Se connecter</b>.", "Tick encryption and mount at startup if you want them, then click <b>Connect</b>.")]),
      ("Premiers pas", "Getting started"))

d.add(title(("Nouveau compte", "New account"), ("Choisir et remplir", "Pick and fill in")) +
      shot("add", ("Les services proposés.", "The available services."), width="78mm") +
      text("Si le service s'autorise dans le navigateur, mCLOUD ne voit jamais votre mot de passe. mCLOUD teste la connexion avant d'enregistrer le compte ; en cas d'échec, rien n'est gardé et le message d'erreur s'affiche.",
           "When a service authorizes in the browser, mCLOUD never sees your password. mCLOUD tests the connection before saving the account. If it fails, nothing is kept and the error message is shown.") +
      h3(("Depuis CloudMounter", "Coming from CloudMounter")) +
      text("Si les réglages de CloudMounter sont présents sur le Mac, un bouton <b>Importer de CloudMounter</b> apparaît. Il reprend la liste des comptes. Les jetons et mots de passe ne sont pas lus : chaque compte est à autoriser de nouveau.",
           "If CloudMounter settings exist on the Mac, an <b>Import from CloudMounter</b> button appears. It brings over the account list. Tokens and passwords are not read, so each account has to be authorized again."),
      ("Premiers pas", "Getting started"))

d.add(title(("Services", "Services"), ("Ce qu'il faut pour se connecter", "What you need to sign in")) +
      table((["Service", "Champs"], ["Service", "Fields"]),
            [(["Google Drive, Dropbox, OneDrive, Box, pCloud", "Autorisation dans le navigateur. ID et secret client facultatifs."], ["Google Drive, Dropbox, OneDrive, Box, pCloud", "Browser authorization. Client ID and secret are optional."]),
             (["Infomaniak kDrive", "ID du kDrive, puis autorisation dans le navigateur"], ["Infomaniak kDrive", "kDrive ID, then browser authorization"]),
             (["iCloud Drive", "Identifiant Apple, mot de passe, puis code de vérification"], ["iCloud Drive", "Apple ID, password, then a verification code"]),
             (["MEGA", "Identifiant, mot de passe"], ["MEGA", "Username, password"]),
             (["Amazon S3, Wasabi", "Clé d'accès, clé secrète, région facultative"], ["Amazon S3, Wasabi", "Access key, secret key, optional region"]),
             (["Autre S3", "Point d'accès, clé d'accès, clé secrète, région facultative"], ["Other S3", "Endpoint, access key, secret key, optional region"]),
             (["Backblaze B2", "ID de compte, clé d'application"], ["Backblaze B2", "Account ID, application key"]),
             (["SFTP", "Serveur, identifiant ; port, mot de passe ou fichier de clé privée"], ["SFTP", "Server, username; port, password or private key file"]),
             (["FTP", "Serveur, identifiant, mot de passe ; port facultatif"], ["FTP", "Server, username, password; optional port"]),
             (["Nextcloud", "Adresse (URL), identifiant, mot de passe"], ["Nextcloud", "Address (URL), username, password"]),
             (["WebDAV", "Adresse (URL) ; identifiant et mot de passe facultatifs"], ["WebDAV", "Address (URL); optional username and password"])]),
      ("Premiers pas", "Getting started"))

# 2
d.opener("2", ("Disques et comptes", "Drives and accounts"),
         ("Monter, ouvrir, démonter, régler chaque compte.", "Mount, open, unmount and tune each account."),
         "drives.jpg", ("Disques", "Drives"), right=True)

d.add(title(("Disques", "Drives"), ("La fenêtre des comptes", "The accounts window")) +
      shot_marked("accounts", [(57.5, 4.8), (24, 18.5), (40.5, 18.5), (18, 30), (32.5, 30), (12, 67)],
                  [("Onglets Comptes, Veille et Réglages.", "Accounts, Watch and Settings tabs."),
                   ("Nom du disque et service ; « Chiffré » s'ajoute pour un compte chiffré.", "Drive name and service, plus “Encrypted” for an encrypted account."),
                   ("Menu : réglages du compte, et démontage quand il est monté.", "Menu: account settings, and unmount when it is mounted."),
                   ("État : non monté, connexion, monté, reconnexion ou erreur.", "Status: not mounted, connecting, mounted, reconnecting or error."),
                   ("Monter, puis Ouvrir pour afficher le disque dans le Finder.", "Mount, then Open to show the drive in the Finder."),
                   ("Ajouter un compte.", "Add an account.")]) +
      note(("Le disque apparaît dans le Finder sous /Volumes. Quitter mCLOUD démonte proprement tous les disques ; fermer la fenêtre les laisse montés.",
            "The drive appears in the Finder under /Volumes. Quitting mCLOUD unmounts every drive cleanly. Closing the window leaves them mounted.")),
      ("Disques", "Drives"))

d.add(title(("Réglages du compte", "Account settings"), ("Cache, démarrage, identifiant", "Cache, startup, ID")) +
      shot("edit", ("Menu « … » du compte, puis Réglages.", "The account's “…” menu, then Settings."), width="100mm") +
      table((["Cache", "Comportement"], ["Cache", "Behaviour"]),
            [(["Minimal (par défaut)", "1 Go au plus, vidé au démontage. Il faut du réseau."], ["Minimal (default)", "1 GB at most, cleared on unmount. Needs a network."]),
             (["Équilibré", "Les derniers fichiers ouverts, 2 Go et 6 h au plus"], ["Balanced", "Recently opened files, up to 2 GB and 6 h"]),
             (["Hors ligne", "Les fichiers ouverts restent sur le Mac et se synchronisent au retour du réseau. Taille (1 à 500 Go) et durée (1 à 365 jours) réglables."], ["Offline", "Opened files stay on the Mac and sync when the network is back. Size (1 to 500 GB) and retention (1 to 365 days) are adjustable."])]),
      ("Disques", "Drives"))

d.add(title(("Sécurité", "Security"), ("Chiffrement et données", "Encryption and data")) +
      shot("form", ("Chiffrement activé sur un compte Amazon S3.", "Encryption turned on for an Amazon S3 account."), width="72mm") +
      bullets([("Les fichiers et leurs noms sont chiffrés avant l'envoi et rangés dans un dossier <code>mcloud-crypt</code> du compte.", "Files and their names are encrypted before upload and stored in an <code>mcloud-crypt</code> folder of the account."),
               ("Le mot de passe de chiffrement est dans le Trousseau. Sans lui, les fichiers chiffrés sont illisibles.", "The encryption password is in the Keychain. Without it, the encrypted files cannot be read."),
               ("Les autorisations et identifiants des comptes sont dans le dossier de configuration de mCLOUD, dans votre bibliothèque.", "Account tokens and credentials are kept in mCLOUD's configuration folder, in your Library."),
               ("<b>Supprimer ce compte</b> le retire de mCLOUD. Les fichiers en ligne ne sont pas touchés.", "<b>Remove this account</b> takes it out of mCLOUD. Your online files are not touched.")]),
      ("Sécurité", "Security"))

# 3
d.chapter("3", ("Partager un fichier", "Share a file"))
d.add(title(("Partage", "Sharing"), ("Copier le lien de partage", "Copy a share link")) +
      steps([("Dans <b>Réglages</b>, cliquez sur <b>Gérer l'extension…</b> et activez l'extension Finder de mCLOUD.", "In <b>Settings</b>, click <b>Manage extension…</b> and turn on the mCLOUD Finder extension."),
             ("Sur un disque monté, faites un clic droit sur un fichier.", "On a mounted drive, right-click a file."),
             ("Choisissez <b>mCLOUD : copier le lien de partage</b>. Le lien arrive dans le presse-papiers.", "Choose <b>mCLOUD: Copy Share Link</b>. The link goes to the clipboard.")]) +
      note(("Toute personne qui a ce lien peut ouvrir le fichier.", "Anyone with the link can open the file.")) +
      bullets([("La commande existe aussi dans le menu Services de macOS.", "The command is also in the macOS Services menu."),
               ("Un compte chiffré ne donne pas de lien : il ne mènerait qu'à un fichier illisible.", "An encrypted account gives no link, since it would only lead to an unreadable file."),
               ("Si le service ne sait pas créer de lien, son message d'erreur s'affiche.", "If the service cannot create links, its error message is shown.")]),
      ("Partage", "Sharing"))

# 4
d.opener("4", ("Reconnexion et veille", "Reconnection and watch"),
         ("Les garde-fous qui tournent en arrière-plan.", "The safeguards running in the background."),
         "watch.jpg", ("Veille", "Watch"))

d.add(title(("Veille", "Watch"), ("Ce qui est surveillé", "What is watched")) +
      shot("watch", ("L'onglet Veille quand tout va bien.", "The Watch tab when all is well.")) +
      bullets([("Un disque monté est vérifié toutes les trois minutes, au réveil du Mac et au retour du réseau. S'il est tombé, mCLOUD le remonte.", "A mounted drive is checked every three minutes, when the Mac wakes and when the network returns. If it dropped, mCLOUD mounts it again."),
               ("Une fois par jour, mCLOUD lit les notes de version de rclone sur GitHub et teste chaque compte.", "Once a day, mCLOUD reads rclone's release notes on GitHub and tests each account."),
               ("Signalements : <b>Code à corriger</b>, <b>Reconnexion</b> ou <b>Information</b>. Aucune notification : un compteur sur l'onglet et un point sur l'icône.", "Findings are <b>Code fix needed</b>, <b>Reconnect</b> or <b>Information</b>. No notification: a counter on the tab and a dot on the icon."),
               ("<b>Ouvrir le rapport</b> affiche un fichier Markdown, rédigé en français.", "<b>Open the report</b> opens a Markdown file, written in French.")]),
      ("Veille", "Watch"))

# 5
d.chapter("5", ("Réglages et mises à jour", "Settings and updates"))
d.add(title(("Réglages", "Settings"), ("L'application", "The app")) +
      shot("settings", ("L'onglet Réglages.", "The Settings tab.")) +
      bullets([("Lancer mCLOUD à l'ouverture de session.", "Launch mCLOUD at login."),
               ("Afficher mCLOUD dans le Dock, la barre de menus ou les deux (par défaut). L'icône du nuage est pleine quand un disque est monté.", "Show mCLOUD in the Dock, the menu bar or both (default). The cloud icon is filled when a drive is mounted."),
               ("Le menu de l'icône monte et démonte chaque compte.", "The icon's menu mounts and unmounts each account."),
               ("Mises à jour : recherche quotidienne sur GitHub, installation automatique par défaut après vérification de la signature.", "Updates: a daily check on GitHub, installed automatically by default once the signature is verified."),
               ("Langues : français, anglais, espagnol, italien, selon la langue du système (anglais sinon).", "Languages: French, English, Spanish and Italian, following the system language (English otherwise).")]),
      ("Réglages", "Settings"))

# 6
d.chapter("6", ("En cas de problème", "Troubleshooting"))
d.add(title(("Dépannage", "Troubleshooting"), ("Situations courantes", "Common cases")) +
      table((["Situation", "À faire"], ["Situation", "What to do"]),
            [(["Erreur à l'ajout d'un compte", "Vérifiez les champs et le réseau, puis recommencez."], ["Error while adding an account", "Check the fields and the network, then try again."]),
             (["« Reconnexion » dans la veille", "L'autorisation a expiré ou a été révoquée. Pour Google Drive, Dropbox, OneDrive, Box ou pCloud, les réglages du compte permettent de réautoriser avec votre identifiant d'application ; sinon, supprimez le compte et ajoutez-le de nouveau."], ["“Reconnect” in the watch", "The authorization expired or was revoked. For Google Drive, Dropbox, OneDrive, Box or pCloud, the account settings can authorize again with your own application ID. Otherwise, remove the account and add it again."]),
             (["Google Drive lent ou limité", "Créez votre propre identifiant d'application (lien dans les réglages du compte), puis Réautoriser."], ["Google Drive slow or throttled", "Create your own application ID (link in the account settings), then Authorize again."]),
             (["Pas de commande au clic droit", "Activez l'extension depuis Réglages."], ["No right-click command", "Turn the extension on from Settings."]),
             (["Plus d'icône à l'écran", "Ouvrez mCLOUD depuis le dossier Applications : la fenêtre revient."], ["No icon anywhere", "Open mCLOUD from the Applications folder and the window comes back."])]) +
      identity("mCLOUD · DESKTOP MAC TOOLKIT · licence MIT, fourni en l'état.", "mCLOUD · DESKTOP MAC TOOLKIT · MIT license, provided as is.") +
      note(("Application indépendante, sans lien avec les services cloud cités. Moteur de connexion : rclone (licence MIT).",
            "Independent app, not affiliated with the cloud services mentioned. Connection engine: rclone (MIT license).")),
      ("Dépannage", "Troubleshooting"))
