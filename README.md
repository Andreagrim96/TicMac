# TicMac

TicMac trasforma lo sfondo della scrivania e la schermata di blocco del Mac in un orologio. Scegli un quadrante e TicMac lo mostra dal vivo, a tutto schermo, su ogni monitor.

## Quadranti

- **Aeroporto**: tabellone delle partenze a palette, con l’ora grande al centro dello schermo.
- **Stazione**: tabellone dei treni a LED color ambra, a matrice di punti, con l’ora grande al centro.
- **Retrò**: orologio a palette minimalista, ispirato ai vecchi orologi meccanici, con tema scuro o chiaro.

Per ogni quadrante puoi scegliere il formato 24 o 12 ore e se mostrare i secondi e la data.

## Come funziona

- **Sfondo della scrivania.** macOS non offre un’API per gli sfondi animati. TicMac mette su ogni schermo una finestra senza bordi al livello della scrivania: sotto le icone, su tutte le scrivanie (Spaces) e trasparente ai clic. Quando nessuno può vederlo (schermo bloccato, salvaschermo in funzione, schermo in standby, app a tutto schermo), lo sfondo si mette in pausa per risparmiare energia e riparte all’ora giusta appena torna visibile.
- **Schermata di blocco.** macOS non permette alle app di disegnare sulla schermata di blocco. Per questo TicMac include un salvaschermo, TicMac.saver, che mostra lo stesso quadrante. Se il Mac chiede la password subito dopo l’avvio del salvaschermo, quando si blocca mostra l’orologio.
- **Risparmio energetico.** Quando la modalità di basso consumo è attiva, o il Mac è molto caldo, i quadranti si animano meno e la galleria lo segnala; le opzioni scelte non cambiano.

Il salvaschermo usa le impostazioni scelte nell’app, salvate in `~/Library/Application Support/TicMac/settings.json`.

## Requisiti

macOS 14 Sonoma o successivo, su Mac con Apple silicon o Intel.

## Installazione

1. Apri `TicMac-<versione>.dmg` e trascina **TicMac** sul collegamento alla cartella Applicazioni.
2. Apri TicMac. L’app ha una firma ad-hoc, senza Developer ID né notarizzazione, quindi se l’hai scaricata macOS la blocca al primo avvio. Chiudi l’avviso, apri **Impostazioni di Sistema › Privacy e sicurezza**, fai clic su **Apri comunque** accanto al messaggio su TicMac e conferma. Serve solo la prima volta.

## Uso

TicMac vive nella barra dei menu (icona a orologio), senza icona nel Dock. Al primo avvio si apre la sua finestra, la galleria; in seguito la riapri dal menu con **Apri TicMac…**.

- **Galleria**: l’anteprima dal vivo del quadrante scelto, tutti i quadranti tra cui scegliere, in miniature ferme, e le opzioni **Formato 24 ore**, **Mostra i secondi**, **Mostra la data** e, per Retrò, **Tema**. Le modifiche valgono subito per lo sfondo e per il salvaschermo.
- **Menu**: i quadranti, **Sfondo scrivania**, **Avvia salvaschermo**, **Apri TicMac…** ed **Esci da TicMac**.
- **Usa come sfondo della scrivania** (nel menu **Sfondo scrivania**): mette l’orologio sulla scrivania di ogni schermo.
- **Usa come salvaschermo e blocco schermo**: **Installa…** copia il salvaschermo in `~/Library/Screen Savers`, apre Impostazioni di Sistema e spiega cosa scegliere (vedi sotto). Se il salvaschermo è già installato, il pulsante diventa **Apri impostazioni…** e fa lo stesso senza copiarlo di nuovo. Impostazioni di Sistema si apre su **Sfondo** da macOS 26 e su **Salvaschermo** in macOS 14 e 15.
- **Mostra subito l’orologio** (pulsante **Avvia**; nel menu, **Avvia salvaschermo**): avvia subito il salvaschermo, che mostra l’orologio se in Impostazioni di Sistema hai scelto TicMac. Il Mac si blocca all’istante solo se la password è richiesta **Immediatamente** (vedi sotto). Se il salvaschermo non è installato, TicMac propone di installarlo.
- **Apri al login**: apre TicMac a ogni login, così l’orologio torna sulla scrivania dopo un riavvio. Tieni TicMac nella cartella Applicazioni; macOS può chiedere di approvarlo in **Impostazioni di Sistema › Generali › Elementi login ed estensioni** (su macOS 14: **Elementi login**).

