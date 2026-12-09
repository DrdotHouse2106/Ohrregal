import Kern
import SwiftUI

/// Knopf im großen Player: Wiedergabe an Ohrregal auf dem Fernseher übergeben oder den Fernseher einrichten.
struct FernseherKnopf: View {
    @Environment(Player.self) private var player
    @State private var einrichtenOffen = false
    @State private var meldung: String?
    private var tv: Fernseher { .geteilt }

    var body: some View {
        Menu {
            if tv.geraete.isEmpty {
                Text("Kein Fernseher gefunden. Ohrregal auf dem Fernseher öffnen; iPhone und Fernseher müssen im selben WLAN sein.")
            }
            ForEach(tv.geraete) { g in
                Button("Auf „\(g.name)“ abspielen", systemImage: "play.tv") { Task { await abspielen(g) } }
            }
            // Läuft am Fernseher schon etwas (dort gestartet), lässt es sich auch so steuern.
            ForEach(tv.geraete) { g in
                Button("„\(g.name)“ fernbedienen", systemImage: "av.remote") { tv.fernbedienen(g) }
            }
            Button("Fernseher einrichten …", systemImage: "key") { einrichtenOffen = true }
        } label: {
            Image(systemName: "tv").font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Fernseher")
        .onAppear { tv.suchen() }
        .sheet(isPresented: $einrichtenOffen) { FernseherEinrichten() }
        .alert("Fernseher", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK") {}
        } message: {
            Text(meldung ?? "")
        }
    }

    private func abspielen(_ g: Fernseher.Geraet) async {
        guard let auftrag = player.uebergabe else { meldung = "Gerade läuft nichts."; return }
        do {
            try await player.abgeben()
            try await tv.sende(g, "/spielen", json: auftrag)
            // Erst jetzt gehört die Wiedergabe dem Fernseher; bis hierhin bleibt die Hörbuch-Sitzung am iPhone offen.
            player.abgegeben()
            tv.fernbedienen(g)
        } catch {
            meldung = "Die Übergabe hat nicht geklappt: \(error.deutsch) Am iPhone geht es an derselben Stelle weiter."
        }
    }
}

/// Das iPhone als Fernbedienung, solange die Wiedergabe am Fernseher läuft: zeigt, was dort spielt, steuert
/// Play/Pause, vor/zurück und die Stelle und holt die Wiedergabe wieder aufs iPhone.
/// Die Lautstärke bietet die TV-App nicht an; sie bleibt bei der Fernbedienung des Fernsehers.
struct Fernbedienung: View {
    @Environment(Player.self) private var player
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.client) private var client
    let geraet: Fernseher.Geraet
    @State private var ziehen: Double?
    @State private var meldung: String?
    @State private var holt = false
    private var tv: Fernseher { .geteilt }

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            Label("Läuft auf „\(geraet.name)“", systemImage: "tv").font(.headline).foregroundStyle(Farben.blau)
            if let s = tv.stand {
                Cover(url: cover(s), groesse: 220).shadow(color: .black.opacity(0.5), radius: 24, y: 10).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(s.titel).font(.title2.bold()).lineLimit(3).minimumScaleFactor(0.75).multilineTextAlignment(.center)
                    Text(s.untertitel).font(.title3).foregroundStyle(Farben.textGedaempft).lineLimit(1)
                    if let kapitel = s.kapitel { Text(kapitel).font(.subheadline).foregroundStyle(Farben.blau).lineLimit(1) }
                    if let rest = s.schlafenIn {
                        Label("Schlaf-Timer: noch \(Restzeit.text(rest))", systemImage: "moon.zzz.fill").font(.caption).foregroundStyle(Farben.textGedaempft)
                    }
                }
                if s.dauer > 0 { stelle(s) }
                HStack(spacing: 50) {
                    if s.art != "radio" {
                        Button { sende("zurueck") } label: {
                            Image(systemName: s.art == "hoerbuch" ? "gobackward.15" : "backward.fill").font(.title)
                        }
                        .accessibilityLabel(s.art == "hoerbuch" ? "15 Sekunden zurück" : "Vorheriger Titel")
                    }
                    Button { Task { await umschalten() } } label: {
                        Image(systemName: s.spielt ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 72))
                    }
                    .accessibilityLabel(s.spielt ? "Pause" : "Abspielen")
                    if s.art != "radio" {
                        Button { sende("weiter") } label: {
                            Image(systemName: s.art == "hoerbuch" ? "goforward.30" : "forward.fill").font(.title)
                        }
                        .accessibilityLabel(s.art == "hoerbuch" ? "30 Sekunden vor" : "Nächster Titel")
                    }
                }
                .foregroundStyle(Farben.text)
            } else {
                Text(tv.erreichbar ? "Am Fernseher läuft gerade nichts." : "Der Fernseher antwortet nicht. Ist Ohrregal dort noch geöffnet?")
                    .foregroundStyle(Farben.textGedaempft).multilineTextAlignment(.center).padding(.vertical, 40)
            }
            if let meldung { Text(meldung).font(.caption).foregroundStyle(.red).multilineTextAlignment(.center) }
            VStack(spacing: 12) {
                Button { Task { await zurueckholen() } } label: {
                    HStack {
                        if holt { ProgressView() }
                        Label("Aufs iPhone zurückholen", systemImage: "iphone.and.arrow.forward")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Farben.violett).disabled(holt || tv.stand == nil)
                Button("Fernbedienung schließen") { tv.loslassen() }.font(.subheadline).foregroundStyle(Farben.textGedaempft)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Farben.blau.opacity(0.35), Farben.hintergrund], startPoint: .top, endPoint: .bottom))
        .presentationDragIndicator(.visible)
    }

    /// Stelle im Titel bzw. Buch; verschieben geht nur, wenn die TV-App „springen“ kennt.
    private func stelle(_ s: Fernseher.Stand) -> some View {
        let jetzt = ziehen ?? min(s.position, s.dauer)
        return VStack(spacing: 4) {
            if tv.kann.contains("springen") {
                Slider(value: Binding(get: { jetzt }, set: { ziehen = $0 }), in: 0...max(s.dauer, 1), onEditingChanged: { laeuft in
                    if !laeuft, let ziel = ziehen {
                        sende("springen", ["position": ziel])
                        ziehen = nil
                    }
                })
                .accessibilityLabel("Stelle")
            } else {
                ProgressView(value: jetzt, total: max(s.dauer, 1)).tint(Farben.blau)
            }
            HStack {
                Text(dauerText(Int(jetzt)))
                Spacer()
                Text("-" + dauerText(Int(max(s.dauer - jetzt, 0))))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Farben.textGedaempft)
        }
    }

    /// Bilder schickt der Fernseher nicht mit (die Adressen enthalten Zugangsschlüssel); das iPhone baut sie selbst.
    private func cover(_ s: Fernseher.Stand) -> URL? {
        if s.art == "hoerbuch", let id = s.id { return sitzung.hoerbuchClient?.coverURL(id) }
        if s.liste.indices.contains(s.index) { return client.coverURL(s.liste[s.index].coverArt, groesse: 600) }
        return nil
    }

    private func sende(_ aktion: String, _ mehr: [String: Any] = [:]) {
        Task {
            do {
                try await tv.steuere(aktion, mehr)
                meldung = nil
            } catch {
                meldung = error.deutsch
            }
            await tv.aktualisieren()
        }
    }

    private func umschalten() async {
        do {
            try await tv.umschalten()
            meldung = nil
        } catch {
            meldung = error.deutsch
        }
        await tv.aktualisieren()
    }

    private func zurueckholen() async {
        holt = true
        defer { holt = false }
        do {
            var stand: Fernseher.Stand?
            if tv.kann.contains("stopp") {
                stand = try await tv.steuere("stopp")
            } else {
                // Ältere TV-App: Stand lesen und dort nur anhalten.
                await tv.aktualisieren()
                stand = tv.stand
                if stand?.spielt == true { try await tv.steuere("umschalten") }
            }
            guard let stand else { meldung = "Am Fernseher läuft nichts mehr."; return }
            tv.loslassen()
            await player.uebernimm(stand)
        } catch {
            meldung = "Zurückholen hat nicht geklappt: \(error.deutsch)"
        }
    }
}

