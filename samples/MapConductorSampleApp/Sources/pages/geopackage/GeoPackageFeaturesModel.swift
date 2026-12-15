import Foundation
import MapConductorGeoPackage

/**
 What the page's GeoPackage holds, and the `geopackage://` vector style that
 draws its feature tables -- given to a `VectorTileLayer`, which cuts the
 tables into vector tiles as the map asks for them, through each table's
 R-tree; only the tables the style draws are read.

 android-sdk's `featureStyle` in `GeoPackagePage` is the same style.
 */
@MainActor
final class GeoPackageFeaturesModel: ObservableObject {
    @Published private(set) var contents: [GeoPackageContent] = []
    @Published private(set) var featureTables: Set<String> = []
    @Published private(set) var message: String?

    /// How each of the sample's feature tables is drawn; any other table gets ``genericLayers``.
    private static let tableLayers: [String: [[String: Any]]] = [
        "waterarea": [["type": "fill", "paint": ["fill-color": "#4aa3df", "fill-opacity": 0.6]]],
        "building": [
            ["type": "fill", "paint": ["fill-color": "#f59e0b", "fill-opacity": 0.45]],
            ["type": "line", "paint": ["line-color": "#b45309", "line-width": 0.8]],
        ],
        "road": [[
            "type": "line",
            "layout": ["line-cap": "round", "line-join": "round"],
            "paint": [
                "line-color": "#ffffff",
                "line-width": ["interpolate", ["linear"], ["zoom"], 14, 0.8, 18, ["+", 2, ["coalesce", ["get", "rnkWidth"], 0]]],
            ],
        ]],
        "railway": [
            ["type": "line", "paint": ["line-color": "#1f2937", "line-width": 2]],
            ["type": "line", "paint": ["line-color": "#ffffff", "line-width": 1, "line-dasharray": [4, 4]]],
        ],
        // Drawn into the tiles, so between zoom levels it is scaled with
        // them (down to 0.71x): sized to stay readable there.
        "label": [[
            "type": "symbol",
            "minzoom": 15,
            "layout": ["text-field": ["get", "knj"], "text-font": ["NotoSansJP-Regular"], "text-size": 16],
            "paint": ["text-color": "#111827", "text-halo-color": "#ffffff", "text-halo-width": 2],
        ]],
    ]

    private static let genericLayers: [[String: Any]] = [
        ["type": "fill", "filter": ["==", "$type", "Polygon"], "paint": ["fill-color": "#8b5cf6", "fill-opacity": 0.4]],
        ["type": "line", "filter": ["==", "$type", "LineString"], "paint": ["line-color": "#8b5cf6", "line-width": 2]],
        ["type": "circle", "filter": ["==", "$type", "Point"], "paint": ["circle-color": "#8b5cf6", "circle-radius": 4]],
    ]

    private static let attribution =
        "<a href=\"https://github.com/gsi-cyberjapan/experimental_bvmap\">国土地理院ベクトルタイル提供実験</a>"

    /// A style drawing `tables` of the GeoPackage at `path`, a source layer each.
    static func style(path: String, tables: [String]) -> String {
        var layers: [[String: Any]] = []
        for table in tables {
            for (i, layer) in (tableLayers[table] ?? genericLayers).enumerated() {
                var named = layer
                named["id"] = "\(table)-\(i)"
                named["source"] = "gpkg"
                named["source-layer"] = table
                layers.append(named)
            }
        }
        let style: [String: Any] = [
            "version": 8,
            "glyphs": "https://gsi-cyberjapan.github.io/optimal_bvmap/glyphs/{fontstack}/{range}.pbf",
            "sources": ["gpkg": ["type": "vector", "url": "geopackage://\(path)", "attribution": attribution]],
            "layers": layers,
        ]
        let data = try! JSONSerialization.data(withJSONObject: style, options: [.withoutEscapingSlashes, .sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// What the file holds, from gpkg_contents: a few pages at the start of the file.
    func open(path: String) async {
        guard contents.isEmpty else { return }
        do {
            let (all, features) = try await Task.detached {
                let geoPackage = try GeoPackage.open(path)
                defer { geoPackage.close() }
                return (geoPackage.contents(), Set(geoPackage.featureTables().map(\.tableName)))
            }.value
            contents = all
            featureTables = features
        } catch {
            message = "the GeoPackage could not be opened: \(error)"
        }
    }
}
