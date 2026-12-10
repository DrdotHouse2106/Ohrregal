import AVFoundation
import Kern
import SwiftUI

struct HoerbuecherView: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var angefangen: [Hoerbuch] = []
    @State private var bibliotheken: [Bibliothek] = []
    @State private var neu: [Hoerbuch] = []
    @State private var podcasts: [Hoerbuch] = []
    @State private var neueFolgen: [Folge] = []
    @State private var podcastAbos = false
    @State private var entdecken: [BuchTreffer] = []
    @State private var entdeckenFehler: String?
    /// Deutscher Name → Bibliothek und alle Originalnamen, die darin zusammengefasst sind.
    @State private var genres: [(Bibliothek, String, [String])] = []
    @State private var fehler: String?

    var body: some View {
        Group {
            if let abs = sitzung.hoerbuchClient {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        if !angefangen.isEmpty {
                            HoerbuchReihe(titel: "Weiterhören", hoerbuecher: angefangen) { h in
                                angefangen.removeAll { $0.id == h.id }
                                Protokoll.geteilt.merke("hoerbuch_abgebrochen", art: "hoerbuch", id: h.id, name: h.titel, urheber: h.autor)
                                Task { try? await abs.ausWeiterhoerenEntfernen(h.id) }
                            }
                        }
                        if !neueFolgen.isEmpty { NeueFolgenReihe(folgen: neueFolgen) }
                        if !podcasts.isEmpty { PodcastReihe(podcasts: podcasts) }
                        if !sitzung.dienstDa {
                            EmptyView()
                        } else if let entdeckenFehler {
                            Label("Entdecken: \(entdeckenFehler)", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(Farben.textGedaempft).padding(.horizontal)
                        } else if !entdecken.isEmpty {
                            EntdeckenReihe(treffer: entdecken)
                        }
                        if !neu.isEmpty {
                            HoerbuchReihe(titel: "Kürzlich hinzugefügt", hoerbuecher: neu)
                        }
                        if !genres.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Genres").font(.title2.bold()).padding(.horizontal)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHGrid(rows: [GridItem(.fixed(40)), GridItem(.fixed(40))], spacing: 10) {
                                        ForEach(genres, id: \.1) { b, g, originale in
                                            NavigationLink(value: Ziel.genre(b, g, originale)) {
                                                Text(g).font(.subheadline)
                                                    .padding(.horizontal, 14).frame(height: 36)
                                                    .background(Farben.flaeche, in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }
                        VStack(spacing: 0) {
                            ForEach(bibliotheken) { b in
                                NavigationLink(value: Ziel.bibliothek(b)) {
                                    Zeile(text: b.name, symbol: "books.vertical")
                                }
                            }
                            NavigationLink(value: Ziel.geladen) {
                                Zeile(text: "Geladen", symbol: "arrow.down.circle")
                            }
                            if sitzung.dienstDa {
                                NavigationLink(value: Ziel.stoebern) {
                                    Zeile(text: "Stöbern", symbol: "square.grid.2x2")
                                }
                                NavigationLink(value: Ziel.wuensche) {
                                    Zeile(text: "Hörbuch wünschen", symbol: "sparkles")
                                }
                                if podcastAbos {
                                    NavigationLink(value: Ziel.podcastSuche) {
                                        Zeile(text: "Podcast suchen", symbol: "magnifyingglass")
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical)
                }
                .refreshable { await laden(abs, neu: true) }
                .task {
                    // Nach dem Markieren als gehört passen sich die Vorschläge sofort an.
                    // Auch nachladen, wenn „Entdecken“ beim letzten Mal nicht fertig wurde.
                    if bibliotheken.isEmpty || Gehoert.geteilt.geaendert || (sitzung.dienstDa && entdecken.isEmpty) {
                        let neu = Gehoert.geteilt.geaendert
                        Gehoert.geteilt.geaendert = false
                        // Eigene Aufgabe: Baut SwiftUI die Seite neu auf, bricht das Laden nicht ab.
                        await Task { await laden(abs, neu: neu) }.value
                    }
                }
                .overlay {
                    if let fehler, bibliotheken.isEmpty {
                        ContentUnavailableView("Audiobookshelf nicht erreichbar", systemImage: "wifi.exclamationmark", description: Text(fehler))
                    }
                }
            } else {
                ContentUnavailableView("Keine Hörbücher eingerichtet", systemImage: "books.vertical",
                                       description: Text("Trag Audiobookshelf unter Start → Profil → Zugänge ein."))
            }
        }
        .background(Farben.hintergrund)
        .navigationTitle("Hörbücher")
    }

    private func laden(_ abs: AudiobookshelfClient, neu nachladen: Bool = false) async {
        do {
            // Erst die Bibliotheken (damit steht auch die Anmeldung); was nicht voneinander abhängt, lädt danach nebeneinander.
            let liste = try await abs.bibliotheken()
            bibliotheken = liste
            async let begonnen = abs.angefangen()
            async let gehoert: Void = Gehoert.geteilt.laden(abs)
            async let inhalt = neuUndGenres(abs, liste)
            async let sendungen = podcastsLaden(abs)
            async let folgen = abs.neueFolgen()
            angefangen = try await begonnen
            await gehoert
            let (neuAlle, genresAlle) = await inhalt
            neu = Array(neuAlle.prefix(20))
            podcasts = await sendungen
            neueFolgen = (try? await folgen) ?? []
            if sitzung.dienstDa { await PodcastFavoriten.geteilt.laden(abs) }
            if sitzung.dienstDa { podcastAbos = (try? await abs.podcastAbos())?.eingerichtet ?? false }
            if !podcasts.isEmpty { Task { await Offline.geteilt.podcastsAbgleichen(abs) } }
            do {
                if sitzung.dienstDa { entdecken = try await abs.entdecken(neu: nachladen) }
                entdeckenFehler = nil
            } catch let e as URLError where e.code == .cancelled {
                // Seite verlassen, während geladen wurde: kein Fehler, beim nächsten Mal geht es weiter.
            } catch is CancellationError {
            } catch {
                entdeckenFehler = error.deutsch
            }
            genres = genresAlle.sorted { $0.1.localizedCompare($1.1) == .orderedAscending }
            fehler = nil
        } catch {
            fehler = error.deutsch
        }
    }

    /// Neu und Genres aus allen Hörbuch-Bibliotheken.
    private func neuUndGenres(_ abs: AudiobookshelfClient, _ bibliotheken: [Bibliothek]) async -> ([Hoerbuch], [(Bibliothek, String, [String])]) {
        var neuAlle: [Hoerbuch] = []
        var genresAlle: [(Bibliothek, String, [String])] = []
        for b in bibliotheken {
            async let neue = abs.hoerbuecher(in: b.id, seite: 0, anzahl: 20, neuesteZuerst: true)
            async let originale = abs.genres(in: b.id)
            neuAlle += (try? await neue) ?? []
            for original in (try? await originale) ?? [] {
                guard let name = Genres.deutsch(original) else { continue }
                if let i = genresAlle.firstIndex(where: { $0.1 == name }) {
                    if genresAlle[i].0 == b { genresAlle[i].2.append(original) }
                } else {
                    genresAlle.append((b, name, [original]))
                }
            }
        }
        return (neuAlle, genresAlle)
    }

    private func podcastsLaden(_ abs: AudiobookshelfClient) async -> [Hoerbuch] {
        var alle: [Hoerbuch] = []
        for b in (try? await abs.bibliotheken(typ: "podcast")) ?? [] {
            alle += (try? await abs.hoerbuecher(in: b.id, seite: 0, anzahl: 100)) ?? []
        }
        return alle
    }
}

/// Vorschläge von Audible; Antippen öffnet die Detailseite zum Wünschen.
struct EntdeckenReihe: View {
    let treffer: [BuchTreffer]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Entdecken").font(.title2.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(treffer) { t in
                        NavigationLink(value: t) {
                            VStack(alignment: .leading, spacing: 4) {
                                Cover(url: t.cover.flatMap(URL.init(string:)), groesse: 160)
                                Text(t.title ?? "").font(.subheadline).lineLimit(1)
                                Text(t.grund ?? t.author ?? "").font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(2)
                            }
                            .frame(width: 160, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

private struct Zeile: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack {
            Label(text, systemImage: symbol)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Farben.textGedaempft)
        }
        .padding()
        .contentShape(Rectangle())
    }
}

struct HoerbuchKarte: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(Player.self) private var player
    let hoerbuch: Hoerbuch
    var groesse: CGFloat = 160

    var body: some View {
        let stand = Gehoert.geteilt.fortschritt(hoerbuch.id, player)
        VStack(alignment: .leading, spacing: 4) {
            Cover(url: sitzung.hoerbuchClient?.coverURL(hoerbuch.id, stand: hoerbuch.updatedAt), groesse: groesse)
                .overlay(alignment: .bottom) {
                    if let stand { Fortschrittsbalken(anteil: stand.anteil).padding(6) }
                }
                .overlay(alignment: .topTrailing) {
                    if Gehoert.geteilt.ids.contains(hoerbuch.id) {
                        Image(systemName: "checkmark.circle.fill").font(.title3)
                            .foregroundStyle(.white, Farben.blau).padding(6)
                    }
                }
            Text(hoerbuch.titel).font(.subheadline).lineLimit(1)
            // Angefangen: Restzeit vor dem Autor, in derselben Zeile (gleiche Höhe aller Karten).
            Text([stand.map { restText($0.rest, tempo: player.tempo) }, hoerbuch.autor].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
        }
        .frame(width: groesse, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(Gehoert.geteilt.ids.contains(hoerbuch.id) ? "gehört" : stand.map { "\(Int(($0.anteil * 100).rounded())) Prozent gehört" } ?? "")
    }
}

struct HoerbuchReihe: View {
    let titel: String
    let hoerbuecher: [Hoerbuch]
    /// Wenn gesetzt, bietet langes Drücken „Aus Weiterhören entfernen“ an.
    var entfernen: ((Hoerbuch) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titel).font(.title2.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(hoerbuecher) { h in
                        NavigationLink(value: h) { HoerbuchKarte(hoerbuch: h) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                GehoertKnopf(hoerbuch: h)
                                if let entfernen {
                                    Button("Aus „Weiterhören“ entfernen", systemImage: "eye.slash") { entfernen(h) }
                                }
                            }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

struct BibliothekView: View {
    @Environment(Sitzung.self) private var sitzung
    let bibliothek: Bibliothek
    /// Anzeigename und die Originalnamen in Audiobookshelf (mehrere, wenn zusammengefasst).
    var genre: String?
    var genres: [String] = []
    @State private var hoerbuecher: [Hoerbuch] = []
    @State private var ende = false
    @State private var text = ""
    @State private var treffer: [Hoerbuch]?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 18) {
                ForEach(treffer ?? hoerbuecher) { h in
                    NavigationLink(value: h) { HoerbuchKarte(hoerbuch: h) }
                        .buttonStyle(.plain)
                        .contextMenu { GehoertKnopf(hoerbuch: h) }
                        .onAppear { if treffer == nil, h.id == hoerbuecher.last?.id { Task { await nachladen() } } }
                }
            }
            .padding()
        }
        .background(Farben.hintergrund)
        .navigationTitle(genre ?? bibliothek.name)
        .safeAreaInset(edge: .top) { Suchfeld(prompt: "Titel, Autor, Sprecher", text: $text) }
        .task(id: text) {
            guard text.count >= 2, let abs = sitzung.hoerbuchClient else { treffer = nil; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            treffer = try? await abs.suche(in: bibliothek.id, nach: text)
        }
        .task { if hoerbuecher.isEmpty { await nachladen() } }
    }

    /// Nächste Seite; bei zusammengefassten Genres alle Teile auf einmal, nach Titel sortiert.
    private func seite(_ abs: AudiobookshelfClient) async -> [Hoerbuch]? {
        if genres.count > 1 {
            var alle: [Hoerbuch] = []
            for g in genres { alle += (try? await abs.hoerbuecher(in: bibliothek.id, seite: 0, anzahl: 200, genre: g)) ?? [] }
            ende = true
            return alle.sorted { $0.titel.localizedCompare($1.titel) == .orderedAscending }
        }
        return try? await abs.hoerbuecher(in: bibliothek.id, seite: hoerbuecher.count / 60, genre: genres.first)
    }

    private func nachladen() async {
        guard !ende, let abs = sitzung.hoerbuchClient,
              let neu = await seite(abs) else { return }
        ende = ende || neu.count < 60
        hoerbuecher += neu.filter { n in !hoerbuecher.contains { $0.id == n.id } }
    }
}

struct HoerbuchView: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(Player.self) private var player
    let hoerbuch: Hoerbuch
    @State private var startet = false
    /// Volle Daten (Beschreibung, Sprecher …); Listen liefern nur eine gekürzte Form.
    @State private var voll: Hoerbuch?
    @State private var liste: HoerbuchFilter?
    private var h: Hoerbuch { voll ?? hoerbuch }

    /// Autor, Sprecher oder Reihe antippen → alle Hörbücher dazu. Bei mehreren erst auswählen.
    @ViewBuilder private func verweis(_ v: [Hoerbuch.Metadaten.Verweis], art: String, text: String, titel: String? = nil) -> some View {
        let bib = h.libraryId ?? hoerbuch.libraryId
        if v.count == 1, let e = v.first {
            Button(text) { liste = HoerbuchFilter(bibliothek: bib, art: art, wert: e.id, titel: e.name) }.buttonStyle(.plain)
        } else if v.count > 1 {
            Menu(text) {
                ForEach(v, id: \.id) { e in Button(e.name) { liste = HoerbuchFilter(bibliothek: bib, art: art, wert: e.id, titel: e.name) } }
            }
        } else {
            Text(text)
        }
    }

    /// Dieses Hörbuch ist im Player.
    private var istGeladen: Bool { player.hoerbuchItemId == hoerbuch.id }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Cover(url: sitzung.hoerbuchClient?.coverURL(hoerbuch.id), groesse: 260)
                    .shadow(radius: 20)
                Text(h.titel).font(.title2.bold()).multilineTextAlignment(.center)
                let m = h.media.metadata
                verweis(m.autoren, art: "authors", text: h.autor).font(.title3).foregroundStyle(Farben.blau)
                if let sprecher = m.narratorName, !sprecher.isEmpty {
                    verweis(m.sprecher, art: "narrators", text: "Gelesen von \(sprecher)", titel: "Gelesen von")
                        .font(.subheadline).foregroundStyle(m.sprecher.isEmpty ? Farben.textGedaempft : Farben.blau)
                }
                if let reihe = m.seriesName, !reihe.isEmpty {
                    verweis(m.reihen, art: "series", text: reihe).font(.subheadline)
                        .foregroundStyle(m.reihen.isEmpty ? Farben.textGedaempft : Farben.blau)
                }
                if let dauer = h.media.duration {
                    Text(stundenText(dauer)).font(.caption).foregroundStyle(Farben.textGedaempft)
                }
                if let stand = Gehoert.geteilt.fortschritt(hoerbuch.id, player) {
                    let prozent = Int((stand.anteil * 100).rounded())
                    let beiTempo = player.tempo != 1 ? " bei " + tempoText(player.tempo) : ""
                    VStack(spacing: 4) {
                        Fortschrittsbalken(anteil: stand.anteil)
                        Text("\(prozent) % gehört · " + restText(stand.rest, tempo: player.tempo) + beiTempo)
                            .font(.caption).foregroundStyle(Farben.textGedaempft)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button {
                    // Läuft dieses Hörbuch schon, schaltet der Knopf nur Pause/Weiter um.
                    if istGeladen { player.umschalten(); return }
                    startet = true
                    Task {
                        await player.spiele(hoerbuch: hoerbuch)
                        startet = false
                    }
                } label: {
                    HStack {
                        if startet {
                            ProgressView()
                        } else {
                            Image(systemName: istGeladen && player.spielt ? "pause.fill" : "play.fill")
                        }
                        Text(istGeladen ? (player.spielt ? "Pause" : "Weiterhören") : "Abspielen")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(startet)
                if let abs = sitzung.hoerbuchClient {
                    let gehoert = Gehoert.geteilt.ids.contains(hoerbuch.id)
                    Button { Gehoert.geteilt.umschalten(h, abs) } label: {
                        Label(gehoert ? "Gehört · als ungehört markieren" : "Als gehört markieren",
                              systemImage: gehoert ? "checkmark.circle.fill" : "checkmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                HoerbuchLadenKnopf(hoerbuch: h)
                if let text = h.media.metadata.description, !text.isEmpty {
                    Text(text).font(.callout).foregroundStyle(Farben.textGedaempft).padding(.top)
                }
            }
            .padding()
        }
        .background(Farben.hintergrund)
        .navigationBarTitleDisplayMode(.inline)
        .task { if voll == nil { voll = try? await sitzung.hoerbuchClient?.hoerbuch(hoerbuch.id) } }
        .navigationDestination(item: $liste) { HoerbuchFilterView(filter: $0) }
    }
}

struct HoerbuchFilter: Hashable {
    let bibliothek: String?
    /// authors, narrators oder series
    let art: String
    let wert: String
    let titel: String
}

/// Alle Hörbücher eines Autors, Sprechers oder einer Reihe (Reihe nach Teil sortiert).
struct HoerbuchFilterView: View {
    @Environment(Sitzung.self) private var sitzung
    let filter: HoerbuchFilter
    @State private var hoerbuecher: [Hoerbuch]?

    var body: some View {
        ScrollView {
            if hoerbuecher == nil { ProgressView().padding(.top, 40) }
            if hoerbuecher?.isEmpty == true { Text("Nichts gefunden.").foregroundStyle(Farben.textGedaempft).padding(.top, 40) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 18) {
                ForEach(hoerbuecher ?? []) { h in
                    NavigationLink(value: h) { HoerbuchKarte(hoerbuch: h) }
                        .buttonStyle(.plain)
                        .contextMenu { GehoertKnopf(hoerbuch: h) }
                }
            }
            .padding()
        }
        .background(Farben.hintergrund)
        .navigationTitle(filter.art == "narrators" ? "Gelesen von \(filter.titel)" : filter.titel)
        .task {
            guard hoerbuecher == nil, let abs = sitzung.hoerbuchClient else { return }
            var bib = filter.bibliothek
            if bib == nil { bib = try? await abs.bibliotheken().first?.id }
            guard let bib else { hoerbuecher = []; return }
            hoerbuecher = (try? await abs.hoerbuecher(in: bib, filter: filter.art, wert: filter.wert)) ?? []
        }
    }
}

func stundenText(_ sekunden: Double) -> String {
    let minuten = Int(sekunden / 60)
    return minuten >= 60 ? "\(minuten / 60) Std. \(minuten % 60) Min." : "\(minuten) Min."
}

// MARK: Wünschen

/// Hörbücher bei Audible suchen und über den Dienst „Hörbuchwunsch“ laden lassen.
struct WunschView: View {
    @Environment(Sitzung.self) private var sitzung
    @State var text = ""
    @State private var treffer: [BuchTreffer] = []
    @State private var wuensche: [Wunsch] = []
    @State private var reihen: [GefolgteReihe] = []
    @State private var meldung: String?
    @State private var zurueckziehen: Wunsch?
    @State private var sucht = false

    var body: some View {
        List {
            if let meldung {
                Section { Text(meldung).font(.callout) }
            }
            if !treffer.isEmpty {
                Section("Treffer bei Audible") {
                    // Antippen öffnet die Details; erst dort wird gewünscht oder der Reihe gefolgt.
                    ForEach(treffer) { t in
                        NavigationLink(value: t) {
                            HStack(spacing: 12) {
                                Cover(url: t.cover.flatMap(URL.init(string:)), groesse: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title ?? "").lineLimit(2)
                                    Text(t.author ?? "").font(.caption).foregroundStyle(Farben.textGedaempft)
                                    if let reihe = t.reihenText {
                                        Text(reihe).font(.caption).foregroundStyle(Farben.textGedaempft)
                                    }
                                    if let w = wunsch(zu: t) {
                                        Label("Gewünscht · \(w.statusText)", systemImage: "checkmark.circle.fill")
                                            .font(.caption).foregroundStyle(Farben.blau)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if !reihen.isEmpty {
                Section("Reihen, denen du folgst") {
                    ForEach(reihen) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.reihe)
                            Text([r.autor, r.stand].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Farben.textGedaempft)
                            if let hinweis = r.hinweis { Text(hinweis).font(.caption2).foregroundStyle(Farben.textGedaempft) }
                        }
                        .swipeActions {
                            Button("Nicht mehr folgen", role: .destructive) {
                                Task {
                                    try? await sitzung.hoerbuchClient?.reiheEntfolgen(r.id)
                                    await liste()
                                }
                            }
                        }
                    }
                }
            }
            Section("Meine Wünsche") {
                if wuensche.isEmpty {
                    Text("Noch keine Wünsche.").foregroundStyle(Farben.textGedaempft)
                }
                ForEach(wuensche) { w in
                    Group {
                        // Fertige Wünsche öffnen das Hörbuch.
                        if let id = w.absItemId, w.status == "da" {
                            NavigationLink(value: Ziel.hoerbuch(id)) { WunschZeile(wunsch: w) }
                        } else {
                            WunschZeile(wunsch: w)
                        }
                    }
                    .swipeActions {
                        Button("Entfernen", role: .destructive) { zurueckziehen = w }
                        if w.status == "nicht_gefunden" || w.status == "fehler" {
                            Button("Erneut suchen") { Task { await erneut(w) } }.tint(Farben.blau)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Farben.hintergrund)
        .safeAreaInset(edge: .top) {
            Suchfeld(prompt: "Titel oder Autor bei Audible suchen", text: $text, laeuft: sucht) { Task { await suchen() } }
        }
        .navigationTitle("Hörbuch wünschen")
        .confirmationDialog("Wunsch entfernen?", isPresented: Binding(get: { zurueckziehen != nil }, set: { if !$0 { zurueckziehen = nil } }),
                            titleVisibility: .visible, presenting: zurueckziehen) { w in
            Button("Entfernen", role: .destructive) { Task { await entfernen(w) } }
        } message: { w in
            Text(w.status == "da"
                 ? "Der Eintrag verschwindet aus deiner Liste. Das Hörbuch bleibt in Audiobookshelf."
                 : "Der Wunsch wird zurückgezogen; ein laufender Download wird abgebrochen.")
        }
        .task {
            // Aus der Suche gekommen: gleich bei Audible suchen.
            if !text.isEmpty, treffer.isEmpty { await suchen() }
            // Liste aktualisieren, solange sie offen ist.
            while !Task.isCancelled {
                await liste()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private func wunsch(zu t: BuchTreffer) -> Wunsch? {
        guard let asin = t.asin else { return nil }
        return wuensche.first { $0.asin == asin }
    }

    private func suchen() async {
        guard let abs = sitzung.hoerbuchClient, !text.isEmpty else { return }
        sucht = true
        defer { sucht = false }
        do {
            treffer = try await abs.sucheBuecher(text)
            Protokoll.geteilt.merke("suche", art: "hoerbuch", wert: text, quelle: "Audible")
            meldung = treffer.isEmpty ? "Bei Audible nichts gefunden." : nil
        } catch {
            meldung = "Suche fehlgeschlagen: \(error.deutsch)"
        }
    }

    private func liste() async {
        guard let abs = sitzung.hoerbuchClient else { return }
        do {
            wuensche = try await abs.wuensche()
        } catch {
            meldung = "Wunsch-Dienst nicht erreichbar: \(error.deutsch)"
        }
        reihen = (try? await abs.reihen()) ?? []
    }

    private func entfernen(_ w: Wunsch) async {
        try? await sitzung.hoerbuchClient?.zurueckziehen(w.id)
        await liste()
    }

    private func erneut(_ w: Wunsch) async {
        do {
            try await sitzung.hoerbuchClient?.erneutSuchen(w.id)
        } catch {
            meldung = error.deutsch
        }
        await liste()
    }
}

struct WunschZeile: View {
    let wunsch: Wunsch

    var body: some View {
        HStack(spacing: 12) {
            Cover(url: wunsch.coverUrl.flatMap(URL.init(string:)), groesse: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(wunsch.titel).lineLimit(1)
                Text(wunsch.statusText).font(.caption)
                    .foregroundStyle(wunsch.status == "da" ? Farben.blau : wunsch.status == "fehler" ? .red : Farben.textGedaempft)
                if let hinweis = wunsch.hinweis { Text(hinweis).font(.caption2).foregroundStyle(Farben.textGedaempft) }
            }
        }
    }
}

/// Lädt ein Hörbuch über seine ID und zeigt dann die normale Detailseite.
struct HoerbuchLaden: View {
    @Environment(Sitzung.self) private var sitzung
    let id: String
    @State private var hoerbuch: Hoerbuch?
    @State private var fehler: String?

    var body: some View {
        Group {
            if let hoerbuch {
                HoerbuchView(hoerbuch: hoerbuch)
            } else if let fehler {
                ContentUnavailableView("Hörbuch nicht gefunden", systemImage: "books.vertical", description: Text(fehler))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Farben.hintergrund)
        .task {
            guard hoerbuch == nil, let abs = sitzung.hoerbuchClient else { return }
            do { hoerbuch = try await abs.hoerbuch(id) } catch { fehler = error.deutsch }
        }
    }
}

extension BuchTreffer {
    var reihenText: String? {
        guard let reihe = series?.first?.series else { return nil }
        return [reihe, series?.first?.sequence.map { "Teil \($0)" }].compactMap { $0 }.joined(separator: " – ")
    }
}

/// Details eines Audible-Treffers: erst lesen, dann wünschen oder der Reihe folgen.
struct TrefferView: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(Player.self) private var player
    let treffer: BuchTreffer
    @State private var probe: AVPlayer?
    @State private var probeLaeuft = false
    @State private var meldung: String?
    @State private var laeuft = false
    @State private var wunsch: Wunsch?
    /// Das Hörbuch ist schon da: seine ID in Audiobookshelf, zum Hinspringen.
    @State private var vorhanden: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Cover(url: treffer.cover.flatMap(URL.init(string:)), groesse: 220)
                    .shadow(radius: 20)
                Text(treffer.title ?? "").font(.title2.bold()).multilineTextAlignment(.center)
                if let untertitel = treffer.subtitle, !untertitel.isEmpty {
                    Text(untertitel).font(.subheadline).multilineTextAlignment(.center)
                }
                Text(treffer.author ?? "").font(.title3).foregroundStyle(Farben.blau)
                if let sprecher = treffer.narrator, !sprecher.isEmpty {
                    Text("Gelesen von \(sprecher)").font(.subheadline).foregroundStyle(Farben.textGedaempft)
                }
                if let reihe = treffer.reihenText {
                    Text(reihe).font(.subheadline).foregroundStyle(Farben.textGedaempft)
                }
                Text([treffer.duration.map { stundenText($0 * 60) }, treffer.publishedYear, treffer.publisher]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Farben.textGedaempft)

                VStack(spacing: 10) {
                    if let wunsch, wunsch.status == "da", let id = wunsch.absItemId {
                        NavigationLink(value: Ziel.hoerbuch(id)) {
                            Label("Jetzt anhören", systemImage: "play.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    } else if let wunsch {
                        Label("Gewünscht · \(wunsch.statusText)", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Farben.flaeche, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(Farben.blau)
                    } else {
                        Button { Task { await wuenschen() } } label: {
                            Label("Wünschen", systemImage: "sparkles").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if treffer.asin != nil {
                        Button { Task { await hoerprobe() } } label: {
                            Label(probeLaeuft ? "Hörprobe stoppen" : "Hörprobe", systemImage: probeLaeuft ? "stop.fill" : "headphones")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    if treffer.series?.first?.series != nil {
                        Button { Task { await folgen() } } label: {
                            Label("Ganze Reihe folgen", systemImage: "books.vertical").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
                .disabled(laeuft)
                .padding(.top, 6)

                if let meldung { Text(meldung).font(.callout).multilineTextAlignment(.center) }
                if let vorhanden {
                    NavigationLink(value: Ziel.hoerbuch(vorhanden)) {
                        Label("Zum Hörbuch", systemImage: "book.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }

                if let text = treffer.beschreibung, !text.isEmpty {
                    Text(text).font(.callout).foregroundStyle(Farben.textGedaempft).padding(.top)
                }
            }
            .padding()
        }
        .background(Farben.hintergrund)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { probe?.pause() }
        .task {
            // Stand eines vorhandenen Wunsches anzeigen und aktuell halten.
            guard let asin = treffer.asin, let abs = sitzung.hoerbuchClient else { return }
            while !Task.isCancelled {
                if let w = (try? await abs.wuensche())?.first(where: { $0.asin == asin }) { wunsch = w }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    /// Hörprobe von Audible; die eigene Wiedergabe wird dafür angehalten.
    private func hoerprobe() async {
        if probeLaeuft {
            probe?.pause()
            probeLaeuft = false
            return
        }
        guard let asin = treffer.asin, let url = await AudibleKatalog.hoerprobe(asin) else {
            meldung = "Für dieses Hörbuch gibt es keine Hörprobe."
            return
        }
        player.pause()
        probe = AVPlayer(url: url)
        probe?.play()
        probeLaeuft = true
    }

    private func wuenschen() async {
        guard let abs = sitzung.hoerbuchClient else { return }
        laeuft = true
        defer { laeuft = false }
        do {
            switch try await abs.wuensche(treffer) {
            case .angenommen(let w):
                wunsch = w
                meldung = "Du bekommst Bescheid, sobald es da ist."
                await Benachrichtigungen.erlaubnisHolen()
            case .schonVorhanden(let id, let titel):
                meldung = titel.map { "In deiner Bibliothek ist schon „\($0)“." } ?? "Ist schon in deiner Bibliothek."
                vorhanden = id
            }
        } catch {
            meldung = "Wünschen fehlgeschlagen: \(error.deutsch)"
        }
    }

    private func folgen() async {
        guard let abs = sitzung.hoerbuchClient else { return }
        laeuft = true
        defer { laeuft = false }
        do {
            try await abs.folgeReihe(treffer)
            meldung = "Du folgst der Reihe. Fehlende Teile sind gewünscht und werden nachts geladen, wenn der Server Ruhe hat. Neue Teile kommen automatisch dazu."
            await Benachrichtigungen.erlaubnisHolen()
        } catch {
            meldung = error.deutsch
        }
    }
}
