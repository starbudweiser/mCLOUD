"""mCLOUD, document « Présentation » (FR | EN)."""
from socle_pdf import *

d = Doc("presentation", ("Présentation", "Overview"), "cover-presentation.jpg")
d.cover(("Vos comptes cloud comme des disques dans le Finder, sans macFUSE.",
         "Your cloud accounts as drives in the Finder, without macFUSE."))
d.toc()

d.opener("1", ("Pourquoi mCLOUD", "Why mCLOUD"),
         ("Des fichiers répartis entre plusieurs services, ouverts au même endroit que les autres.",
          "Files spread over several services, opened in the same place as all your others."),
         "why.jpg", ("Présentation", "Overview"))

d.add(title(("Présentation", "Overview"), ("Ce que fait mCLOUD", "What mCLOUD does")) +
      cards([("Des disques dans le Finder", "Google Drive, Dropbox, OneDrive, iCloud Drive, S3, SFTP et d'autres se montent comme des disques.",
              "Drives in the Finder", "Google Drive, Dropbox, OneDrive, iCloud Drive, S3, SFTP and more mount as drives."),
             ("Sans extension système", "Un serveur WebDAV local, animé par rclone, que macOS monte lui-même. Ni extension noyau ni macFUSE.",
              "No system extension", "A local WebDAV server powered by rclone, mounted by macOS itself. No kernel extension, no macFUSE."),
             ("Peu de place sur le Mac", "Par défaut, les fichiers sont lus depuis le cloud avec un cache réduit. Le hors ligne s'active compte par compte.",
              "Little disk space", "By default, files are read from the cloud with a small cache. Offline use is turned on per account."),
             ("Chiffrement au choix", "Les fichiers peuvent être chiffrés sur le Mac avant l'envoi.",
              "Optional encryption", "Files can be encrypted on the Mac before upload.")]) +
      shot("accounts", ("Quatre comptes d'exemple.", "Four example accounts."), width="112mm"),
      ("Présentation", "Overview"))

d.opener("2", ("Comment ça marche", "How it works"),
         ("Ajouter, monter, travailler.", "Add, mount, work."),
         "how.jpg", ("Fonctionnement", "How it works"), right=True)

d.add(title(("Fonctionnement", "How it works"), ("En quatre étapes", "In four steps")) +
      steps([("<b>Ajouter un compte.</b> Choisissez le service et autorisez l'accès.", "<b>Add an account.</b> Pick the service and authorize access."),
             ("<b>Monter le disque.</b> À la main, depuis la barre de menus ou automatiquement au démarrage.", "<b>Mount the drive.</b> By hand, from the menu bar or automatically at startup."),
             ("<b>Travailler dans le Finder.</b> Ouvrez, copiez, renommez et, d'un clic droit, copiez un lien de partage.", "<b>Work in the Finder.</b> Open, copy, rename, and right-click to copy a share link."),
             ("<b>Laisser faire.</b> Après une veille du Mac, une coupure réseau ou une panne, mCLOUD reconnecte.", "<b>Leave it running.</b> After sleep, a network loss or a failure, mCLOUD reconnects.")]) +
      shot("add", ("Seize services au choix.", "Sixteen services to choose from."), width="84mm"),
      ("Fonctionnement", "How it works"))

d.chapter("3", ("En bref", "At a glance"))
d.add(title(("En bref", "At a glance"), ("Fiche technique", "Facts and limits")) +
      table((["Sujet", "Détail"], ["Topic", "Detail"]),
            [(["Version", "1.0.15 · licence MIT"], ["Version", "1.0.15 · MIT license"]),
             (["Système", "macOS 14 ou plus · Apple Silicon et Intel"], ["System", "macOS 14 or later · Apple Silicon and Intel"]),
             (["Services", "Google Drive, Dropbox, OneDrive, iCloud Drive, kDrive, Box, pCloud, MEGA, Amazon S3, Backblaze B2, Wasabi, autre S3, SFTP, FTP, Nextcloud, WebDAV"], ["Services", "Google Drive, Dropbox, OneDrive, iCloud Drive, kDrive, Box, pCloud, MEGA, Amazon S3, Backblaze B2, Wasabi, other S3, SFTP, FTP, Nextcloud, WebDAV"]),
             (["Langues", "Français, anglais, espagnol, italien"], ["Languages", "French, English, Spanish, Italian"]),
             (["Moteur", "rclone (MIT), inclus dans l'application"], ["Engine", "rclone (MIT), bundled with the app"]),
             (["Distribution", "Signée, notarisée, mise à jour depuis GitHub"], ["Distribution", "Signed, notarized, updated from GitHub"])]) +
      h3(("À savoir", "Good to know")) +
      bullets([("Sans mode hors ligne, il faut du réseau pour lire les fichiers.", "Without offline mode, you need a network to read files."),
               ("Pas de lien de partage pour un compte chiffré.", "No share link for an encrypted account."),
               ("Il n'y a pas de serveur mCLOUD. L'application ne contient ni publicité ni mesure d'audience.", "There is no mCLOUD server. The app has no ads and no analytics."),
               ("mCLOUD est indépendant des services cloud cités.", "mCLOUD is not affiliated with the cloud services mentioned.")]),
      ("En bref", "At a glance"))

d.chapter("4", ("Licence et soutien", "License and support"))
d.add(title(("Licence et soutien", "License and support"), ("Libre et gratuit", "Free and open source")) +
      identity("mCLOUD fait partie du DESKTOP MAC TOOLKIT.", "mCLOUD is part of the DESKTOP MAC TOOLKIT.") +
      text("mCLOUD est publié sous <b>licence MIT</b>, en l'état et sans garantie. Code source : <b>github.com/starbudweiser/mCLOUD</b>.",
           "mCLOUD is released under the <b>MIT license</b>, as is and without warranty. Source code: <b>github.com/starbudweiser/mCLOUD</b>.", tags=True) +
      note(("<b>♥ Soutenir le projet</b> : facultatif, aucune fonction bloquée. github.com/sponsors/starbudweiser",
            "<b>♥ Support the project</b>: optional, no feature locked. github.com/sponsors/starbudweiser")) +
      stats([("16", ("services", "services")), ("4", ("langues", "languages")), ("0", ("extension système", "system extensions")), ("1.0.15", ("version décrite", "version described"))]),
      ("Licence", "License"))
