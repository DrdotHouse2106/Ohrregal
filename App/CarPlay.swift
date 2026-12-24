import CarPlay
import Observation
import Kern

/// CarPlay: Tabs Start, Musik, Hörbücher und Radio. Gespielt wird über denselben Player wie auf dem iPhone,
/// „Läuft gerade“ zeigt CarPlay selbst an (über Sperrbildschirm-Infos und Fernbedienung).
final class CarPlayDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var steuerung: CPInterfaceController?

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        steuerung = interfaceController
        Task { @MainActor in Protokoll.geteilt.geraet = "CarPlay" }
        Task { @MainActor in await aufbauen() }
        Task { @MainActor in knoepfeBeobachten() }
    }

    // MARK: Knöpfe auf „Läuft gerade“

    /// Hält die Knöpfe passend zum laufenden Titel (Herz gefüllt oder leer, Musik oder Hörbuch).
    @MainActor private func knoepfeBeobachten() {
        withObservationTracking {
            knoepfeSetzen()
        } onChange: { [weak self] in
            Task { @MainActor in self?.knoepfeBeobachten() }
        }
    }

    /// Schlafmarken: nach einer Timer-Nacht auch im Auto fragen, wo es weitergehen soll.
    private var gefragt: String?

    @MainActor private func schlafFrageZeigen(_ n: SchlafNacht) {
        guard gefragt != n.hoerbuch + "\(n.abgeschaltetUm?.timeIntervalSince1970 ?? 0)", let steuerung else { return }
        gefragt = n.hoerbuch + "\(n.abgeschaltetUm?.timeIntervalSince1970 ?? 0)"
        let player = geteilterPlayer
        var aktionen = [CPAlertAction(title: "Ab Timer gestellt", style: .default) { [weak self] _ in
            player.schlafFrageBeantworten(n.gestellt); self?.steuerung?.dismissTemplate(animated: true, completion: nil)
        }]
        if let ab = n.abgeschaltet {
            aktionen.append(CPAlertAction(title: "5 Min. vor dem Abschalten", style: .default) { [weak self] _ in
                player.schlafFrageBeantworten(max(ab - 300, 0)); self?.steuerung?.dismissTemplate(animated: true, completion: nil)
            })
        }
        aktionen.append(CPAlertAction(title: "Weiter wie zuletzt", style: .cancel) { [weak self] _ in
            player.schlafFrageBeantworten(nil); self?.steuerung?.dismissTemplate(animated: true, completion: nil)
        })
        let frage = CPAlertTemplate(titleVariants: ["Gestern eingeschlafen – wo weiterhören?", "Wo weiterhören?"],
                                    actions: Array(aktionen.prefix(Int(CPAlertTemplate.maximumActionCount))))
        steuerung.presentTemplate(frage, animated: true, completion: nil)
    }

    /// Fehler beim Starten oder Abspielen auch im Auto zeigen.
    private var gezeigterFehler: String?

    @MainActor private func fehlerZeigen(_ text: String) {
        guard gezeigterFehler != text, let steuerung, steuerung.presentedTemplate == nil else { return }
        gezeigterFehler = text
        let ok = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            geteilterPlayer.fehler = nil
            self?.steuerung?.dismissTemplate(animated: true, completion: nil)
        }
        steuerung.presentTemplate(CPAlertTemplate(titleVariants: [text, "Wiedergabe fehlgeschlagen"], actions: [ok]), animated: true, completion: nil)
    }

    /// Nach dem Ende eines Hörbuchs den nächsten Teil der Reihe anbieten.
    private var angeboten: String?

    @MainActor private func naechstenTeilZeigen(_ h: Hoerbuch) {
        guard angeboten != h.id, let steuerung, steuerung.presentedTemplate == nil else { return }
        angeboten = h.id
        let ja = CPAlertAction(title: "Weiterhören", style: .default) { [weak self] _ in
            self?.steuerung?.dismissTemplate(animated: true, completion: nil)
            Task { @MainActor in await geteilterPlayer.spiele(hoerbuch: h) }
        }
        let nein = CPAlertAction(title: "Später", style: .cancel) { [weak self] _ in
            geteilterPlayer.naechstenTeilVerwerfen()
            self?.steuerung?.dismissTemplate(animated: true, completion: nil)
        }
        steuerung.presentTemplate(CPAlertTemplate(titleVariants: ["Nächster Teil: \(h.titel)", "Nächster Teil der Reihe"], actions: [ja, nein]),
                                  animated: true, completion: nil)
    }

    @MainActor private func knoepfeSetzen() {
        let player = geteilterPlayer
        if let n = player.schlafFrage { schlafFrageZeigen(n) }
        if let n = player.naechsterTeil { naechstenTeilZeigen(n) }
        if let fehler = player.fehler { fehlerZeigen(fehler) } else { gezeigterFehler = nil }
        // Hörbuch und Podcast: Tempo-Knopf. CarPlay zeigt darauf das Tempo aus den Now-Playing-Infos (gewähltes Tempo).
        if player.istHoerbuch {
            let tempo = CPNowPlayingPlaybackRateButton { _ in
                Task { @MainActor in
                    let stufen: [Float] = [0.75, 1, 1.25, 1.5, 2]
                    let i = stufen.firstIndex(of: player.tempo) ?? 0
                    player.tempo = stufen[(i + 1) % stufen.count]
                }
            }
            CPNowPlayingTemplate.shared.updateNowPlayingButtons([tempo])
            return
        }
        guard let titel = player.aktuell, let client = geteilteSitzung.client else {
            CPNowPlayingTemplate.shared.updateNowPlayingButtons([])
            return
        }
        let gefaellt = Favoriten.geteilt.ist(titel)
        let herz = CPNowPlayingImageButton(image: UIImage(systemName: gefaellt ? "heart.fill" : "heart") ?? UIImage()) { _ in
            Task { @MainActor in Favoriten.geteilt.umschalten(titel, client) }
        }
        let nein = CPNowPlayingImageButton(image: UIImage(systemName: "hand.thumbsdown") ?? UIImage()) { _ in
            Task { @MainActor in
                Hoerverlauf.geteilt.ablehnen(titel)
                Protokoll.geteilt.merke("abgelehnt", titel: titel, position: player.zeit)
                player.weiter()
            }
        }
        let inMediathek = Mediathek.geteilt.enthaelt(titel)
        let mediathek = CPNowPlayingImageButton(image: UIImage(systemName: inMediathek ? "checkmark.circle" : "plus.circle") ?? UIImage()) { _ in
            Task { @MainActor in
                if inMediathek { await Mediathek.geteilt.entfernen([titel], client) } else { await Mediathek.geteilt.hinzufuegen([titel], client) }
            }
        }
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([herz, nein, mediathek])
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        steuerung = nil
        Task { @MainActor in Protokoll.geteilt.geraet = "iPhone" }
    }

    // MARK: Aufbau

    @MainActor private func aufbauen() async {
        let start = CPListTemplate(title: "Start", sections: [])
        start.tabImage = UIImage(systemName: "house.fill")
        let musik = CPListTemplate(title: "Musik", sections: [])
        musik.tabImage = UIImage(systemName: "music.note")
        let buecher = CPListTemplate(title: "Hörbücher", sections: [])
        buecher.tabImage = UIImage(systemName: "books.vertical.fill")

        let radio = CPListTemplate(title: "Radio", sections: [])
        radio.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")

        var tabs = [start, musik]
        if geteilteSitzung.hoerbuchClient != nil { tabs.append(buecher) }
        tabs.append(radio)
        steuerung?.setRootTemplate(CPTabBarTemplate(templates: tabs), animated: false, completion: nil)

        guard let client = geteilteSitzung.client else {
            start.updateSections([CPListSection(items: [CPListItem(text: "Bitte zuerst auf dem iPhone anmelden", detailText: nil)])])
            return
        }
        // Jeder Tab für sich und sofort mit „Lädt …“: Hängt eine Anfrage (Mobilnetz im Auto), bleiben die anderen nicht leer.
        let laedt = [CPListSection(items: [CPListItem(text: "Lädt …", detailText: nil)])]
        start.updateSections(laedt); radio.updateSections(laedt); buecher.updateSections(laedt)
        fuelleMusik(musik, client)
        Task { @MainActor in await fuelleRadio(radio, client) }
        if let abs = geteilteSitzung.hoerbuchClient { Task { @MainActor in await fuelleHoerbuecher(buecher, abs) } }
        Task { @MainActor in await fuelleStart(start, client) }
    }

    /// Start wie bei Apple Music: Zeilen mit großen Covern zum Seitwärtswischen.
    /// Antippen eines Covers spielt ab, Antippen der Überschrift öffnet die ganze Liste.
    @MainActor private func fuelleStart(_ liste: CPListTemplate, _ client: NavidromeClient) async {
        let mixe = StartVorrat.laden()?.mixe ?? []
        let spiel = abspielen("Spiel etwas für mich", nil, bild: nil) {
            var titel = mixe.first?.titel.shuffled() ?? []
            if titel.isEmpty { titel = (try? await client.zufaelligeTitel()) ?? [] }
            geteilterPlayer.spiele(titel, quelle: "CarPlay: Spiel etwas für mich")
        }
        spiel.setImage(UIImage(systemName: "sparkles"))
        // Alle neuen Folgen der Lieblings-Podcasts nacheinander (neueste zuerst).
        var oben: [CPListItem] = [spiel]
        if let abs = geteilteSitzung.hoerbuchClient {
            let folgen = abspielen("Neue Folgen meiner Podcasts", nil, bild: nil) {
                await geteilterPlayer.spieleFolgen(await NeueFolgen.liste(abs))
            }
            folgen.setImage(UIImage(systemName: "dot.radiowaves.up.forward"))
            oben.append(folgen)
        }

        // Zeilen erscheinen nach und nach, „Spiel etwas für mich“ sofort.
        var zeilen: [CPListImageRowItem] = [] {
            didSet { liste.updateSections([CPListSection(items: oben), CPListSection(items: zeilen)]) }
        }
        liste.updateSections([CPListSection(items: oben)])
        if !mixe.isEmpty {
            zeilen.append(await bildzeile("Für dich", mixe.map { m -> Bildeintrag in
                (client.coverURL(m.cover.first, groesse: 300), { geteilterPlayer.spiele(m.titel, quelle: "CarPlay: Mix: \(m.name)") })
            }))
        }
        if let abs = geteilteSitzung.hoerbuchClient {
            let hoerbuecher = (try? await abs.angefangen()) ?? []
            if !hoerbuecher.isEmpty {
                zeilen.append(await bildzeile("Hörbücher weiterhören", hoerbuecher.map { h -> Bildeintrag in
                    (abs.coverURL(h.id), { await geteilterPlayer.spiele(hoerbuch: h) })
                }))
            }
        }
        async let zuletzt = client.alben("recent", anzahl: 12)
        async let neu = client.alben("newest", anzahl: 12)
        async let haeufig = client.alben("frequent", anzahl: 12)
        for (titel, alben) in [("Zuletzt gespielt", (try? await zuletzt) ?? []), ("Kürzlich hinzugefügt", (try? await neu) ?? []),
                               ("Am häufigsten gespielt", (try? await haeufig) ?? [])] where !alben.isEmpty {
            zeilen.append(await bildzeile(titel, alben.map { a -> Bildeintrag in
                (client.coverURL(a.coverArt, groesse: 300), {
                    geteilterPlayer.spiele((try? await client.album(a.id))?.song ?? [], quelle: "CarPlay: \(titel)")
                })
            }, liste: alben.map { albumEintrag($0, client) }))
        }
        // Nichts gekommen: vermutlich kein Netz. Antippen lädt neu.
        let hinweis = zeilen.isEmpty ? [neuLaden { [weak self] in await self?.fuelleStart(liste, client) }] : []
        liste.updateSections([CPListSection(items: oben + hinweis), CPListSection(items: zeilen)])
    }

    /// Zeile mit Covern; die Bilder werden geladen, bevor die Zeile erscheint.
    typealias Bildeintrag = (URL?, @MainActor () async -> Void)

    @MainActor private func bildzeile(_ titel: String, _ eintraege: [Bildeintrag],
                                      liste: [CPListItem]? = nil) async -> CPListImageRowItem {
        let teil = Array(eintraege.prefix(Int(CPMaximumNumberOfGridImages)))
        var bilder = Array(repeating: UIImage(systemName: "music.note") ?? UIImage(), count: teil.count)
        await withTaskGroup(of: (Int, UIImage?).self) { gruppe in
            for (i, e) in teil.enumerated() {
                gruppe.addTask {
                    // Höchstens 8 s je Cover; dann bleibt das Platzhalterbild.
                    guard let url = e.0, let daten = await Bildlader.geteilt.daten(url) else { return (i, nil) }
                    return (i, UIImage(data: daten))
                }
            }
            for await (i, bild) in gruppe { if let bild { bilder[i] = bild } }
        }
        let zeile = CPListImageRowItem(text: titel, images: bilder)
        zeile.listImageRowHandler = { [weak self] _, index, fertig in
            Task { @MainActor in
                if teil.indices.contains(index) { await teil[index].1() }
                self?.zeigeWiedergabe()
                fertig()
            }
        }
        zeile.handler = { [weak self] _, fertig in
            Task { @MainActor in
                if let liste {
                    let vorlage = CPListTemplate(title: titel, sections: [CPListSection(items: Array(liste.prefix(CPListTemplate.maximumItemCount)))])
                    self?.steuerung?.pushTemplate(vorlage, animated: true, completion: nil)
                }
                fertig()
            }
        }
        return zeile
    }

    @MainActor private func fuelleRadio(_ liste: CPListTemplate, _ client: NavidromeClient) async {
        let eigene = ((try? await client.playlists()) ?? []).filter(\.istRadio).map { r in
            abspielen(r.name, "Aus deiner Musik", bild: client.coverURL(r.coverArt, groesse: 200)) { await geteilterPlayer.spieleRadio(r, quelle: "CarPlay: Radio") }
        }
        // Mit eigenem Dienst kommen die Sender samt Logo vom Dienst (sie liegen in Navidrome).
        var sender = MeineSender.geteilt.liste
        if geteilteSitzung.dienstDa, let dienst = geteilteSitzung.musikwunsch, let antwort = try? await dienst.sender(), antwort.eingerichtet {
            sender += antwort.liste.map(\.sender)
        } else if let vomServer = try? await client.sender() {
            sender += vomServer
        } else if sender.isEmpty, eigene.isEmpty {
            liste.updateSections([CPListSection(items: [neuLaden { [weak self] in await self?.fuelleRadio(liste, client) }])])
            return
        }
        let eintraege: [CPListItem] = eigene + sender.map { s -> CPListItem in
            let e = abspielen(s.name, nil, bild: s.bild.flatMap(URL.init(string:))) { geteilterPlayer.spiele(sender: s) }
            if s.bild == nil { e.setImage(UIImage(systemName: "dot.radiowaves.left.and.right")) }
            return e
        }
        liste.updateSections([CPListSection(items: eintraege.isEmpty
            ? [CPListItem(text: "Keine Sender", detailText: "Sender im iPhone unter Musik → Radio suchen und merken.")] : eintraege)])
    }

    @MainActor private func fuelleMusik(_ liste: CPListTemplate, _ client: NavidromeClient) {
        liste.updateSections([CPListSection(items: [
            // Liegt auf dem iPhone und spielt auch ohne Netz.
            ordner("Geladen", symbol: "arrow.down.circle") { [self] in
                let titel = Offline.geteilt.titel
                return titel.enumerated().map { i, t in
                    abspielen(t.title, t.artist, bild: client.coverURL(t.coverArt, groesse: 200)) { geteilterPlayer.spiele(titel, ab: i, quelle: "CarPlay: Geladen") }
                }
            },
            ordner("Playlists", symbol: "music.note.list") { [self] in
                ((try? await client.playlists()) ?? []).map { p in
                    abspielen(p.name, "\(p.songCount ?? 0) Titel", bild: client.coverURL(p.coverArt, groesse: 200)) {
                        geteilterPlayer.spiele((try? await client.playlist(p.id))?.entry ?? [], quelle: "CarPlay: Playlist")
                    }
                }
            },
            ordner("Gefällt mir", symbol: "heart.fill") { [self] in
                let titel = (try? await client.favoriten())?.song ?? []
                return titel.enumerated().map { i, t in
                    abspielen(t.title, t.artist, bild: client.coverURL(t.coverArt, groesse: 200)) { geteilterPlayer.spiele(titel, ab: i) }
                }
            },
            ordner("Kürzlich hinzugefügt", symbol: "clock") { [self] in
                ((try? await client.alben("newest", anzahl: 24)) ?? []).map { albumEintrag($0, client) }
            },
            ordner("Zufällige Alben", symbol: "shuffle") { [self] in
                ((try? await client.alben("random", anzahl: 24)) ?? []).map { albumEintrag($0, client) }
            },
        ])])
    }

    @MainActor private func fuelleHoerbuecher(_ liste: CPListTemplate, _ abs: AudiobookshelfClient) async {
        // Geladenes zuerst und sofort: Es spielt auch ohne Netz.
        let offline = Offline.geteilt
        let geladen = offline.hoerbuecher.filter { offline.hoerbuch($0.id) != nil }.map { h in
            abspielen(h.titel, h.autor, bild: h.podcast == nil ? abs.coverURL(h.id, breite: 200) : nil) { await geteilterPlayer.spiele(geladenes: h) }
        }
        var bereiche = [CPListSection(items: geladen, header: "Geladen", sectionIndexTitle: nil)]
        liste.updateSections(bereiche.filter { !$0.items.isEmpty })
        guard let bibliotheken = try? await abs.bibliotheken() else {
            bereiche.append(CPListSection(items: [neuLaden { [weak self] in await self?.fuelleHoerbuecher(liste, abs) }]))
            liste.updateSections(bereiche.filter { !$0.items.isEmpty })
            return
        }
        let angefangen = ((try? await abs.angefangen()) ?? []).map { h in
            abspielen(h.titel, h.autor, bild: abs.coverURL(h.id, breite: 200)) { await geteilterPlayer.spiele(hoerbuch: h) }
        }
        bereiche.append(CPListSection(items: angefangen, header: "Weiterhören", sectionIndexTitle: nil))
        bereiche.append(CPListSection(items: bibliotheken.map { b in
            ordner(b.name, symbol: "books.vertical") { [self] in
                // Seitenweise, bis alles da ist oder CarPlay nicht mehr anzeigt.
                var alle: [Hoerbuch] = []
                var seite = 0
                while alle.count < CPListTemplate.maximumItemCount, let teil = try? await abs.hoerbuecher(in: b.id, seite: seite), !teil.isEmpty {
                    alle += teil
                    seite += 1
                    if teil.count < 60 { break }
                }
                return alle.map { h in
                    abspielen(h.titel, h.autor, bild: abs.coverURL(h.id, breite: 200)) { await geteilterPlayer.spiele(hoerbuch: h) }
                }
            }
        }, header: "Bibliotheken", sectionIndexTitle: nil))
        liste.updateSections(bereiche.filter { !$0.items.isEmpty })
    }

    // MARK: Bausteine

    @MainActor private func albumEintrag(_ album: Album, _ client: NavidromeClient) -> CPListItem {
        abspielen(album.name, album.artist, bild: client.coverURL(album.coverArt, groesse: 200)) {
            geteilterPlayer.spiele((try? await client.album(album.id))?.song ?? [], quelle: "CarPlay: Album")
        }
    }

    /// Eintrag, der beim Antippen abspielt und „Läuft gerade“ öffnet.
    @MainActor private func abspielen(_ text: String, _ detail: String?, bild: URL?, aktion: @escaping @MainActor () async -> Void) -> CPListItem {
        let eintrag = CPListItem(text: text, detailText: detail)
        eintrag.handler = { [weak self] _, fertig in
            Task { @MainActor in
                await aktion()
                self?.zeigeWiedergabe()
                fertig()
            }
        }
        if let bild {
            // Über den Bildlader: höchstens vier Abrufe gleichzeitig, sonst bremst Navidrome bei langen Listen.
            Task { @MainActor in
                guard let daten = await Bildlader.geteilt.daten(bild), let b = UIImage(data: daten) else { return }
                eintrag.setImage(b)
            }
        }
        return eintrag
    }

    /// Eintrag, wenn der Server nicht antwortet: Antippen lädt die Liste neu.
    @MainActor private func neuLaden(_ aktion: @escaping @MainActor () async -> Void) -> CPListItem {
        let eintrag = CPListItem(text: "Keine Verbindung zum Server", detailText: "Antippen zum Neuladen")
        eintrag.handler = { _, fertig in
            Task { @MainActor in
                await aktion()
                fertig()
            }
        }
        return eintrag
    }

    /// Eintrag, der eine weitere Liste öffnet.
    @MainActor private func ordner(_ text: String, symbol: String, inhalt: @escaping @MainActor () async -> [CPListItem]) -> CPListItem {
        let eintrag = CPListItem(text: text, detailText: nil, image: UIImage(systemName: symbol), accessoryImage: nil, accessoryType: .disclosureIndicator)
        eintrag.handler = { [weak self] _, fertig in
            Task { @MainActor in
                var eintraege = Array(await inhalt().prefix(CPListTemplate.maximumItemCount))
                if eintraege.isEmpty { eintraege = [CPListItem(text: "Nichts gefunden", detailText: "Leer, oder der Server ist gerade nicht erreichbar.")] }
                let liste = CPListTemplate(title: text, sections: [CPListSection(items: eintraege)])
                self?.steuerung?.pushTemplate(liste, animated: true, completion: nil)
                fertig()
            }
        }
        return eintrag
    }

    @MainActor private func zeigeWiedergabe() {
        guard let steuerung, steuerung.topTemplate !== CPNowPlayingTemplate.shared else { return }
        steuerung.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }
}
