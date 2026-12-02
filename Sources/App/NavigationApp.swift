import MapKit
import UIKit

/// The map app a lock-screen 导航 tap hands off to. Apple Maps accepts a bare
/// place name; the Chinese maps all require a lat/lng, so those resolve the
/// destination through MapKit first and fall back to Apple Maps if geocoding
/// fails or the app is not installed.
enum NavigationApp: String, CaseIterable, Identifiable {
    case apple, amap, baidu, qq

    var id: String { rawValue }

    var label: String {
        switch self {
        case .apple: return "Apple 地图"
        case .amap: return "高德地图"
        case .baidu: return "百度地图"
        case .qq: return "QQ 地图"
        }
    }

    /// URL scheme declared in LSApplicationQueriesSchemes; Apple is always
    /// present so it needs none.
    var scheme: String? {
        switch self {
        case .apple: return nil
        case .amap: return "iosamap"
        case .baidu: return "baidumap"
        case .qq: return "qqmap"
        }
    }

    var isInstalled: Bool {
        guard let scheme, let url = URL(string: "\(scheme)://") else { return true }
        return UIApplication.shared.canOpenURL(url)
    }

    /// MapKit in China already returns GCJ-02 coordinates, which is what all
    /// three third-party schemes expect, so no datum conversion is done.
    func navigationURL(name: String, coordinate: CLLocationCoordinate2D?) -> URL? {
        let point = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        switch self {
        case .apple:
            return PassMapsLink.navigationURL(destination: name)
        case .amap:
            guard let c = coordinate else { return nil }
            return URL(string: "iosamap://viewMap?sourceApplication=PassCard&action=NAVIGATE&poiname=\(point)&lat=\(c.latitude)&lon=\(c.longitude)&dev=0")
        case .baidu:
            guard let c = coordinate else { return nil }
            return URL(string: "baidumap://map/direction?destination=name:\(point)|latlng:\(c.latitude),\(c.longitude)&coord_type=gcj02&mode=driving&src=PassCard")
        case .qq:
            guard let c = coordinate else { return nil }
            return URL(string: "qqmap://map/routeplan?type=drive&to=\(point)&tocoord=\(c.latitude),\(c.longitude)&referer=PassCard")
        }
    }
}

enum NavigationLauncher {
    /// Resolve the destination to a coordinate only when the chosen app needs
    /// one, then open it; any failure drops back to Apple Maps by place name.
    @MainActor
    static func open(destination: String, app: NavigationApp) async {
        guard !destination.isEmpty else { return }
        let coordinate = app == .apple ? nil : await coordinate(for: destination)
        let url = (app.isInstalled ? app.navigationURL(name: destination, coordinate: coordinate) : nil)
            ?? PassMapsLink.navigationURL(destination: destination)
        guard let url else { return }
        // The bare open(_:) resolves to an async overload on this SDK; use the
        // explicit completion-handler form so it stays a fire-and-forget call.
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private static func coordinate(for place: String) async -> CLLocationCoordinate2D? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place
        let search = MKLocalSearch(request: request)
        // The completion-handler form is unambiguous across SDKs; the response
        // list is `mapItems` here (no `.items` member in this MapKit version).
        return await withCheckedContinuation { continuation in
            search.start { response, _ in
                continuation.resume(returning: response?.mapItems.first?.placemark.coordinate)
            }
        }
    }
}
