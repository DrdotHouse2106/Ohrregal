import Kern
import SwiftUI

extension View {
    /// Ziele für Album, Künstler, Playlist und Hörbuch in jedem Tab.
    func ziele() -> some View {
        navigationDestination(for: Album.self) { AlbumView(album: $0) }
            .navigationDestination(for: Kuenstler.self) { KuenstlerView(kuenstler: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistView(playlist: $0) }
            .navigationDestination(for: Hoerbuch.self) { HoerbuchView(hoerbuch: $0) }
            .navigationDestination(for: BuchTreffer.self) { TrefferView(treffer: $0) }
            .navigationDestination(for: Ziel.self) { $0.ansicht }
    }

    /// Bis iOS 18 sitzt der Mini-Player über der Tab-Leiste. Ab iOS 26 übernimmt das die Tab-Leiste selbst
    /// (siehe `miniPlayerInTabLeiste`); ein eigener Einschub verrutscht dort beim Ein- und Ausklappen der Leiste.
    @ViewBuilder func miniPlayer(_ offen: Binding<Bool>) -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            safeAreaInset(edge: .bottom) { MiniPlayer(offen: offen) }
        }
    }

    /// iOS 26: Mini-Player als Zubehör der Tab-Leiste, wie bei Apple Music.
    /// Das Zubehör hängt immer an der Leiste und wird nur ein- und ausgeschaltet. Würde es erst beim ersten Abspielen
    /// angehängt, baut SwiftUI die ganze Ansicht neu auf, und die Seite springt nach oben.
    @ViewBuilder func miniPlayerInTabLeiste(_ offen: Binding<Bool>, aktiv: Bool) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: aktiv) { MiniPlayer(offen: offen, kompakt: true) }
        } else if #available(iOS 26, *) {
            tabViewBottomAccessory { MiniPlayer(offen: offen, kompakt: true) }
        } else {
            self
        }
    }
}

/// Alle übrigen Seiten. Jeder Link im Stapel arbeitet mit Werten; gemischt mit Links auf feste Ansichten
/// springt SwiftUI sonst gelegentlich zurück, statt die Seite zu öffnen.
enum Ziel: Hashable {
    case kuenstler, alben, playlists, favoriten, wuensche
    /// „Hörbuch wünschen“ mit Suchbegriff (aus der Suche)
    case hoerbuchWuensche(String)
    case bibliothek(Bibliothek)
    case genre(Bibliothek, String, [String])
    /// Hörbuch, von dem nur die Audiobookshelf-ID bekannt ist (z. B. fertiger Wunsch).
    case hoerbuch(String)
    case stoebern
    case geladen
    case ueberMich
    case radio
    case mediathek(MediathekView.Art)
    case albumNachId(String)
    case erkennen
    case musikwuensche(String)
    case albumFinden(String, String)
    case kategorie(Kategorie)
    case podcast(Hoerbuch)
    case podcastNachId(String)
    case podcastSuche
    /// Ohrwurm, optional gleich mit Künstlersuche
    case ohrwurm(String)
    case ohrwurmKuenstler(String, String)
    case jahresrueckblick(Int)

    @ViewBuilder var ansicht: some View {
        switch self {
        case .kuenstler: KuenstlerListe()
        case .alben: AlbenListe()
        case .playlists: PlaylistListe()
        case .favoriten: FavoritenView()
        case .wuensche: WunschView()
        case .hoerbuchWuensche(let text): WunschView(text: text)
        case .bibliothek(let b): BibliothekView(bibliothek: b)
        case .genre(let b, let g, let originale): BibliothekView(bibliothek: b, genre: g, genres: originale)
        case .hoerbuch(let id): HoerbuchLaden(id: id)
        case .stoebern: StoebernView()
        case .geladen: GeladenView()
        case .ueberMich: UeberMichView()
        case .radio: RadioView()
        case .mediathek(let art): MediathekView(art: art)
        case .albumNachId(let id): AlbumNachId(id: id)
        case .erkennen: ErkennenView()
        case .musikwuensche(let text): MusikWunschView(text: text)
        case .albumFinden(let titel, let kuenstler): AlbumFinden(titel: titel, kuenstler: kuenstler)
        case .kategorie(let k): KategorieView(kategorie: k)
        case .podcast(let p): PodcastView(podcast: p)
        case .podcastNachId(let id): PodcastNachId(id: id)
        case .podcastSuche: PodcastSucheView()
        case .ohrwurm(let text): OhrwurmView(text: text)
        case .ohrwurmKuenstler(let id, let name): OhrwurmKuenstlerView(id: id, name: name)
        case .jahresrueckblick(let jahr): JahresrueckblickView(jahr: jahr)
        }
    }
}