## L’orologio sulla schermata di blocco

Nella galleria, accanto a **Usa come salvaschermo e blocco schermo**, fai clic su **Installa…**: TicMac installa il salvaschermo, apre Impostazioni di Sistema e mostra i passaggi da seguire, che dipendono dalla versione di macOS.

**macOS 26 e successivi.** Il salvaschermo si sceglie in **Sfondo**, dove si apre Impostazioni di Sistema.

1. In **Sfondo** fai clic su **Salvaschermo…**, scegli **TicMac** e, in **Avvia salvaschermo**, scegli dopo quanto tempo.
2. In **Schermata di blocco** imposta **Richiedi una password dopo l’avvio del salvaschermo o lo spegnimento dello schermo** su **Immediatamente**.

**macOS 14 e 15.** Il salvaschermo ha un pannello a sé, **Salvaschermo**, dove si apre Impostazioni di Sistema.

1. In **Salvaschermo** scegli **TicMac**.
2. In **Schermata di blocco** scegli dopo quanto tempo si avvia il salvaschermo e imposta la richiesta della password su **Immediatamente**.

Il salvaschermo deve partire prima che lo schermo si spenga, altrimenti l’orologio non si vede. Per provare, scegli **Avvia salvaschermo** nel menu di TicMac.

Per aggiornare TicMac, esci dall’app (**Esci da TicMac** nel menu) e sostituiscila in Applicazioni con la nuova versione. Al primo avvio la nuova versione aggiorna da sola il salvaschermo installato; se Impostazioni di Sistema mostra ancora quello precedente, chiudila e riaprila.

## Disinstallazione

Disattiva **Apri al login**, scegli un altro salvaschermo in **Impostazioni di Sistema › Sfondo › Salvaschermo…** (su macOS 14 e 15: **Impostazioni di Sistema › Salvaschermo**) ed esci da TicMac. Poi elimina TicMac da Applicazioni e `~/Library/Screen Savers/TicMac.saver`. Per togliere anche impostazioni e preferenze, elimina `~/Library/Application Support/TicMac` ed esegui `defaults delete com.andreagrim96.TicMac`.

## Compilare dai sorgenti

Servono macOS 14 o successivo e i Command Line Tools di Xcode (`xcode-select --install`); Xcode non serve. La build è provata con Swift 6.3.

```bash
git clone https://github.com/Andreagrim96/TicMac.git
cd TicMac
scripts/build.sh
```

`scripts/build.sh` compila l’app universale (arm64 e x86_64) con il salvaschermo incluso, la firma e crea il DMG:

- `build/TicMac.app`: l’app, con il salvaschermo in `Contents/Resources/TicMac.saver`;
- `build/TicMac.saver`: il salvaschermo da solo;
- `dist/TicMac-<versione>.dmg`: il file da distribuire, di cui la build stampa dimensione e SHA-256.

Le opzioni sono variabili d’ambiente (`scripts/build.sh --help` le elenca):

| Variabile | Predefinito | Uso |
| --- | --- | --- |
| `VERSION` | il contenuto del file `VERSION` | versione dell’app, ad es. `1.2.0` |
| `BUILD_NUMBER` | il numero di commit git (1 senza git) | numero di build, ad es. `42` |
| `SIGN_IDENTITY` | `-` (firma ad-hoc) | identità di firma del portachiavi, ad es. un Developer ID: la build aggiunge allora hardened runtime e timestamp e firma anche il DMG |
| `ARCHS` | `arm64 x86_64` | architetture da compilare |
| `SKIP_DMG` | vuoto | con `1` si ferma all’app firmata, senza DMG |

