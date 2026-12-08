import Foundation

/**
 Two public archives from the PMTiles project's own examples, and a style for
 the vector one.

 Both are read straight from the server with HTTP Range requests; neither is
 downloaded whole. android-sdk's `PMTilesSamples` is the same.
 */
enum PMTilesSamples {
    /// Florence as a Protomaps basemap: MVT, zooms 0-15.
    static let vectorURL = "https://pmtiles.io/protomaps(vector)ODbL_firenze.pmtiles"

    /// USGS imagery of Mount Whitney: 512-px WebP tiles, zooms 8-15.
    static let rasterURL = "https://pmtiles.io/usgs-mt-whitney-8-15-webp-512.pmtiles"

    /// The feature's kind. Version 4 of the Protomaps schema calls it `kind`;
    /// this archive is version 3, which calls it `pmap:kind`.
    private static let kind = #"["coalesce", ["get", "kind"], ["get", "pmap:kind"]]"#

    private static let osmAttribution =
        #"&copy; <a href=\"https://www.openstreetmap.org/copyright\">OpenStreetMap</a> contributors"#

    /**
     A small style for the Protomaps basemap schema: land, water, parks,
     buildings, roads and place names. The source is a `pmtiles://` URL, the
     form MapLibre uses; the archive is read by the SDK itself.
     */
    static let vectorStyle = """
    {
      "version": 8,
      "glyphs": "https://protomaps.github.io/basemaps-assets/fonts/{fontstack}/{range}.pbf",
      "sources": {
        "protomaps": {
          "type": "vector",
          "url": "pmtiles://\(vectorURL)",
          "attribution": "\(osmAttribution)"
        }
      },
      "layers": [
        { "id": "background", "type": "background", "paint": { "background-color": "#e9e5dc" } },
        { "id": "earth", "type": "fill", "source": "protomaps", "source-layer": "earth",
          "paint": { "fill-color": "#f2efe9" } },
        { "id": "park", "type": "fill", "source": "protomaps", "source-layer": "landuse",
          "filter": ["in", \(kind), ["literal", ["park", "garden", "grass", "forest", "wood"]]],
          "paint": { "fill-color": "#cfe6bd" } },
        { "id": "water", "type": "fill", "source": "protomaps", "source-layer": "water",
          "paint": { "fill-color": "#9cc7e8" } },
        { "id": "buildings", "type": "fill", "source": "protomaps", "source-layer": "buildings",
          "minzoom": 13, "paint": { "fill-color": "#d9cfc1", "fill-outline-color": "#c4b8a8" } },
        { "id": "roads-minor", "type": "line", "source": "protomaps", "source-layer": "roads",
          "filter": ["in", \(kind), ["literal", ["minor_road", "medium_road", "path", "other"]]],
          "paint": { "line-color": "#ffffff", "line-width": ["interpolate", ["linear"], ["zoom"], 13, 0.5, 18, 6] } },
        { "id": "roads-major", "type": "line", "source": "protomaps", "source-layer": "roads",
          "filter": ["in", \(kind), ["literal", ["major_road", "highway"]]],
          "paint": { "line-color": "#f6c56f", "line-width": ["interpolate", ["linear"], ["zoom"], 10, 1, 18, 10] } },
        { "id": "places", "type": "symbol", "source": "protomaps", "source-layer": "places",
          "layout": {
            "text-field": ["get", "name"],
            "text-font": ["Noto Sans Regular"],
            "text-size": ["interpolate", ["linear"], ["zoom"], 10, 11, 16, 16]
          },
          "paint": { "text-color": "#333333", "text-halo-color": "#ffffff", "text-halo-width": 1.5 } }
      ]
    }
    """
}
