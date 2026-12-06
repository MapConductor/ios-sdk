import Foundation
import MapConductorCore
import MapConductorPMTiles
import MapConductorVectorStyle
import MapConductorVectorTile
import UIKit

/**
 Puts the Florence archive on the map: handed to a map that draws a style
 itself, or rasterised here -- two stacked raster layers, ground and labels --
 for one that cannot.

 android's `VectorTileLayer` makes this choice inside the layer; on iOS there
 is no layer component between the two, so the page makes it, as the vector
 tile page does.

 It also keeps an area on the device -- an offline package for the vector
 archive, a small archive cut out of the remote one for the imagery -- and,
 in airplane mode, draws only what was kept. The area is chosen as on the
 offline page: two draggable markers mark its south-west and north-east
 corners, and the rest of the map is shaded.
 */
@MainActor
final class PMTilesPageViewModel: ObservableObject {
    /// Ground first, then the label overlays.
    @Published private(set) var layers: [RasterLayerState] = []
    @Published private(set) var message: String?
    @Published private(set) var status = "idle"

    /// The vector archive's area, kept on the device.
    @Published private(set) var offlinePackage: OfflinePackage?
    /// The imagery's area, cut out into an archive on the device.
    @Published private(set) var rasterOffline: URL?
    /// Only what is on the device is drawn.
    @Published var airplane = ProcessInfo.processInfo.arguments.contains("--pmtilesAirplane")
    @Published private(set) var progress: String?
    @Published var downloadMessage: String?

    /// The area to download: shown only while it is being chosen.
    @Published private(set) var selecting = false
    @Published private(set) var southWest = GeoPoint(latitude: 43.7550, longitude: 11.2350)
    @Published private(set) var northEast = GeoPoint(latitude: 43.7840, longitude: 11.2770)
    let mask: PolygonState
    let swMarker: MarkerState
    let neMarker: MarkerState

    private let storage: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first!
    private var packageDirectory: URL { storage.appendingPathComponent("pmtiles-offline-florence") }
    private var rasterFile: URL { storage.appendingPathComponent("pmtiles-offline-whitney.pmtiles") }

