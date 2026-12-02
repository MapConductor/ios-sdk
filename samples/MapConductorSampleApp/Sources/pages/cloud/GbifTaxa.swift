import Foundation
import UIKit

/**
 Plain names and pictures for scientific names, so a bubble says
 "ハシブトガラス" with a crow beside it instead of "Corvus macrorhynchos".

 Names come from GBIF's public species API (the same backbone the occurrence
 records use). Pictures are the 128 px PNGs in Resources/gbif-icons, shared
 with react and android: one per family or order that is common in Japan in
 the GBIF data, falling back to one per class.
 */
enum GbifTaxa {
    struct Taxon {
        let scientificName: String
        /// In the device's language when GBIF has one, else English, else nil.
        let commonName: String?
        let icon: UIImage?
    }

    /// Families with their own picture, checked before the order.
    private static let familyIcons = [
        "Corvidae": "crow", "Passeridae": "sparrow", "Pycnonotidae": "bulbul", "Zosteropidae": "white-eye",
        "Hirundinidae": "swallow", "Paridae": "tit", "Motacillidae": "wagtail", "Sturnidae": "starling",
        "Fringillidae": "finch", "Emberizidae": "bunting", "Turdidae": "thrush", "Muscicapidae": "flycatcher",
        "Laridae": "gull", "Scolopacidae": "sandpiper", "Ardeidae": "heron", "Falconidae": "falcon",
        "Coccinellidae": "ladybird", "Lucanidae": "stag-beetle", "Formicidae": "ant", "Cicadidae": "cicada",
        "Cervidae": "deer", "Suidae": "boar", "Canidae": "fox",
    ]

    private static let orderIcons = [
        "Passeriformes": "songbird", "Anseriformes": "duck", "Charadriiformes": "plover", "Pelecaniformes": "heron",
        "Columbiformes": "pigeon", "Accipitriformes": "hawk", "Falconiformes": "falcon", "Suliformes": "cormorant",
        "Piciformes": "woodpecker", "Gruiformes": "coot", "Podicipediformes": "grebe", "Coraciiformes": "kingfisher",
        "Galliformes": "pheasant", "Cuculiformes": "cuckoo", "Procellariiformes": "shearwater", "Strigiformes": "owl",
        "Apodiformes": "swift", "Psittaciformes": "parakeet", "Gaviiformes": "loon",
        "Coleoptera": "beetle", "Hymenoptera": "bee", "Hemiptera": "bug", "Diptera": "fly", "Odonata": "dragonfly",
        "Orthoptera": "grasshopper", "Mantodea": "mantis", "Neuroptera": "lacewing", "Ephemeroptera": "mayfly",
        "Trichoptera": "caddisfly", "Blattodea": "cockroach",
        "Carnivora": "carnivore", "Artiodactyla": "deer", "Rodentia": "squirrel", "Lagomorpha": "hare",
        "Cetacea": "dolphin", "Primates": "monkey", "Chiroptera": "bat", "Eulipotyphla": "shrew",
    ]

    private static let classIcons = ["Aves": "bird", "Insecta": "insect", "Mammalia": "mammal"]

    /// Butterflies and moths look nothing alike; GBIF has no rank between them, so go by family.
    private static let butterflyFamilies: Set = [
        "Papilionidae", "Pieridae", "Lycaenidae", "Nymphalidae", "Hesperiidae", "Riodinidae",
    ]

    /// GBIF stores vernacular names under ISO 639-2 codes.
    private static let gbifLanguages = ["en": "eng", "ja": "jpn", "es": "spa", "de": "deu", "th": "tha", "hi": "hin"]

    private static func iconKey(cls: String?, order: String?, family: String?) -> String {
        if order == "Lepidoptera" {
            return family.map { butterflyFamilies.contains($0) } == true ? "butterfly" : "moth"
        }
        return family.flatMap { familyIcons[$0] }
            ?? order.flatMap { orderIcons[$0] }
            ?? cls.flatMap { classIcons[$0] }
            ?? "bird"
    }

    private static func icon(_ key: String) -> UIImage? {
        Bundle.main.path(forResource: key, ofType: "png", inDirectory: "gbif-icons").flatMap(UIImage.init(contentsOfFile:))
    }

    /**
     GBIF merges names from many checklists: "スズメ", "スズメ（雀）", "雀".
     Drop the bracketed glosses, then take the name most checklists agree on,
     the shorter one on a tie.
     */
    private static func pickName(_ names: [String]) -> String? {
        var counts: [String: Int] = [:]
        for name in names {
            let plain = name
                .replacingOccurrences(of: "[（(].*?[)）]", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !plain.isEmpty { counts[plain, default: 0] += 1 }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.count < $1.key.count }.first?.key
    }

    private struct Backbone {
        var cls: String?
        var order: String?
        var family: String?
        var names: [(language: String, name: String)] = []
    }

    private static let cache = BackboneCache()

    private actor BackboneCache {
        private var entries: [String: Task<Backbone, Never>] = [:]

        func entry(_ scientificName: String) -> Task<Backbone, Never> {
            if let hit = entries[scientificName] { return hit }
            let task = Task { (try? await GbifTaxa.lookup(scientificName)) ?? Backbone() }
            entries[scientificName] = task
            return task
        }
    }

    private static func get(_ url: String) async throws -> [String: Any] {
        guard let url = URL(string: url) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func lookup(_ scientificName: String) async throws -> Backbone {
        let name = scientificName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? scientificName
        let match = try await get("https://api.gbif.org/v1/species/match?name=\(name)")
        guard let usageKey = match["usageKey"] as? NSNumber else { return Backbone() }
        let vernacular = (try? await get("https://api.gbif.org/v1/species/\(usageKey)/vernacularNames?limit=300")) ?? [:]
        let results = vernacular["results"] as? [[String: Any]] ?? []
        return Backbone(
            cls: match["class"] as? String,
            order: match["order"] as? String,
            family: match["family"] as? String,
            names: results.compactMap { row in
                (row["vernacularName"] as? String).map { (language: row["language"] as? String ?? "", name: $0) }
            }
        )
    }

    /// Name and picture for a species; never fails, falling back to the class's picture.
    static func describe(_ scientificName: String, cls: String) async -> Taxon {
        let info = await cache.entry(scientificName).value
        let language = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
        func named(_ code: String) -> String? {
            pickName(info.names.filter { $0.language == code }.map(\.name))
        }
        return Taxon(
            scientificName: scientificName,
            commonName: named(gbifLanguages[language] ?? "eng") ?? named("eng"),
            icon: icon(iconKey(cls: info.cls ?? cls, order: info.order, family: info.family))
        )
    }
}