/// Immer sichtbares Suchfeld oben auf der Seite (statt des von iOS versteckten Felds).
struct Suchfeld: View {
    let prompt: String
    @Binding var text: String
    var laeuft = false
    var suchen: (() -> Void)?

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Farben.textGedaempft)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { suchen?() }
            if laeuft {
                ProgressView()
            } else if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Farben.textGedaempft)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Eingabe löschen")
            }
        }
        .padding(10)
        .background(Farben.flaeche, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(Farben.hintergrund)
    }
}

extension View {
    /// Kurze Bestätigung nach einer Aktion (z. B. „3 Lieder gewünscht“), damit klar ist, dass sie angekommen ist.
    func bestaetigung(_ text: Binding<String?>) -> some View {
        alert(text.wrappedValue ?? "", isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// Nach dem Ende eines Hörbuchs den nächsten Teil der Reihe anbieten. Gestartet wird nur auf Antippen.
struct NaechsterTeilHinweis: ViewModifier {
    @Environment(Player.self) private var player
    var aktiv = true

    func body(content: Content) -> some View {
        content.alert("Weiter in der Reihe?",
                      isPresented: Binding(get: { aktiv && player.naechsterTeil != nil }, set: { if !$0 { player.naechstenTeilVerwerfen() } }),
                      presenting: player.naechsterTeil) { h in
            // Das Hörbuch wird hier festgehalten: Beim Schließen des Hinweises ist das Angebot schon verworfen.
            Button("Weiterhören") { Task { await player.spiele(hoerbuch: h) } }
            Button("Später", role: .cancel) {}
        } message: { h in
            Text("Das Hörbuch ist zu Ende. Der nächste Teil der Reihe ist „\(h.titel)“.")
        }
    }
}

/// Fortschritt im Quallen-Verlauf, z. B. unten auf dem Cover eines angefangenen Hörbuchs.
struct Fortschrittsbalken: View {
    let anteil: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Farben.flaecheHervorgehoben)
                Capsule().fill(Farben.verlauf).frame(width: g.size.width * min(max(anteil, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// „noch 42 Min.“ in echter Zeit beim eingestellten Tempo.
func restText(_ buchsekunden: Double, tempo: Float) -> String {
    "noch " + Restzeit.text(Restzeit.sekunden(von: 0, bis: buchsekunden, tempo: Double(tempo)))
}

struct Cover: View {
    @Environment(\.client) private var client
    var id: String?
    /// Fertige Adresse (Hörbücher); sonst wird `id` bei Navidrome abgefragt.
    var url: URL?
    var groesse: CGFloat = 160
    var rund = false
    /// Ganzes Bild zeigen statt quadratisch zuschneiden (z. B. YouTube-Vorschaubilder 16:9).
    var ganz = false

    @State private var bild: UIImage?

    var body: some View {
        let adresse = url ?? client.coverURL(id, groesse: Int(groesse * 2))
        Group {
            if let bild {
                if ganz {
                    Image(uiImage: bild).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
                } else {
                    Image(uiImage: bild).resizable().scaledToFill()
                }
            } else {
                Farben.flaeche.overlay(Image(systemName: rund ? "music.mic" : "music.note").foregroundStyle(Farben.textGedaempft))
            }
        }
        .frame(width: groesse, height: groesse)
        .clipShape(rund ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))
        .task(id: adresse) {
            bild = nil
            if let adresse, let daten = await Bildlader.geteilt.daten(adresse) { bild = UIImage(data: daten) }
        }
    }
}

/// Lädt Bilder höchstens zu viert gleichzeitig. Navidrome antwortet sonst bei vielen Covern auf einmal
/// (lange Warteschlange, Startseite) mit 429; dann kurz warten und erneut versuchen.
actor Bildlader {
    static let geteilt = Bildlader()
    private let speicher = NSCache<NSURL, NSData>()
    private var frei = 4

    /// Höchstens rund 60 MB Bilder im Arbeitsspeicher; iOS räumt bei Bedarf früher auf.
    init() { speicher.totalCostLimit = 60 * 1024 * 1024 }
    private var wartende: [CheckedContinuation<Void, Never>] = []

    func daten(_ url: URL) async -> Data? {
        if let d = speicher.object(forKey: url as NSURL) { return d as Data }
        if frei > 0 { frei -= 1 } else { await withCheckedContinuation { wartende.append($0) } }
        defer { if wartende.isEmpty { frei += 1 } else { wartende.removeFirst().resume() } }
        for versuch in 0..<3 {
            guard !Task.isCancelled, let (daten, antwort) = try? await URLSession.shared.data(from: url) else { return nil }
            if (antwort as? HTTPURLResponse)?.statusCode == 429 {
                try? await Task.sleep(for: .seconds(1 << versuch))
                continue
            }
            guard (antwort as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return nil }
            speicher.setObject(daten as NSData, forKey: url as NSURL, cost: daten.count)
            return daten
        }
        return nil
    }
}

struct AlbumKarte: View {
    let album: Album
    var groesse: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Cover(id: album.coverArt, groesse: groesse)
            Text(album.name).font(.subheadline).lineLimit(1)
            Text(album.artist ?? "").font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
        }
        .frame(width: groesse, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Seitlich wischende Reihe. Jedes Cover ist ein eigener Link, damit genau das angetippte öffnet (P2).
struct AlbenReihe: View {
    @Environment(\.client) private var client
    @Environment(Player.self) private var player
    let titel: String
    let alben: [Album]
    /// Einzeltitel direkt abspielen (z. B. YouTube), mit „Alle abspielen“.
    var direkt = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(titel).font(.title2.bold())
                Spacer()
                if direkt {
                    Button("Alle abspielen", systemImage: "play.fill") { Task { await spielen(ab: 0) } }.font(.subheadline)
                }
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(alben.enumerated()), id: \.element.id) { i, album in
                        if direkt && album.songCount == 1 {
                            Button { Task { await spielen(ab: i) } } label: { AlbumKarte(album: album) }
                                .buttonStyle(.plain)
                        } else {
                            NavigationLink(value: album) { AlbumKarte(album: album) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    /// Spielt die Titel der Reihe ab der angetippten Stelle, neueste zuerst.
    private func spielen(ab start: Int) async {
        var titel: [Titel] = []
        for album in alben[start...] { titel += (try? await client.album(album.id))?.song ?? [] }
        player.spiele(titel, quelle: titel.isEmpty ? nil : self.titel)
    }
}

struct KuenstlerReihe: View {
    let kuenstler: [Kuenstler]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Künstler").font(.title2.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(kuenstler) { k in
                        NavigationLink(value: k) {
                            VStack {
                                Cover(id: k.coverArt, groesse: 110, rund: true)
                                Text(k.name).font(.caption).lineLimit(1)
                            }
                            .frame(width: 110)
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

/// Titelliste; Antippen spielt ab diesem Titel.
struct TitelListe: View {
    @Environment(Player.self) private var player
    let titel: [Titel]
    var mitCover = true
    /// Wenn gesetzt, bietet das Menü „Aus Playlist entfernen“ an (Stelle des Titels).
    var entfernen: ((Int) -> Void)?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(titel.enumerated()), id: \.offset) { i, t in
                // Menü per langem Drücken und sichtbar über „…“ (Als Nächstes, Zur Warteschlange, …)
                HStack(spacing: 0) {
                    Button { player.spiele(titel, ab: i) } label: { TitelZeile(titel: t, mitCover: mitCover) }
                        .buttonStyle(.plain)
                    Menu { menue(t, i) } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Farben.textGedaempft).frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Mehr zu \(t.title)")
                }
                .contextMenu { menue(t, i) }
            }
        }
    }
}

extension TitelListe {
    @ViewBuilder fileprivate func menue(_ t: Titel, _ i: Int) -> some View {
        TitelMenue(titel: t)
        if let entfernen {
            Button("Aus Playlist entfernen", systemImage: "minus.circle", role: .destructive) { entfernen(i) }
        }
    }
}

struct TitelZeile: View {
    @Environment(Player.self) private var player
    let titel: Titel
    var mitCover = true

    var body: some View {
        HStack(spacing: 12) {
            if mitCover {
                Cover(id: titel.coverArt, groesse: 48)
            } else {
                Text(titel.track.map(String.init) ?? "").font(.subheadline).foregroundStyle(Farben.textGedaempft).frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titel.title).lineLimit(1)
                    .foregroundStyle(player.aktuell?.id == titel.id ? Farben.blau : Farben.text)
                Text(titel.artist ?? "").font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
            }
            Spacer()
            if Favoriten.geteilt.ist(titel) { Image(systemName: "heart.fill").font(.caption).foregroundStyle(Farben.violett) }
            Text(dauerText(titel.duration)).font(.caption).foregroundStyle(Farben.textGedaempft)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

func dauerText(_ sekunden: Int?) -> String {
    guard let s = sekunden else { return "" }
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