/// Fernseher einrichten ohne Tippen: Die Zugänge gehen im Heimnetz an den Fernseher, dort „Übernehmen“ drücken.
struct FernseherEinrichten: View {
    @Environment(\.dismiss) private var schliessen
    @State private var laeuft: String?
    @State private var meldung: String?
    @State private var adresse = ""
    private var tv: Fernseher { .geteilt }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Ohrregal auf dem Fernseher öffnen. iPhone und Fernseher müssen im selben WLAN sein. Dann den Fernseher hier antippen und auf dem Fernseher „Übernehmen“ drücken.")
                        .font(.callout)
                }
                Section("Gefundene Fernseher") {
                    if tv.geraete.isEmpty {
                        HStack { ProgressView(); Text("Suche …").foregroundStyle(.secondary) }
                    }
                    ForEach(tv.geraete) { g in
                        Button { Task { await einrichten(g) } } label: {
                            HStack {
                                Label(g.name, systemImage: "tv")
                                Spacer()
                                if laeuft == g.id { ProgressView() }
                            }
                        }
                        .disabled(laeuft != nil)
                    }
                }
                Section {
                    TextField("z. B. 192.168.1.20", text: $adresse)
                        .keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Mit dieser Adresse verbinden") {
                        if let g = Fernseher.Geraet.manuell(adresse) { Task { await einrichten(g) } } else { meldung = "Bitte eine Adresse aus deinem Heimnetz eingeben, z. B. 192.168.1.20." }
                    }
                    .disabled(adresse.isEmpty || laeuft != nil)
                } header: {
                    Text("Fernseher nicht dabei?")
                } footer: {
                    Text("Die Adresse steht auf dem Fernseher auf der Anmeldeseite bzw. unter Einstellungen.")
                }
                if laeuft != nil {
                    Text("Jetzt auf dem Fernseher „Übernehmen“ drücken.").font(.headline)
                }
                if let meldung { Text(meldung) }
            }
            .navigationTitle("Fernseher einrichten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { schliessen() } }
            .onAppear { tv.suchen() }
        }
    }

    private func einrichten(_ g: Fernseher.Geraet) async {
        let z = Zugaenge.geladen()
        laeuft = g.id
        meldung = nil
        defer { laeuft = nil }
        do {
            try await tv.sende(g, "/einrichten", json: ["geraet": "Ohrregal auf dem iPhone (\(z.benutzer))",
                                                       "server": z.server, "benutzer": z.benutzer, "passwort": z.passwort,
                                                       "absServer": Adresse.aufbereiten(z.absServer)?.absoluteString ?? z.absServer, "absBenutzer": z.absBenutzer, "absPasswort": z.absPasswort],
                               warten: 95)
            meldung = "„\(g.name)“ ist eingerichtet."
        } catch {
            meldung = error.deutsch
        }
    }
}

