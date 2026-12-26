# simple-arch

[Read in English](README.md)

Un petit environnement de bureau pour **Arch Linux** : la navigation de **Hyprland**, une interface entièrement écrite en **Quickshell**, et tout ce qu'il faut pour se servir d'un PC au quotidien sans passer par le terminal. Il est pensé d'abord pour un portable convertible, et marche aussi sur un PC fixe.

> **Projet en cours de développement.** Il est utilisable au quotidien, mais il reste des bugs et certaines parties peuvent changer.

![Bureau](docs/screenshots/desktop.webp)

## Pourquoi ce projet

La navigation de Hyprland est très agréable, mais il faut souvent tout assembler soi-même pour obtenir un bureau complet. C'est encore plus vrai sur un PC convertible : clavier tactile, rotation de l'écran et mode tablette manquent sur la plupart des bureaux Linux.

simple-arch réunit tout cela dans un seul environnement, avec trois objectifs :

- **facile à installer et à maintenir** : un seul script, et les mises à jour depuis la barre ;
- **fonctionnel avant d'être décoratif** : ce qui peut être automatisé l'est ;
- **personnalisable** : réglages complets, raccourcis modifiables et scripts propres à chaque PC.

Le code a été écrit en grande partie avec l'aide de l'IA. Le développement et les essais se font sur un **ASUS Zenbook Flip OLED (UX363EA)** et dans de nombreuses VM.

## Installation

Il faut un Arch Linux déjà installé, une connexion internet et un compte qui peut utiliser `sudo`.

```sh
curl -fsSL https://raw.githubusercontent.com/BKNadir/simple-arch/main/bootstrap.sh | bash
```

Ou depuis le dépôt :

```sh
git clone https://github.com/BKNadir/simple-arch.git ~/dotfiles
~/dotfiles/install.sh
```

Le script s'occupe du reste. Ses questions viennent en premier ; une fois tes choix faits, il demande le mot de passe et continue seul jusqu'à la fin :

1. il demande si tu veux l'**écran de connexion de simple-arch** ou garder le tien ;
2. il demande quels logiciels ajouter (navigateur, bureautique, discussion, jeux, VPN…) ; rien n'est ajouté sans être choisi, et ce qui est déjà installé est indiqué ;
3. il installe le pilote de la carte graphique détectée ;
4. il met en place le bureau et l'animation de démarrage ;
5. il garde une copie de tes anciens réglages dans `~/.dotfiles-backup-…`.

**Redémarre** à la fin, connecte-toi, et le bureau s'ouvre. Si tu as gardé ton écran de connexion, choisis Hyprland dans sa liste. Sans aucun écran de connexion, connecte-toi dans la console et tape `start-hyprland`.

Pour changer d'avis sur l'écran de connexion, relance `install.sh` : il repose la question.

```sh
~/dotfiles/install.sh --apps   # choisir d'autres logiciels plus tard
~/dotfiles/install.sh --gpu    # voir les pilotes prévus, sans rien installer
```

### Mettre à jour

L'icône des mises à jour, dans la barre, met aussi à jour simple-arch lui-même, directement depuis ce dépôt. Dans un terminal :

```sh
simple-arch update
```

- Tes réglages sont gardés, et les fichiers que tu as modifiés aussi : si toi et la nouvelle version avez changé les mêmes lignes, rien n'est mis à jour et le fichier est indiqué.
- Les nouveaux paquets et les fichiers du système sont gérés aussi. Le mot de passe n'est demandé que s'il y en a, avant tout changement.
- Seul ce qui a changé est téléchargé, et ce qui a servi à compiler un programme est supprimé une fois qu'il est installé.
- `simple-arch check` dit s'il y a une nouvelle version, `simple-arch version` donne la tienne.

Installé avant le 25 décembre 2026 ? Fais-le à la main une dernière fois : `cd ~/dotfiles && git pull && ./install.sh --links`.

### Sur un Arch qui a déjà un bureau

Le script a été testé en machine virtuelle sur un Arch vierge et sur des installations de KDE, GNOME, Xfce et Hyprland. L'ancien bureau reste installé et se choisit à la connexion. À savoir :

