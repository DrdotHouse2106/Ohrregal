import AVKit
import Kern
import SwiftUI

/// Mini-Player über der Tab-Leiste.
struct MiniPlayer: View {
    @Environment(Player.self) private var player
    @Binding var offen: Bool
    /// In der Tab-Leiste (iOS 26): ohne eigenen Hintergrund, die Leiste zeichnet ihn.
    var kompakt = false

    var body: some View {
        if let a = player.anzeige {
            if kompakt { inhalt(a).padding(.horizontal, 6).contentShape(Rectangle()).onTapGesture { offen = true } } else { schwebend(a) }
        }
    }

    /// Läuft die Wiedergabe am Fernseher, zeigt und steuert der Mini-Player den Fernseher.
    private func fern(_ g: Fernseher.Geraet, _ a: Anzeige) -> some View {
        let tv = Fernseher.geteilt
        return HStack(spacing: 12) {
            Image(systemName: "tv").font(.title3).frame(width: kompakt ? 32 : 44, height: kompakt ? 32 : 44).foregroundStyle(Farben.blau)
            VStack(alignment: .leading, spacing: 2) {
                Text(tv.stand?.titel ?? a.titel).font(.subheadline.bold()).lineLimit(1)
                Text("Läuft auf „\(g.name)“").font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
            }
            Spacer()
            Button { Task { try? await tv.umschalten(); await tv.aktualisieren() } } label: {
                Image(systemName: tv.stand?.spielt == true ? "pause.fill" : "play.fill").font(kompakt ? .title3 : .title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel(tv.stand?.spielt == true ? "Pause am Fernseher" : "Abspielen am Fernseher")
        }
        .foregroundStyle(Farben.text)
    }

    private func schwebend(_ a: Anzeige) -> some View {
        inhalt(a)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Farben.flaeche, in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .bottom) {
                GeometryReader { g in
                    Capsule().fill(Farben.verlauf)
                        .frame(width: g.size.width * min(player.zeit / max(player.dauer, 1), 1), height: 3)
                }
                .frame(height: 3)
                .padding(.horizontal, 12)
            }
            .contentShape(Rectangle())
            .onTapGesture { offen = true }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
    }

    @ViewBuilder private func inhalt(_ a: Anzeige) -> some View {
        if let g = Fernseher.geteilt.aktiv { fern(g, a) } else { eigen(a) }
    }

    private func eigen(_ a: Anzeige) -> some View {
            HStack(spacing: 12) {
                Cover(url: a.cover, groesse: kompakt ? 32 : 44, ganz: a.cover?.isFileURL == true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.titel).font(.subheadline.bold()).lineLimit(1)
                    Text(player.aktuellesKapitel?.title ?? a.untertitel).font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
                }
                Spacer()
                Button { player.umschalten() } label: {
                    Image(systemName: player.spielt ? "pause.fill" : "play.fill").font(kompakt ? .title3 : .title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.spielt ? "Pause" : "Abspielen")
                Button { player.weiter() } label: {
                    Image(systemName: player.istHoerbuch ? "goforward.30" : "forward.fill").font(.title3).frame(width: 36, height: 44)
                }
                .accessibilityLabel(player.istHoerbuch ? "30 Sekunden vor" : "Nächster Titel")
            }
            .foregroundStyle(Farben.text)
    }
}

struct VollPlayer: View {
    @Environment(Player.self) private var player
    @Environment(\.client) private var client
    @Environment(Sitzung.self) private var sitzung
    @State private var ziehen: Double?
    @State private var kapitelOffen = false
    @State private var songtextOffen = false
    @State private var warteschlangeOffen = false

    var body: some View {
        // Nach „Auf dem Fernseher abspielen“ ist das iPhone die Fernbedienung.
        if let geraet = Fernseher.geteilt.aktiv { Fernbedienung(geraet: geraet) } else { spieler }
    }

