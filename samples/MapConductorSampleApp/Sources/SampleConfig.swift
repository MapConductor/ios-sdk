import Foundation

enum SampleConfig {
    static var googleMapsApiKey: String? {
        let key = "GOOGLE_MAPS_API_KEY"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else {
            return nil
        }
        return value
    }

    static var mapboxAccessToken: String? {
        let key = "MAPBOX_ACCESS_TOKEN"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty else {
            return nil
        }
        return value
    }

    static var arcGISApiKey: String? {
        let key = "ARCGIS_API_KEY"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    static var hereAccessKeyId: String? {
        let key = "HERE_ACCESS_KEY_ID"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    static var hereAccessKeySecret: String? {
        let key = "HERE_ACCESS_KEY_SECRET"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    static var tomTomApiKey: String? {
        let key = "TOMTOM_API_KEY"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    static var mapTilerApiKey: String? {
        let key = "MapTilerAPIKey"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
    static var longdoApiKey: String? {
        let key = "LONGDO_API_KEY"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }

    /// The MapConductor query proxy the GBIF page asks (cloud-sdk's Cloud Run example).
    static var cloudEndpoint: String? { plain("MC_CLOUD_ENDPOINT") }
    /// The Firebase iOS app whose App Check tokens the proxy accepts. Public
    /// configuration, like GoogleService-Info.plist, not secrets.
    static var firebaseApiKey: String? { plain("MC_FIREBASE_API_KEY") }
    static var firebaseAppId: String? { plain("MC_FIREBASE_APP_ID") }
    static var firebaseProjectId: String? { plain("MC_FIREBASE_PROJECT_ID") }
    static var firebaseSenderId: String? { plain("MC_FIREBASE_SENDER_ID") }
    /// An App Check debug token registered for that app in the Firebase
    /// console. This one is a secret: it stands in for App Attest, so keep it
    /// to Secrets.xcconfig and development builds.
    static var appCheckDebugToken: String? { plain("MC_APPCHECK_DEBUG_TOKEN") }

    private static func plain(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !value.isEmpty,
              !value.contains("$(") else {
            return nil
        }
        return value
    }
}
