import AVFoundation
import CoreLocation
import UIKit
import WebKit

/// Native GPS and voice.
/// - While the app is on screen, it feeds positions to the web app (which draws the map and banner).
/// - During navigation it also follows the route itself and speaks the turns, so guidance keeps
///   going with the screen locked or another app (like music or Google Maps) in front.
@MainActor
final class LocationService: NSObject {
    static let shared = LocationService()
    weak var web: WKWebView?

    private let manager = CLLocationManager()
    private let voice = AVSpeechSynthesizer()
    private var onceIds: [Int] = []        // one-off "where am I?" requests from the page
    private var watchIds = Set<Int>()      // ongoing position watches from the page
    private var last: CLLocation?

    // The route being navigated (sent by the web app when you tap Start).
    private var navigating = false
    private var voiceOn = true
    private var pts: [CLLocationCoordinate2D] = []
    private var cum: [Double] = []          // distance along the route at each point, in metres
    private var steps: [(text: String, idx: Int)] = []
    private var cams: [(along: Double, average: Bool)] = [] // speed cameras on the route
    private var total = 0.0
    private var spoken = Set<String>()      // which announcements were already made
    private var offCount = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        voice.delegate = self
    }

    // MARK: Messages from the web app

    func handle(type: String, body: [String: Any]) {
        switch type {
        case "geoOnce":
            if let id = body["id"] as? Int { onceIds.append(id) }
            if let l = last, -l.timestamp.timeIntervalSinceNow < 10 { deliver(l) } else { startIfAllowed() }
        case "geoWatch":
            if let id = body["id"] as? Int { watchIds.insert(id) }
            startIfAllowed()
        case "geoClear":
            if let id = body["id"] as? Int { watchIds.remove(id) }
            stopIfIdle()
        case "navStart":
            startNav(body)
        case "navStop":
            stopNav()
        case "voice":
            voiceOn = body["on"] as? Bool ?? true
        default:
            break
        }
    }

    // MARK: GPS on/off

    private func startIfAllowed() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: failAll("Location permission was denied. Turn it on in Settings > Backstreet > Location.")
        default: manager.startUpdatingLocation()
        }
    }

    private func stopIfIdle() {
        if onceIds.isEmpty && watchIds.isEmpty && !navigating { manager.stopUpdatingLocation() }
    }

    /// Sends a position to every waiting request in the page (only while the app is on screen;
    /// the page is paused in the background anyway).
    private func deliver(_ l: CLLocation) {
        guard UIApplication.shared.applicationState == .active, let web else { return }
        let ids = onceIds + Array(watchIds)
        onceIds.removeAll()
        let c = l.coordinate
        for id in ids {
            web.evaluateJavaScript("window.__bsGeo && __bsGeo.ok(\(id), \(c.latitude), \(c.longitude), \(l.horizontalAccuracy))")
        }
    }

    private func failAll(_ message: String) {
        let ids = onceIds + Array(watchIds)
        onceIds.removeAll()
        for id in ids { web?.evaluateJavaScript("window.__bsGeo && __bsGeo.fail(\(id), 1, '\(message)')") }
    }

    // MARK: Navigation

    private func startNav(_ b: [String: Any]) {
        guard let p = b["pts"] as? [[Double]], let c = b["cum"] as? [Double],
              let s = b["steps"] as? [[String: Any]], p.count > 1, p.count == c.count else { return }
        pts = p.map { CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) }
        cum = c
        steps = s.compactMap { d in
            guard let t = d["text"] as? String, let i = d["idx"] as? Int, i < c.count else { return nil }
            return (t, i)
        }
        total = b["total"] as? Double ?? (c.last ?? 0)
        cams = (b["cams"] as? [[Double]] ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1] > 0.5) : nil }
        voiceOn = b["voice"] as? Bool ?? true
        let reroute = b["reroute"] as? Bool ?? false
        spoken.removeAll()
        offCount = 0
        navigating = true

        // Keep getting GPS with the screen off. Only allowed if "Location updates" is ticked under
        // Background Modes in Xcode; checking first stops the app crashing if it isn't.
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        if modes.contains("location") {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.pausesLocationUpdatesAutomatically = false
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        UIApplication.shared.isIdleTimerDisabled = true // keep the screen on while it's visible
        startIfAllowed()
        if !reroute, let first = steps.first { speak(first.text, key: "start") }
    }

    private func stopNav() {
        guard navigating else { return }
        navigating = false
        if manager.allowsBackgroundLocationUpdates { manager.allowsBackgroundLocationUpdates = false }
        manager.desiredAccuracy = kCLLocationAccuracyBest
        UIApplication.shared.isIdleTimerDisabled = false
        stopIfIdle()
    }

    /// Same logic as the web app: find where we are on the route and announce the next turn
    /// at about 300 m and again just before it.
    private func follow(_ l: CLLocation) {
        let (off, along) = project(l.coordinate)
        if off > 50 {
            offCount += 1
            // On screen, the web app reroutes by itself. In the background it can't, so say so once.
            if offCount >= 3 && UIApplication.shared.applicationState != .active {
                speak("You're off the route. Open Backstreet to reroute.", key: "off")
            }
            return
        }
        offCount = 0
        spoken.remove("off")

        // Speed camera ahead: warn once, about 300 m before it.
        if let cam = cams.first(where: { $0.along > along - 5 }) {
            let toCam = cam.along - along
            if toCam <= 300 && toCam > 60 {
                speak(cam.average ? "Average speed camera ahead" : "Speed camera ahead", key: "cam\(Int(cam.along))")
            }
        }

        let remain = total - along
        if remain < 25 {
            speak("You have arrived", key: "arrive")
            stopNav()
            return
        }
        guard let i = steps.firstIndex(where: { cum[$0.idx] > along + 8 }) ?? (steps.isEmpty ? nil : steps.count - 1) else { return }
        let step = steps[i], toGo = cum[step.idx] - along
        if toGo <= 320 && toGo > 120 { speak("In \(spokenDistance(toGo)), \(step.text)", key: "\(i)far") }
        if toGo <= 45 { speak(step.text, key: "\(i)now") }
    }

    /// How far a position is from the route (metres) and how far along the route it is.
    private func project(_ c: CLLocationCoordinate2D) -> (off: Double, along: Double) {
        let k = cos(c.latitude * .pi / 180)
        var best = Double.infinity, along = 0.0
        for i in 1..<pts.count {
            let ax = (pts[i - 1].longitude - c.longitude) * k, ay = pts[i - 1].latitude - c.latitude
            let dx = (pts[i].longitude - c.longitude) * k - ax, dy = pts[i].latitude - c.latitude - ay
            let len2 = dx * dx + dy * dy
            let t = len2 > 0 ? min(1, max(0, -(ax * dx + ay * dy) / len2)) : 0
            let d = hypot(ax + t * dx, ay + t * dy) * 111_320
            if d < best { best = d; along = cum[i - 1] + t * (cum[i] - cum[i - 1]) }
        }
        return (best, along)
    }

    private func spokenDistance(_ m: Double) -> String {
        m < 950 ? "\(Int((m / 50).rounded()) * 50) metres" : String(format: "%.1f kilometres", m / 1000)
    }

    // MARK: Voice

    private func speak(_ text: String, key: String) {
        guard !spoken.contains(key) else { return }
        spoken.insert(key)
        guard voiceOn else { return }
        // Lower any music while speaking, like other navigation apps.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-AU")
        voice.speak(utterance)
    }
}

extension LocationService: @preconcurrency CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if !onceIds.isEmpty || !watchIds.isEmpty || navigating { manager.startUpdatingLocation() }
        case .denied, .restricted:
            failAll("Location permission was denied. Turn it on in Settings > Backstreet > Location.")
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last, l.horizontalAccuracy >= 0 else { return }
        last = l
        deliver(l)
        if navigating { follow(l) }
        stopIfIdle()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied {
            failAll("Location permission was denied. Turn it on in Settings > Backstreet > Location.")
        }
    }
}

extension LocationService: @preconcurrency AVSpeechSynthesizerDelegate {
    /// Give the volume back to music once we've finished talking.
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if !synthesizer.isSpeaking {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