/// QR-Code vom Fernseher („ohrregal://fernseher?ip=…&port=…&code=…“). Erst nachfragen, dann senden;
/// nur an Adressen im Heimnetz und verschlüsselt mit dem Code, den nur der echte Fernseher kennt.
struct FernseherAuftrag: Identifiable {
    let geraet: Fernseher.Geraet
    let code: String
    var id: String { geraet.id }
}

enum FernseherLink {
    /// Prüft den Link. Ungültig oder nicht im Heimnetz → Meldung, sonst ein Auftrag zur Rückfrage.
    static func pruefen(_ url: URL) -> Result<FernseherAuftrag, ServerFehler>? {
        guard url.scheme == "ohrregal", url.host == "fernseher" else { return nil }
        let werte = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func wert(_ n: String) -> String? { werte.first { $0.name == n }?.value }
        guard let ip = wert("ip"), let code = wert("code"), code.count >= 8 else { return .failure(ServerFehler("Der QR-Code ist ungültig.")) }
        guard let g = Fernseher.Geraet.manuell("\(ip):\(wert("port") ?? "47811")") else {
            return .failure(ServerFehler("Der QR-Code zeigt auf eine Adresse außerhalb deines Heimnetzes. Aus Sicherheitsgründen wird nichts gesendet."))
        }
        return .success(FernseherAuftrag(geraet: g, code: code))
    }

    @MainActor static func senden(_ a: FernseherAuftrag) async -> String {
        let z = Zugaenge.geladen()
        guard !z.server.isEmpty else { return "Bitte zuerst Ohrregal auf dem iPhone anmelden." }
        do {
            let paket = try Fernseher.verschluesseln(["geraet": "iPhone (QR-Code)",
                                                     "server": z.server, "benutzer": z.benutzer, "passwort": z.passwort,
                                                     "absServer": Adresse.aufbereiten(z.absServer)?.absoluteString ?? z.absServer,
                                                     "absBenutzer": z.absBenutzer, "absPasswort": z.absPasswort], code: a.code)
            try await Fernseher.geteilt.sende(a.geraet, "/einrichten", json: ["verschluesselt": paket], warten: 15)
            return "Der Fernseher ist eingerichtet."
        } catch {
            return error.deutsch
        }
    }
}