    @ViewBuilder private var spieler: some View {
        @Bindable var player = player
        VStack(spacing: 24) {
            Spacer(minLength: 20)
            // Folgenbilder (aus der Datei, meist 16:9) ganz zeigen.
            Cover(url: player.anzeige?.cover, groesse: 300, ganz: player.anzeige?.cover?.isFileURL == true)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                // Lange Folgentitel (YouTube) ganz zeigen, notfalls etwas kleiner.
                Text(player.anzeige?.titel ?? "").font(.title2.bold()).lineLimit(4).minimumScaleFactor(0.75).multilineTextAlignment(.center)
                Text(player.anzeige?.untertitel ?? "").font(.title3).foregroundStyle(Farben.textGedaempft).lineLimit(1)
                if let n = player.naechsteFolge {
                    Text("Als Nächstes: \(n.titel)").font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1)
                }
                if let fehler = player.fehler {
                    Text(fehler).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                // Kapitel und Schlafmarken; ohne Kapitel nur die Schlafmarken.
                if player.aktuellesKapitel != nil || player.hoerbuchItemId != nil {
                    Button { kapitelOffen = true } label: {
                        Label(player.aktuellesKapitel?.title ?? "Schlafmarken", systemImage: "list.bullet").font(.subheadline).lineLimit(1)
                    }
                    .foregroundStyle(Farben.blau)
                }
            }
            VStack(spacing: 4) {
                Slider(value: Binding(get: { ziehen ?? player.zeit }, set: { ziehen = $0 }),
                       in: 0...max(player.dauer, 1), onEditingChanged: { laeuft in
                    if !laeuft, let ziel = ziehen {
                        player.springe(zu: ziel)
                        ziehen = nil
                    }
                })
                HStack {
                    Text(dauerText(Int(ziehen ?? player.zeit)))
                    Spacer()
                    Text("-" + dauerText(Int(max(player.dauer - (ziehen ?? player.zeit), 0))))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(Farben.textGedaempft)
                if player.istHoerbuch, player.dauer > 0 {
                    Text(restzeit).font(.caption).foregroundStyle(Farben.textGedaempft).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            HStack(spacing: 50) {
                Button { player.zurueck() } label: {
                    Image(systemName: player.istHoerbuch ? "gobackward.15" : "backward.fill").font(.title)
                }
                .accessibilityLabel(player.istHoerbuch ? "15 Sekunden zurück" : "Vorheriger Titel")
                Button { player.umschalten() } label: {
                    Image(systemName: player.spielt ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 72))
                }
                .accessibilityLabel(player.spielt ? "Pause" : "Abspielen")
                Button { player.weiter() } label: {
                    Image(systemName: player.istHoerbuch ? "goforward.30" : "forward.fill").font(.title)
                }
                .accessibilityLabel(player.istHoerbuch ? "30 Sekunden vor" : "Nächster Titel")
            }
            .foregroundStyle(Farben.text)
            HStack {
                if player.istHoerbuch {
                    Menu {
                        Picker("Geschwindigkeit", selection: $player.tempo) {
                            ForEach([0.75, 1, 1.1, 1.25, 1.5, 1.75, 2] as [Float], id: \.self) { Text(tempoText($0)).tag($0) }
                        }
                    } label: {
                        Text(tempoText(player.tempo)).font(.headline).frame(width: 60, height: 44)
                    }
                    .accessibilityLabel("Geschwindigkeit " + tempoText(player.tempo))
                }
                if let titel = player.aktuell {
                    Button { Favoriten.geteilt.umschalten(titel, client) } label: {
                        Image(systemName: Favoriten.geteilt.ist(titel) ? "heart.fill" : "heart")
                            .font(.title3).frame(width: 44, height: 44)
                            .foregroundStyle(Favoriten.geteilt.ist(titel) ? Farben.violett : Farben.text)
                    }
                    .accessibilityLabel(Favoriten.geteilt.ist(titel) ? "Gefällt mir nicht mehr" : "Gefällt mir")
                    Button { songtextOffen = true } label: {
                        Image(systemName: "quote.bubble").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Songtext")
                    Button { warteschlangeOffen = true } label: {
                        Image(systemName: "list.bullet").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Warteschlange")
                    Menu { TitelMenue(titel: titel) } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Mehr zum Titel")
                }
                Spacer()
                AirPlayKnopf().frame(width: 44, height: 44)
                FernseherKnopf()
                Spacer()
                // Schlaf-Timer für alles: Hörbuch, Podcast, Musik und Radio; mit Restzeit.
                Menu {
                    Button("Aus") { player.schlafen(in: nil) }
                    if let ende = player.schlafEnde { Button(ende) { player.schlafenAmEndeDesKapitels() } }
                    ForEach([15, 30, 45, 60, 90], id: \.self) { m in Button("\(m) Minuten") { player.schlafen(in: m) } }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: player.schlafenUm != nil || player.schlafenAmKapitelende ? "moon.zzz.fill" : "moon.zzz")
                        if let um = player.schlafenUm {
                            Text(timerInterval: Date.now...max(um, .now), countsDown: true).font(.caption.monospacedDigit())
                        } else if player.schlafenAmKapitelende {
                            Text("Ende").font(.caption)
                        }
                    }
                    .font(.title3).frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Schlaf-Timer")
            }
            .foregroundStyle(Farben.text)
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Farben.violett.opacity(0.45), Farben.hintergrund], startPoint: .top, endPoint: .bottom))
        .presentationDragIndicator(.visible)
        .modifier(NaechsterTeilHinweis())
        .sheet(isPresented: $kapitelOffen) { KapitelListe() }
        .sheet(isPresented: $warteschlangeOffen) { WarteschlangeView() }
        .sheet(isPresented: $songtextOffen) { if let t = player.aktuell { SongtextView(titel: t) } }
        // Auch hier, weil der Player selbst ein Blatt ist und darüber nur er etwas öffnen kann.
        .sheet(isPresented: Binding(get: { sitzung.playlistFuer != nil }, set: { if !$0 { sitzung.playlistFuer = nil } })) {
            PlaylistAuswahl(titel: sitzung.playlistFuer ?? [])
        }
    }