Per esempio, `ARCHS=arm64 SKIP_DMG=1 scripts/build.sh` è una build rapida per lo sviluppo. La notarizzazione non è automatizzata.

A ogni rilascio aumenta `VERSION` (nel file) o `BUILD_NUMBER`. All’avvio TicMac reinstalla il salvaschermo solo se versione o build sono cambiate: senza un numero nuovo, chi aggiorna l’app tiene il salvaschermo vecchio. `BUILD_NUMBER` cresce da solo a ogni commit, ma due build dello stesso commit hanno lo stesso numero.

`Package.swift` serve per lavorare sul codice in Xcode o VS Code e per un rapido `swift build`; l’app da distribuire si ottiene solo con `scripts/build.sh`.

### iCloud Drive

Il progetto si compila anche da una cartella sincronizzata con iCloud Drive, come Scrivania e Documenti: `build.sh` compila, firma e crea il DMG in una cartella temporanea, poi copia il risultato in `build/` e `dist/`. iCloud aggiunge però alle copie in `build/` delle informazioni del Finder, per cui su di esse `codesign --verify --strict` fallisce. È previsto: la firma resta valida, `--strict=symlinks` passa e `smoke-test.sh` usa da solo questo controllo. Distribuisci il DMG, la cui app supera `--strict`.

## Test

```bash
scripts/smoke-test.sh [--app <TicMac.app>] [--dmg <TicMac.dmg> | --no-dmg]
```

Controlla una build e stampa una riga PASS/FAIL per controllo, con codice di uscita 1 se qualcosa non va:

- a) app e salvaschermo contengono arm64 e x86_64;
- b) la firma è valida;
- c) il salvaschermo ha le miniature giuste, si carica, disegna e si ferma, a schermo intero e in anteprima;
- d) tutti i quadranti si disegnano, con le immagini di `dev-snapshots.sh`;
- e) lo sfondo mette una finestra per schermo al livello della scrivania (l’orologio compare per circa 3 secondi);
- f) il DMG è valido e contiene proprio l’app controllata e il collegamento ad Applicazioni;
- g) nulla è cambiato nella Libreria dell’utente.

Per impostazione predefinita controlla `build/TicMac.app` e `dist/TicMac-<versione>.dmg`; `--help` spiega le opzioni. Dopo `SKIP_DMG=1 scripts/build.sh` usa `--no-dmg`, perché `dist/` contiene ancora il DMG di una build precedente. Esegui il test in una sessione utente con lo schermo acceso e con TicMac chiuso; le parti x86_64 girano solo se Rosetta è installata.

```bash
scripts/dev-snapshots.sh [--face airport|station|retro|all] [--app <TicMac.app>] [--out <cartella>]
```

Disegna i quadranti in PNG da rivedere, in `build/snapshots/` (che viene sostituita) o nella cartella nuova o vuota indicata con `--out`. Le immagini hanno date e ore fisse (sabato 19 dicembre 2026), quindi si possono confrontare tra una modifica e l’altra. Coprono diversi schermi, dal portatile (1440×900 e 1470×956 con notch) all’ultrawide 3440×1440, oltre al formato verticale e alla miniatura, con le varianti 12 ore, secondi, senza data e tema chiaro. Le altre opzioni passano a `TicMac --snapshot`, ad es. `--scale 2`. Serve un’app già compilata, ad es. con `SKIP_DMG=1 scripts/build.sh`.

## Struttura del progetto

