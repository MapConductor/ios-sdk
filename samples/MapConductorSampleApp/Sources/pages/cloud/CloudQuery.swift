import FirebaseAppCheck
import FirebaseCore
import Foundation
import MapConductorGeoJSON

/**
 The little of the MapConductor cloud query protocol the GBIF page needs.

 The proxy (MapConductor/cloud-sdk, examples/cloudrun-for-bigquery) holds the
 BigQuery credentials and the policy; the page only says which cells, which
 taxon and which period. Requests are filters in MapLibre's expression form,
 so nothing here is BigQuery-specific.
 */
enum CloudQuery {
    /// [west, south, east, north]
    typealias BBox = [Double]

    struct Result {
        /// The cells as the proxy sent them, parsed for a GeoJSON layer.
        let features: [GeoJSONFeature]
        /// Every feature's properties, geometry or not. Rows grouped by an
        /// attribute rather than a cell have no geometry, which a GeoJSON
        /// parser drops.
        let rows: [[String: Any]]
        let bytesBilled: Double
        /// Metrics the proxy could only estimate (distinct counts from sketches).
        let approximate: [String]
    }

    struct Failure: LocalizedError {
        let code: String
        let message: String
        var errorDescription: String? { "\(code): \(message)" }
    }

    static var endpoint: String? { SampleConfig.cloudEndpoint }

    static func query(_ body: [String: Any]) async throws -> Result {
        guard let endpoint, let url = URL(string: "\(endpoint)/v1/query") else {
            throw Failure(code: "no_endpoint", message: "MC_CLOUD_ENDPOINT is not set")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if let token = try await appCheckToken() {
            request.setValue(token, forHTTPHeaderField: "x-firebase-appcheck")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let error = json["error"] as? [String: Any]
            throw Failure(
                code: error?["code"] as? String ?? "error",
                message: error?["message"] as? String ?? "HTTP \(status)"
            )
        }
        let raw = json["features"] as? [[String: Any]] ?? []
        let collection: [String: Any] = ["type": "FeatureCollection", "features": raw]
        let features = GeoJSONParser.parse(data: try JSONSerialization.data(withJSONObject: collection))
        let stats = json["stats"] as? [String: Any]
        let aggregate = json["aggregate"] as? [String: Any]
        return Result(
            features: features,
            rows: raw.map { $0["properties"] as? [String: Any] ?? [:] },
            bytesBilled: (stats?["bytesBilled"] as? NSNumber)?.doubleValue ?? 0,
            approximate: aggregate?["approximate"] as? [String] ?? []
        )
    }

    // MARK: - App Check

    /**
     A Firebase App Check token, or nil when Firebase is not configured (only
     a proxy run with `allowUnattested`, the local policy, accepts that).
     Firebase caches and refreshes the token.

     App Attest vouches for the app. It needs the App Attest capability on
     the app ID and the `com.apple.developer.devicecheck.appattest-environment`
     entitlement, which a team's development profile does not have by default.
     Until then -- and on the simulator, which cannot attest -- a debug build
     with MC_APPCHECK_DEBUG_TOKEN set uses that registered debug token.
     */
    private static func appCheckToken() async throws -> String? {
        guard await configureFirebase() else { return nil }
        return try await AppCheck.appCheck().token(forcingRefresh: false).token
    }

    @MainActor private static var configured: Bool?

    @MainActor private static func configureFirebase() -> Bool {
        if let configured { return configured }
        guard let apiKey = SampleConfig.firebaseApiKey,
              let appId = SampleConfig.firebaseAppId,
              let projectId = SampleConfig.firebaseProjectId,
              let senderId = SampleConfig.firebaseSenderId else {
            configured = false
            return false
        }
        // The factory has to be in place before the app is configured.
        AppCheck.setAppCheckProviderFactory(SampleAppCheckProviderFactory())
        let options = FirebaseOptions(googleAppID: appId, gcmSenderID: senderId)
        options.apiKey = apiKey
        options.projectID = projectId
        FirebaseApp.configure(options: options)
        configured = true
        return true
    }

    // MARK: - Geohash

    private static let base32 = Array("0123456789bcdefghjkmnpqrstuvwxyz")

    /// The rectangle a geohash names, as [west, south, east, north].
    static func geohashBounds(_ hash: String) -> BBox {
        var west = -180.0, east = 180.0, south = -90.0, north = 90.0
        var lon = true
        for ch in hash {
            guard let value = base32.firstIndex(of: ch) else { break }
            for bit in stride(from: 4, through: 0, by: -1) {
                let on = (value >> bit) & 1 == 1
                if lon {
                    let mid = (west + east) / 2
                    if on { west = mid } else { east = mid }
                } else {
                    let mid = (south + north) / 2
                    if on { south = mid } else { north = mid }
                }
                lon.toggle()
            }
        }
        return [west, south, east, north]
    }

    /// Width of a geohash cell in degrees: each character adds five bits, longitude first.
    private static func cellWidth(_ precision: Int) -> Double {
        360 / pow(2, (Double(precision * 5) / 2).rounded(.up))
    }

    /**
     The geohash precision whose cells come closest to `targetPoints` wide at
     this zoom (256 pt tiles). Widths step by 4× or 8×, so cells land within
     about a factor of three of the target.
     */
    static func geohashPrecision(zoom: Double, min: Int, max: Int, targetPoints: Double = 40) -> Int {
        let degreesPerPoint = 360 / 256 / pow(2, zoom)
        var best = min
        var bestError = Double.infinity
        for p in min...max {
            let error = abs(log(cellWidth(p) / degreesPerPoint / targetPoints))
            if error < bestError {
                best = p
                bestError = error
            }
        }
        return best
    }
}

private final class SampleAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        if let token = SampleConfig.appCheckDebugToken {
            // Where the debug provider looks for a token before making one up.
            setenv("FIRAAppCheckDebugToken", token, 1)
            return AppCheckDebugProvider(app: app)
        }
        #endif
        return AppAttestProvider(app: app)
    }
}