    init() {
        let sw = GeoPoint(latitude: 43.7550, longitude: 11.2350)
        let ne = GeoPoint(latitude: 43.7840, longitude: 11.2770)
        mask = PolygonState(
            points: OfflineMapPageViewModel.maskRing(sw, ne),
            holes: [OfflineMapPageViewModel.rectangle(sw, ne)],
            id: "pmtiles-mask",
            strokeColor: .clear,
            strokeWidth: 0,
            fillColor: UIColor.black.withAlphaComponent(0.5),
            zIndex: 10_000
        )
        swMarker = Self.corner("pmtiles-sw", "SW", UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1), sw)
        neMarker = Self.corner("pmtiles-ne", "NE", UIColor(red: 0.73, green: 0.11, blue: 0.11, alpha: 1), ne)
        offlinePackage = OfflinePackage.open(packageDirectory)
        rasterOffline = FileManager.default.fileExists(atPath: rasterFile.path) ? rasterFile : nil
        for marker in [swMarker, neMarker] {
            marker.onDrag = { [weak self] in self?.cornerMoved($0) }
            marker.onDragEnd = { [weak self] in self?.cornerMoved($0) }
        }
    }

    /// A draggable corner of the area to download.
    private static func corner(_ id: String, _ label: String, _ color: UIColor, _ position: GeoPoint) -> MarkerState {
        MarkerState(
            position: position,
            id: id,
            icon: DefaultMarkerIcon(fillColor: color, strokeColor: .white, label: label, labelTextColor: .white),
            clickable: false,
            draggable: true
        )
    }

    /// Shows the corners around `center`, about half the screen apart at `zoom`.
    func beginSelection(center: GeoPoint, zoom: Double) {
        let scale = pow(2.0, 13.0 - zoom)
        southWest = GeoPoint(latitude: center.latitude - 0.0155 * scale, longitude: center.longitude - 0.0225 * scale)
        northEast = GeoPoint(latitude: center.latitude + 0.0155 * scale, longitude: center.longitude + 0.0225 * scale)
        swMarker.position = southWest
        neMarker.position = northEast
        reshade()
        selecting = true
    }

    func cancelSelection() {
        selecting = false
    }

    private func cornerMoved(_ dragged: MarkerState) {
        let point = GeoPoint(latitude: dragged.position.latitude, longitude: dragged.position.longitude)
        if dragged.id == "pmtiles-sw" { southWest = point } else { northEast = point }
        reshade()
    }

    private func reshade() {
        mask.points = OfflineMapPageViewModel.maskRing(southWest, northEast)
        mask.holes = [OfflineMapPageViewModel.rectangle(southWest, northEast)]
    }

    /// The imagery to show: the cut-out archive when there is one; offline
    /// without one there is nothing to show.
    var rasterURL: String? {
        rasterOffline?.path ?? (airplane ? nil : PMTilesSamples.rasterURL)
    }

    /// What is on the device for `vector` (or the imagery).
    func kept(vector: Bool) -> String? {
        if vector {
            return offlinePackage.map { "on device: \($0.manifest.tiles) tiles, \($0.manifest.bytes / 1024) KB" }
        }
        guard let rasterOffline,
              let size = try? FileManager.default.attributesOfItem(atPath: rasterOffline.path)[.size] as? NSNumber
        else { return nil }
        return "on device: \(size.int64Value / 1024) KB"
    }

    /// Keeps the chosen area of the archive on screen.
    func download(vector: Bool) async {
        guard progress == nil else { return }
        let south = min(southWest.latitude, northEast.latitude)
        let north = max(southWest.latitude, northEast.latitude)
        let west = min(southWest.longitude, northEast.longitude)
        let east = max(southWest.longitude, northEast.longitude)
        progress = "starting"
        downloadMessage = nil
        do {
            if vector {
                offlinePackage = nil
                let directory = packageDirectory
                offlinePackage = try await OfflinePackageDownloader.download(
                    styleJSON: PMTilesSamples.vectorStyle,
                    bounds: OfflinePackage.Bounds(south: south, west: west, north: north, east: east),
                    minZoom: 0,
                    maxZoom: 15,
                    directory: directory,
                    onProgress: { [weak self] value in
                        Task { @MainActor in
                            if self?.progress != nil { self?.progress = "\(value)" }
                        }
                    }
                )
            } else {
                rasterOffline = nil
                let output = rasterFile
                try await PMTilesExtract.extract(
                    source: PMTilesSamples.rasterURL,
                    area: PMTilesWriter.Bounds(west: west, south: south, east: east, north: north),
                    minZoom: 8,
                    maxZoom: 15,
                    output: output,
                    onProgress: { [weak self] value in
                        Task { @MainActor in
                            if self?.progress != nil { self?.progress = "tiles \(value)" }
                        }
                    }
                )
                rasterOffline = output
            }
            selecting = false
        } catch {
            downloadMessage = "download failed: \(error)"
        }
        progress = nil
    }

    func clear(vector: Bool) {
        if vector {
            OfflinePackage.delete(packageDirectory)
            offlinePackage = nil
        } else {
            try? FileManager.default.removeItem(at: rasterFile)
            rasterOffline = nil
        }
    }

    private var key: String?
    private var handoff: VectorStyleHandoff?
    private var provider: VectorTileProvider?
    private let routeId = "sample-pmtiles-\(UUID().uuidString)"
    private var tileSize = VectorTileProvider.defaultTileSize
    private var groundGeneration = 0
    private var labelGeneration = 0
    private var credits: [AttributionRule] = []

    private var groundRoute: String { "\(routeId)-ground" }
    private var labelRoute: String { "\(routeId)-labels" }

    /**
     Shows the vector archive, or takes it away.

     - Parameters:
       - support: the selected map's way of drawing a style itself; nil
         rasterises
       - preferredTileSize: the tile size the selected map asks for, if it says
     */
    func show(vector: Bool, support: VectorStyleSupport?, preferredTileSize: Int?) async {
        let wanted: String
        // Keyed on the mode and the package too, so flipping either rebuilds
        // the layer and nothing lingers from a cache.
        let package = offlinePackage
        let online = !airplane
        let offlineKey = "\(online)-\(package?.manifest.createdAt ?? 0)"
        if !vector {
            wanted = "none"
        } else if let support {
            wanted = "direct-\(ObjectIdentifier(support).hashValue)-\(offlineKey)"
        } else {
            wanted = "raster-\(preferredTileSize ?? VectorTileProvider.defaultTileSize)-\(offlineKey)"
        }
        guard wanted != key else { return }
        dispose()
        key = wanted
        message = nil
        guard vector else { return }

        // A package carries the style it was made from, with the archive's
        // range written in.
        let styleJSON = package?.styleJSON ?? PMTilesSamples.vectorStyle
        if let support {
            // The map draws it; the archive is opened first, and its tiles
            // come from the local server -- or the package's, when there is one.
            handoff = VectorStyleHandoff(
                styleJSON: styleJSON,
                support: support,
                offlinePackage: package,
                online: online,
                onDiagnostics: { [weak self] list in
                    self?.message = list.first { $0.contains("PMTiles") } ?? list.first
                }
            )
            status = "direct"
            return
        }

        tileSize = preferredTileSize ?? VectorTileProvider.defaultTileSize
        status = "opening"
        let size = tileSize
        // With a package, nothing is kept between launches: what is drawn
        // offline is then only what the package holds.
        let cacheDirectory = package != nil ? nil : FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("vectortile")
        let fetcher = package.map { OfflinePackage.Fetcher(package: $0, online: online) }
        do {
            // Opening the provider opens the archive, which reads it.
            let created: VectorTileProvider = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try VectorTileProvider(
                            styleJSON: styleJSON,
                            tileSize: size,
                            assetCacheDirectory: cacheDirectory,
                            offlinePackage: fetcher
                        )
                    })
                }
            }
            guard key == wanted else {
                created.closeAsync()
                return
            }
            created.onGlyphsLoaded = { [weak self] in
                Task { @MainActor in self?.handOver(ground: false) }
            }
            created.onSourcesLoaded = { [weak self] in
                Task { @MainActor in self?.handOver(ground: true) }
            }
            provider = created
            let server = TileServerRegistry.get()
            server.register(routeId: groundRoute, provider: created.groundTiles)
            server.register(routeId: labelRoute, provider: created.labelTiles)
            credits = created.attributions().map { AttributionRule(attribution: $0) }
            layers = [groundState(), labelState()]
            status = "rasterised mode=\(created.renderMode)"
        } catch {
            guard key == wanted else { return }
            message = "\(error)"
            status = "failed"
        }
    }

    /// A tile drawn short of its glyphs or sources is replaced once they land:
    /// the new layer goes up beside the old one, which goes a moment later.
    private func handOver(ground: Bool) {
        guard provider != nil, layers.count >= 2 else { return }
        labelGeneration += 1
        var next = layers
        if ground {
            groundGeneration += 1
            next.insert(groundState(), at: 1)
        }
        next.append(labelState())
        layers = next
        let keepGround = groundGeneration
        let keepLabels = labelGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.provider != nil,
                  self.groundGeneration == keepGround, self.labelGeneration == keepLabels
            else { return }
            let grounds = self.layers.filter { $0.id.hasSuffix("-g\(keepGround)") && $0.id.contains("-ground-") }
            let labels = self.layers.filter { $0.id.hasSuffix("-l\(keepLabels)") }
            self.layers = grounds + labels
        }
    }

    private func groundState() -> RasterLayerState {
        RasterLayerState(
            source: .urlTemplate(
                template: TileServerRegistry.get().urlTemplate(
                    routeId: groundRoute, tileSize: tileSize, cacheKey: "g\(groundGeneration)"
                ),
                tileSize: tileSize,
                maxZoom: 22,
                attributionRules: credits
            ),
            zIndex: 0,
            id: "\(routeId)-ground-g\(groundGeneration)"
        )
    }

    private func labelState() -> RasterLayerState {
        RasterLayerState(
            source: .urlTemplate(
                template: TileServerRegistry.get().urlTemplate(
                    routeId: labelRoute, tileSize: tileSize, cacheKey: "l\(labelGeneration)"
                ),
                tileSize: tileSize,
                maxZoom: 22,
                attributionRules: credits
            ),
            zIndex: 1000 + labelGeneration,
            id: "\(routeId)-labels-l\(labelGeneration)"
        )
    }

    func dispose() {
        key = nil
        handoff?.dispose()
        handoff = nil
        let server = TileServerRegistry.get()
        server.unregister(routeId: groundRoute)
        server.unregister(routeId: labelRoute)
        provider?.closeAsync()
        provider = nil
        layers = []
        status = "idle"
    }
}