```
TicMac/
├── Package.swift     pacchetto SwiftPM, per l’editor e per «swift build»
├── VERSION           versione dell’app
├── Resources/        Info.plist dell’app e del salvaschermo, icona dell’app
├── Sources/
│   ├── Core/         modulo TicMacCore, usato da app e salvaschermo
│   │   ├── ClockSettings.swift      elenco dei quadranti, impostazioni e file condiviso
│   │   ├── ClockText.swift          testi di ora e data in italiano
│   │   ├── ClockFaceView.swift      vista che disegna il quadrante scelto e lo aggiorna
│   │   ├── ClockFaceHostView.swift  vista AppKit del quadrante, per lo sfondo e il salvaschermo
│   │   ├── EnergySaving.swift       risparmio energetico automatico (basso consumo, Mac molto caldo)
│   │   ├── Engine/                  motore delle palette
│   │   └── Faces/                   un quadrante per cartella: Airport, Station, Retro
│   ├── App/          TicMac.app: barra dei menu, galleria, sfondo, salvaschermo, riga di comando
│   └── Saver/        TicMac.saver: la vista del salvaschermo
└── scripts/          build.sh, smoke-test.sh, dev-snapshots.sh e i loro programmi di supporto
```

`scripts/make-icon.swift` disegna l’icona: `build.sh` la rigenera solo se manca `Resources/AppIcon.icns`. Per ridisegnarla, elimina `Resources/AppIcon.icns` ed esegui `scripts/build.sh`.

### Aggiungere un quadrante

1. Crea `Sources/Core/Faces/<Nome>/` con una vista `struct <Nome>Face: View` che abbia `let date: Date`, `let settings: ClockSettings` e `static func updateInterval(for: ClockSettings) -> TimeInterval` (1 se cambia ogni secondo, altrimenti 60). I quadranti restano interni a TicMacCore.
2. Aggiungi il caso a `ClockFaceID` in `ClockSettings.swift`, con nome, sottotitolo e simbolo, e ai tre `switch` di `ClockFaceView.swift` (per `ClockFacePart.layers(of:)` di solito basta `[.whole]`).
3. Il resto si adegua da solo: galleria, menu, `TicMac --snapshot --face <id>`, `dev-snapshots.sh` e `build.sh`, che compila tutti i file di `Sources/Core`.

Un quadrante deve riempire qualsiasi formato, dalla miniatura al monitor ultrawide e allo schermo verticale, con l’ora al centro e nulla nel 5% superiore (barra dei menu e notch). Dipende solo da data e impostazioni e rispetta `ticMacAnimationsEnabled` (spento nelle immagini e mentre lo sfondo è in pausa: quando si spegne, un’animazione in corso deve fermarsi subito sul suo stato finale), `ticMacIsThumbnail` (disegno semplificato) e `ticMacEnergySaving` (acceso con la modalità di basso consumo o con il Mac molto caldo: al massimo un flip breve per elemento che cambia, niente animazione d’apertura né animazioni decorative e, senza secondi, un solo aggiornamento al minuto; nelle immagini è sempre spento). Per vedere il risparmio energetico non cambiare le impostazioni del Mac: in un programma di prova imposta `EnergySaving.shared.simulatedState = true`. Resta acceso giorno e notte, quindi niente animazioni continue: si anima solo quando cambia l’ora. Deve funzionare anche dentro il salvaschermo: niente finestre AppKit, file o rete. Niente marchi o nomi di aziende reali. Controlla il risultato con `SKIP_DMG=1 scripts/build.sh && scripts/dev-snapshots.sh --face <id>`.

## Sicurezza

Non inserire nel repository password, credenziali, token o chiavi private, nemmeno in commit poi cancellati: restano nella cronologia di git. Se un segreto finisce per errore in un commit, va considerato compromesso e rigenerato.

I certificati di firma restano nel portachiavi: `SIGN_IDENTITY` ne indica solo il nome. Anche le credenziali per la notarizzazione non vanno mai scritte nel codice, negli script o in questo README.