- l'ancien écran de connexion (SDDM, GDM, LightDM…) n'est remplacé que si tu le demandes, et il reste installé ;
- PulseAudio et jack2 sont remplacés par PipeWire ;
- le verrouillage d'écran de GNOME ne marche qu'avec GDM : avec GNOME, mieux vaut garder ton écran de connexion ;
- la session Xfce Wayland demande d'installer `labwc`.

## Ce qu'il sait faire

### Le bureau

- Barre en îlots : bureaux, heure, musique en cours, réseau, son, batterie, icônes des applications, à glisser pour les ranger ou les cacher.
- Lanceur : les applications les plus utilisées, toutes les autres, et une recherche qui trouve aussi les fenêtres ouvertes, les réglages et, au choix, les fichiers. Un clic droit désinstalle une application.
- Historique du presse-papiers, captures d'écran, notifications, verrouillage.
- Clair, sombre ou **OLED** (noir pur, écran par écran, avec une protection contre le marquage).
- Sélecteur de fonds d'écran animé, avec un fond pour chacune des six couleurs du thème.
- **Icônes à droite de la barre** : chacune peut être masquée, et glissée à une autre place. Dans *Réglages → Barre*.
- **Mémoire compressée** (zram), de 0 à la mémoire du PC : les applications ne sont plus fermées quand elle vient à manquer. Dans *Réglages → Stockage*.
- Interface traduite en **27 langues**.
- **Météo** dans l'îlot central, avec une icône animée qui suit le temps qu'il fait dehors, et les cinq prochains jours dans son menu. Ville, unité, couleur ou monochrome, animée ou non : au choix.
- Le **bouton d'alimentation** ouvre un menu au lieu d'éteindre le PC d'un coup.
- **Déverrouillage avec le visage** sur les PC qui ont une caméra infrarouge, ou **avec le doigt**, qui peut aussi remplacer le mot de passe de `sudo`. Facultatif ; le mot de passe marche toujours.
- Écran de connexion aux mêmes couleurs, au choix à l'installation, qui ouvre aussi les autres bureaux installés.

L'îlot central : calendrier, lecteur et météo.

![Îlot central](docs/screenshots/island.webp)

![Icônes de la météo](docs/screenshots/weather.webp)

Le lanceur et l'historique du presse-papiers :

| ![Lanceur](docs/screenshots/launcher.webp) | ![Historique du presse-papiers](docs/screenshots/clipboard.webp) |
|:---:|:---:|
| *Lanceur* | *Historique du presse-papiers* |

Le sélecteur de fonds d'écran :