    /// „noch 12 Min. im Kapitel · 5 Std. 3 Min. im Buch“, in echter Zeit beim eingestellten Tempo.
    private var restzeit: String {
        let stelle = ziehen ?? player.zeit, tempo = Double(player.tempo)
        let ganz = Restzeit.text(Restzeit.sekunden(von: stelle, bis: player.dauer, tempo: tempo))
        guard let k = player.aktuellesKapitel else { return "noch \(ganz) " + (player.hoerbuchItemId != nil ? "im Buch" : "in der Folge") }
        return "noch \(Restzeit.text(Restzeit.sekunden(von: stelle, bis: k.end, tempo: tempo))) im Kapitel · \(ganz) im Buch"
    }
}

/// „1,5×“
func tempoText(_ t: Float) -> String {
    (t == t.rounded() ? String(format: "%.0f", t) : String(format: "%g", t)).replacingOccurrences(of: ".", with: ",") + "×"
}

struct KapitelListe: View {
    @Environment(Player.self) private var player
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.dismiss) private var schliessen
    @State private var marken: [Lesezeichen] = []

    var body: some View {
        NavigationStack {
            List {
                // Schlafmarken der letzten Abende (Lesezeichen in Audiobookshelf).
                if marken.contains(where: \.istSchlafmarke) {
                    Section("Schlafmarken") {
                        ForEach(marken.filter(\.istSchlafmarke).reversed()) { m in
                            Button { player.springe(zu: m.time); schliessen() } label: {
                                HStack {
                                    Text(m.title.replacingOccurrences(of: Schlafmarken.zeichen, with: "☾ "))
                                    Spacer()
                                    Text(dauerText(Int(m.time))).font(.caption.monospacedDigit()).foregroundStyle(Farben.textGedaempft)
                                }
                            }
                        }
                    }
                }
                // Eigene Lesezeichen (liegen in Audiobookshelf und gelten auf allen Geräten).
                if player.hoerbuchItemId != nil {
                    Section("Lesezeichen") {
                        Button("Lesezeichen an dieser Stelle setzen", systemImage: "bookmark") { Task { await setzen() } }
                        ForEach(marken.filter { !$0.istSchlafmarke }) { m in
                            Button { player.springe(zu: m.time); schliessen() } label: {
                                HStack {
                                    Text(m.title)
                                    Spacer()
                                    Text(dauerText(Int(m.time))).font(.caption.monospacedDigit()).foregroundStyle(Farben.textGedaempft)
                                }
                            }
                            .swipeActions { Button("Löschen", role: .destructive) { Task { await loeschen(m) } } }
                        }
                    }
                }
                Section("Kapitel") {
                    ForEach(Array(player.kapitel.enumerated()), id: \.offset) { _, k in
                        Button {
                            player.springe(zu: k.start)
                            schliessen()
                        } label: {
                            HStack {
                                Text(k.title).foregroundStyle(k == player.aktuellesKapitel ? Farben.blau : Farben.text)
                                Spacer()
                                Text(dauerText(Int(k.start))).font(.caption.monospacedDigit()).foregroundStyle(Farben.textGedaempft)
                            }
                        }
                    }
                }
            }
            .task { await laden() }
            .navigationTitle("Kapitel")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func laden() async {
        guard let id = player.hoerbuchItemId, let abs = sitzung.hoerbuchClient else { return }
        marken = (try? await abs.lesezeichen(id)) ?? marken
    }

    private func setzen() async {
        guard let id = player.hoerbuchItemId, let abs = sitzung.hoerbuchClient else { return }
        try? await abs.lesezeichenSetzen(id, zeit: player.zeit, titel: player.aktuellesKapitel?.title ?? "Lesezeichen")
        await laden()
    }

    private func loeschen(_ m: Lesezeichen) async {
        guard let abs = sitzung.hoerbuchClient else { return }
        try? await abs.lesezeichenLoeschen(m.libraryItemId, zeit: m.time)
        await laden()
    }
}

struct AirPlayKnopf: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let knopf = AVRoutePickerView()
        knopf.tintColor = .white
        knopf.activeTintColor = UIColor(Farben.blau)
        return knopf
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
