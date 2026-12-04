import CoreLocation
import CoreMotion

/// GPS + baromètre pendant l'enregistrement, y compris écran verrouillé (iPhone et Apple Watch).
@MainActor
final class LocationRecorder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private var backgroundSession: CLBackgroundActivitySession?
    private var barometricAltitude: Double?

    /// Position + altitude barométrique si disponible.
    var onLocation: ((CLLocation, Double?) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        #if os(iOS)
        // Indisponible sur watchOS : la séance d'entraînement (HKWorkoutSession) garde déjà
        // les mises à jour de position actives.
        manager.pausesLocationUpdatesAutomatically = false
        #endif
    }

    var authorizationStatus: CLAuthorizationStatus { manager.authorizationStatus }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        // Permet de continuer en arrière-plan avec la simple autorisation
        // « Lorsque l'app est active », démarrée au premier plan (iOS 17).
        backgroundSession = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        #if os(iOS)
        manager.showsBackgroundLocationIndicator = true
        #endif
        manager.startUpdatingLocation()

        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let data, data.accuracy >= 0, data.accuracy <= 30 else { return }
                MainActor.assumeIsolated {
                    self?.barometricAltitude = data.altitude
                }
            }
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        altimeter.stopAbsoluteAltitudeUpdates()
        backgroundSession?.invalidate()
        backgroundSession = nil
        barometricAltitude = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations {
                onLocation?(location, barometricAltitude)
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            onAuthorizationChange?(manager.authorizationStatus)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Perte temporaire du signal : le GPS reprend tout seul.
    }
}