![Sélecteur de fonds d'écran](docs/screenshots/wallpaper.webp)

L'écran de connexion :

![Écran de connexion](docs/screenshots/greeter.webp)

Il ouvre aussi les autres bureaux installés :

![Choix de la session](docs/screenshots/greeter-sessions.webp)

<details>
<summary><b>Le reste du bureau : notifications, aide, menu d'alimentation, verrouillage, démarrage</b></summary>

| ![Notifications](docs/screenshots/notification.webp) | ![La cloche de la barre](docs/screenshots/notification-bell.webp) |
|:---:|:---:|
| *Notifications* | *La cloche de la barre* |

Elles arrivent sur l'écran que vous utilisez, à l'endroit choisi : un coin ou le milieu d'un côté. Celles d'une même application sont empilées ; poussez-en une vers le bord pour la fermer. Celles que vous avez manquées attendent derrière la cloche de la barre jusqu'à la fin de la session.

![Tous les raccourcis](docs/screenshots/help.webp)

![Menu d'alimentation](docs/screenshots/power.webp)

![Écran verrouillé](docs/screenshots/lock.webp)

![Démarrage](docs/screenshots/boot.webp)

</details>

### Les réglages

Tout se règle dans une seule fenêtre : réseau et VPN, Bluetooth, imprimantes, écrans, son, énergie et limite de charge, clavier, souris, applications par défaut et au démarrage, comptes, stockage, accessibilité, raccourcis…

![Réglages](docs/screenshots/settings-appearance.webp)

<details>
<summary><b>Les 29 pages de réglages</b></summary>

| ![Réseau et internet](docs/screenshots/settings-network.webp) | ![Bluetooth](docs/screenshots/settings-bluetooth.webp) |
|:---:|:---:|
| *Réseau et internet* | *Bluetooth* |
| ![My Phone](docs/screenshots/settings-phone.webp) | ![Imprimantes](docs/screenshots/settings-printers.webp) |
| *My Phone* | *Imprimantes* |
| ![Apparence](docs/screenshots/settings-appearance.webp) | ![Fond d'écran](docs/screenshots/settings-wallpaper.webp) |
| *Apparence* | *Fond d'écran* |
| ![Animations](docs/screenshots/settings-animations.webp) | ![Fenêtres](docs/screenshots/settings-windows.webp) |
| *Animations* | *Fenêtres* |
| ![Barre et météo](docs/screenshots/settings-bar.webp) | ![Notifications](docs/screenshots/settings-notifications.webp) |
| *Barre et météo* | *Notifications* |
| ![Son](docs/screenshots/settings-sound.webp) | ![Écrans](docs/screenshots/settings-screens.webp) |
| *Son* | *Écrans* |
| ![Énergie](docs/screenshots/settings-power.webp) | ![Clavier](docs/screenshots/settings-keyboard.webp) |
| *Énergie* | *Clavier* |
| ![Souris et pavé tactile](docs/screenshots/settings-mouse.webp) | ![Tablette](docs/screenshots/settings-tablet.webp) |
| *Souris et pavé tactile* | *Tablette* |
| ![Applications](docs/screenshots/settings-applications.webp) | ![Langue et région](docs/screenshots/settings-language.webp) |
| *Applications* | *Langue et région* |
| ![Date et heure](docs/screenshots/settings-date.webp) | ![Comptes](docs/screenshots/settings-accounts.webp) |
| *Date et heure* | *Comptes* |
| ![Confidentialité et sécurité](docs/screenshots/settings-security.webp) | ![Stockage](docs/screenshots/settings-storage.webp) |
| *Confidentialité et sécurité* | *Stockage* |
| ![Mises à jour](docs/screenshots/settings-updates.webp) | ![Accessibilité](docs/screenshots/settings-accessibility.webp) |
| *Mises à jour* | *Accessibilité* |
| ![Raccourcis](docs/screenshots/settings-shortcuts.webp) | ![Custom](docs/screenshots/settings-custom.webp) |
| *Raccourcis* | *Custom* |
| ![Système](docs/screenshots/settings-system.webp) | ![Visage et empreinte](docs/screenshots/settings-identity.webp) |
| *Système* | *Visage et empreinte* |
| ![Accès à distance](docs/screenshots/settings-remote.webp) | ![Icônes de la barre](docs/screenshots/settings-bar-icons.webp) |
| *Accès à distance* | *Icônes de la barre* |

</details>

Les réglages courants sont aussi dans les menus de la barre :

| ![Wi-Fi](docs/screenshots/wifi.webp) | ![Son](docs/screenshots/sound-menu.webp) |
|:---:|:---:|
| *Wi-Fi* | *Son* |
| ![Système](docs/screenshots/system.webp) | ![Réglages rapides](docs/screenshots/quick-settings.webp) |
| *Système* | *Réglages rapides* |

### L'accès à distance

**Réglages > Accès à distance** ouvre le PC à tes autres machines, et tout est éteint tant que tu ne l'allumes pas :

- **SSH** : un terminal de ce PC. Les clés qui l'ouvrent y sont listées, à ajouter ou à retirer, tout comme celles que ce PC utilise.
- **Bureau à distance (RDP)** : l'écran, avec le clavier, la souris, le son et le presse-papiers, depuis le client fourni avec Windows ou n'importe quel autre. Il a son propre mot de passe, un message prévient quand quelqu'un est connecté, et l'écran se verrouille à son départ. Il utilise [hypr-rdp](https://github.com/MuNeNICK/hypr-rdp), un projet jeune, compilé sur le PC quand tu le demandes, ce qui prend plusieurs minutes. Garde-le sur ton propre réseau, et passe par un VPN de l'extérieur.

Dans l'autre sens, Remmina (RDP, VNC et SSH) est proposé à l'installation. Une fois connecté, les raccourcis du bureau vont à l'autre PC ; la touche Ctrl de droite les rend.

### Le son

Des **canaux virtuels** regroupent les applications (média, navigateur, discussion, jeux…). Chaque canal a deux volumes : ce que tu entends, et ce que les autres entendent dans le mix, par exemple pour un direct.

Une **réduction de bruit** du micro (menu Son, sous le micro) enlève le bruit autour de toi et ce que joue le PC, pour toutes les applications qui utilisent le micro habituel. Elle est éteinte au départ.

![Canaux de son](docs/screenshots/sound-channels.webp)

### Les outils intégrés

- **Fichiers** : onglets, deux panneaux, glisser-déposer, partages réseau (SMB, NFS, SFTP, FTP, WebDAV) et mémoire du téléphone.
  - **Aperçu** : un clic sur un fichier montre ce qu'il contient à côté de la liste : images, vidéos, musique, PDF, texte et code, Word, Excel, PowerPoint, OpenDocument, livres numériques, polices, archives. `F3` le cache ou l'affiche.
  - **Archives** : ouvre zip, 7z, rar, tar.* et d'autres, crée des zip, 7z et tar.gz, avec un mot de passe si tu veux.
- **Calculatrice** avec fonctions, variables et courbes.
- **Gestionnaire des tâches**.
- **Mises à jour** depuis la barre : simple-arch lui-même, pacman, AUR, Flatpak et Snap, avec la raison si un paquet échoue.

![Fichiers](docs/screenshots/files.webp)

![Calculatrice](docs/screenshots/calculator.webp)

![Courbe](docs/screenshots/graph.webp)

![Gestionnaire des tâches](docs/screenshots/tasks.webp)

### Visage et empreinte

La page n'apparaît que sur un PC qui a une caméra infrarouge ou un lecteur d'empreinte reconnu. Rien n'est actif tant que tu n'as pas ajouté un visage ou un doigt, et le mot de passe marche toujours.

- **Visage** : pour l'écran de verrouillage seulement. La fenêtre te guide, avec l'image de la caméra, et demande d'abord ton mot de passe. Aucune image n'est gardée, seulement des nombres qui restent sur le PC. Après cinq visages inconnus, il ne reste que le mot de passe.
- **Doigt** : pour l'écran de verrouillage, et pour `sudo` dans le terminal si tu l'actives. Après dix secondes ou deux doigts refusés, `sudo` demande le mot de passe.

![Visage et empreinte](docs/screenshots/settings-identity.webp)

> Le visage est pratique, pas plus sûr qu'un mot de passe : une photo bien imprimée ou une personne qui te ressemble peut être acceptée.

### Tablette et convertible

- Passage automatique en mode tablette quand l'écran est replié, avec une interface plus grande.
- **Clavier tactile** complet, avec Ctrl, Alt, Super, AltGr et les flèches.
- Rotation automatique de l'écran, du tactile et du stylet, avec un assistant qui apprend comment ton PC se replie et tourne.
- Clavier et touchpad du PC coupés quand l'écran est replié.
- **Capot fermé avec un autre écran** : l'écran du portable et la rotation s'éteignent, et tu as cinq secondes pour cliquer ou appuyer sur une touche et continuer. Sinon, le PC se verrouille et se met en veille. S'il est gardé éveillé, il se verrouille seulement. Réglages → Énergie change ce délai, ou désactive la question : le PC reste alors allumé.

![Clavier tactile](docs/screenshots/keyboard.webp)

![En portrait](docs/screenshots/portrait.webp)

L'assistant demande de replier et de tourner le PC, et apprend ainsi ses capteurs :

<details>
<summary><b>Le calibrage, étape par étape</b></summary>

| ![1. Départ](docs/screenshots/calibration-1.webp) | ![2. Replier l'écran](docs/screenshots/calibration-2.webp) | ![3. Tenir en paysage](docs/screenshots/calibration-3.webp) |
|:---:|:---:|:---:|
| *1. Départ* | *2. Replier l'écran* | *3. Tenir en paysage* |
| ![4. Tourner](docs/screenshots/calibration-4.webp) | ![5. Vérifier le sens](docs/screenshots/calibration-5.webp) | ![6. Retourner](docs/screenshots/calibration-6.webp) |
| *4. Tourner* | *5. Vérifier le sens* | *6. Retourner* |
| ![7. Essayer](docs/screenshots/calibration-7.webp) | ![8. Déplier](docs/screenshots/calibration-8.webp) | ![9. Terminé](docs/screenshots/calibration-9.webp) |
| *7. Essayer* | *8. Déplier* | *9. Terminé* |

</details>

### My Phone

Relie un téléphone Android au bureau, à la manière de Link to Windows : notifications, messages, appels, contacts, photos, applications et écran du téléphone, envoi de fichiers, presse-papiers, musique et partage de connexion allumé depuis le PC. Quand sa musique est écoutée sur le PC, les deux partagent le même volume : régler l'un règle l'autre.

| ![Accueil](docs/screenshots/my-phone.webp) | ![Messages](docs/screenshots/my-phone-messages.webp) | ![Notifications](docs/screenshots/my-phone-notifications.webp) |
|:---:|:---:|:---:|
| *Accueil* | *Messages* | *Notifications* |
| ![Appels](docs/screenshots/my-phone-calls.webp) | ![Photos](docs/screenshots/my-phone-photos.webp) | ![Applications](docs/screenshots/my-phone-apps.webp) |
| *Appels* | *Photos* | *Applications* |

Il faut l'application « Lien avec Windows » sur le téléphone et un compte Microsoft. Cette partie est écrite en Rust, dans `my-phone/`. Elle a été essayée avec peu de téléphones. Ce projet n'est pas lié à Microsoft.

### La zone Custom

Chaque PC a ses particularités. Un fichier Lua déposé dans `~/.config/hypr/custom/` ajoute une fonction, qui s'active ou se désactive dans *Réglages → Custom*. Ces fichiers restent sur ton PC et ne sont jamais envoyés dans le dépôt.

Par exemple : activer le pavé numérique lumineux d'un touchpad.

## Raccourcis utiles

| Touches | Action |
|---|---|
| `Super + H` | Aide : tous les raccourcis |
| `Super + Entrée` | Terminal |
| `Super + D` | Lanceur |
| `Super + E` | Fichiers |
| `Super + M` | Lecteur de musique : ouvre celui par défaut, ou affiche / masque ceux en arrière-plan |
| `Super + C` | Calculatrice |
| `Super + V` | Historique du presse-papiers |
| `Super + I` | Réglages |
| `Super + W` | Fond d'écran |
| `Super + Q` | Fermer la fenêtre |
| `Super + Shift + S` | Capturer une zone |
| `Super + L` | Verrouiller |
| `Super + Ctrl + K` | Changer de disposition de clavier |
| `Super + Ctrl + Q` | Menu d'alimentation |
| `Ctrl + Shift + Échap` | Gestionnaire des tâches |

Ils se changent dans *Réglages → Raccourcis*.

On peut configurer plusieurs claviers dans *Réglages → Clavier*, depuis la liste ou en pressant quelques touches pour les reconnaître. Les raccourcis gardent leur place sur tous (la rangée des chiffres reste celle des espaces, en AZERTY comme en QWERTY), seules les lettres suivent la disposition, et l'aide affiche les bonnes touches.

## Limites connues

- Arch Linux uniquement.
- Testé sur peu de matériel : les cartes NVIDIA et les autres PC convertibles n'ont pas encore été essayés.
- Le déverrouillage avec le visage n'a été essayé que sur un seul PC, et l'empreinte seulement avec un lecteur simulé.
- Un logiciel Snap déjà installé n'est pas reconnu par le script d'installation.

## Contribuer

Toute aide est la bienvenue, avec ou sans IA : signaler un problème, le corriger, traduire, proposer une idée. Ouvre une [issue](https://github.com/BKNadir/simple-arch/issues) ou une pull request.

Dis simplement quel PC tu as et comment tu as testé ton changement.

## Remerciements

- [Hyprland](https://hypr.land) et [Quickshell](https://quickshell.org), sans qui rien de tout ça n'existerait.
- [qs-wallpaper-picker](https://github.com/magetsu002/qs-wallpaper-picker) de magetsu002, dont l'allure a inspiré le sélecteur de fonds d'écran.
- [Open-Meteo](https://open-meteo.com), qui fournit les données météo.
- [OpenCV](https://opencv.org) et ses [modèles](https://github.com/opencv/opencv_zoo), qui reconnaissent le visage, et [fprintd](https://fprint.freedesktop.org), qui lit les empreintes.
