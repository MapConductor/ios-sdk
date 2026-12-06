import Foundation
import MapConductorCore
import MapConductorVectorStyle
import MapConductorVectorTile

/**
 Puts the Florence archive on the map: handed to a map that draws a style
 itself, or rasterised here -- two stacked raster layers, ground and labels --
 for one that cannot.

 android's `VectorTileLayer` makes this choice inside the layer; on iOS there
 is no layer component between the two, so the page makes it, as the vector
 tile page does.
 */
@MainActor
final class PMTilesPageViewModel: ObservableObject {
    /// Ground first, then the label overlays.
    @Published private(set) var layers: [RasterLayerState] = []
    @Published private(set) var message: String?
    @Published private(set) var status = "idle"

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
        if !vector {
            wanted = "none"
        } else if let support {
            wanted = "direct-\(ObjectIdentifier(support).hashValue)"
        } else {
            wanted = "raster-\(preferredTileSize ?? VectorTileProvider.defaultTileSize)"
        }
        guard wanted != key else { return }
        dispose()
        key = wanted
        message = nil
        guard vector else { return }

        if let support {
            // The map draws it; the archive is opened first, and its tiles
            // come from the local server.
            handoff = VectorStyleHandoff(
                styleJSON: PMTilesSamples.vectorStyle,
                support: support,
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
        let cacheDirectory = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("vectortile")
        do {
            // Opening the provider opens the archive, which reads it.
            let created: VectorTileProvider = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try VectorTileProvider(
                            styleJSON: PMTilesSamples.vectorStyle,
                            tileSize: size,
                            assetCacheDirectory: cacheDirectory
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
