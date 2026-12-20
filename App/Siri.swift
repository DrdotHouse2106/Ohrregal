import Intents
import Kern

/// „Hey Siri, spiel … in Ohrregal“ – auch in CarPlay, wo Apple Audio-Apps kein Suchfeld erlaubt.
/// Siri liefert, was gesucht ist (Name, Künstler, Album, Art); Ohrregal sucht selbst und spielt.
final class SiriAbspielen: NSObject, INPlayMediaIntentHandling {
    func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        // Aufgelöst wird erst beim Abspielen; Siri braucht hier nur ein Element.
        let name = Self.begriff(intent.mediaSearch)
        let element = INMediaItem(identifier: name.isEmpty ? "mix" : name, title: name.isEmpty ? "Mix" : name,
                                  type: intent.mediaSearch?.mediaType ?? .unknown, artwork: nil)
        return INPlayMediaMediaItemResolutionResult.successes(with: [element])
    }

    func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let gespielt = await Self.spielen(intent.mediaSearch)
        return INPlayMediaIntentResponse(code: gespielt ? .success : .failure, userActivity: nil)
    }

    static func begriff(_ s: INMediaSearch?) -> String {
        [s?.mediaName, s?.albumName, s?.artistName].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }

    /// Reihenfolge: Podcast/Hörbuch, wenn Siri das so verstanden hat; sonst Musik (Titel, Album, Künstler);
    /// findet die Musik nichts, noch einmal bei den Hörbüchern und Podcasts.
    @MainActor static func spielen(_ s: INMediaSearch?) async -> Bool {
        let player = geteilterPlayer, name = begriff(s), art = s?.mediaType ?? .unknown
        let hoerArten: [INMediaItemType] = [.audioBook, .podcastShow, .podcastEpisode, .podcastPlaylist, .podcastStation]
        if name.isEmpty {   // „Spiel Musik in Ohrregal“
            guard let c = geteilteSitzung.client, let t = try? await c.zufaelligeTitel(), !t.isEmpty else { return false }
            player.spiele(Mixe.bereinigt(t), quelle: "Siri")
            return true
        }
        if hoerArten.contains(art), await hoeren(name) { return true }
        if let c = geteilteSitzung.client, let e = try? await c.sucheUnscharf(name) {
            let einfach = { (x: String) in x.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
            let titel = e.song ?? [], alben = e.album ?? [], kuenstler = e.artist ?? []
            if art == .artist || (s?.mediaName == nil && s?.artistName != nil), let k = kuenstler.first {
                let t = await Mixe.radio(kuenstler: k.id, c)
                if !t.isEmpty { player.spiele(t, quelle: "Siri: \(k.name)"); return true }
            }
            if art == .album || s?.albumName != nil || !titel.contains(where: { einfach($0.title) == einfach(name) }),
               let a = alben.first, let lieder = (try? await c.album(a.id))?.song, !lieder.isEmpty {
                player.spiele(lieder, quelle: "Siri: \(a.name)")
                return true
            }
            if let t = titel.first {
                player.spiele(await Mixe.radio(ab: t, c), quelle: "Siri")
                return true
            }
            if let k = kuenstler.first {
                let t = await Mixe.radio(kuenstler: k.id, c)
                if !t.isEmpty { player.spiele(t, quelle: "Siri: \(k.name)"); return true }
            }
        }
        return !hoerArten.contains(art) ? await hoeren(name) : false
    }

    /// Hörbuch bzw. Podcast (dann die neueste Folge) aus Audiobookshelf.
    @MainActor private static func hoeren(_ name: String) async -> Bool {
        guard let abs = geteilteSitzung.hoerbuchClient else { return false }
        var treffer: [Hoerbuch] = []
        for b in (try? await abs.bibliotheken()) ?? [] { treffer += (try? await abs.suche(in: b.id, nach: name)) ?? [] }
        for b in (try? await abs.bibliotheken(typ: "podcast")) ?? [] { treffer += (try? await abs.suche(in: b.id, nach: name)) ?? [] }
        guard let h = treffer.first else { return false }
        if h.mediaType == "podcast" {
            guard let f = try? await abs.folgen(h.id).first else { return false }
            await geteilterPlayer.spiele(folge: f, podcast: h.id, podcastTitel: h.titel)
        } else {
            await geteilterPlayer.spiele(hoerbuch: h)
        }
        return true
    }
}
