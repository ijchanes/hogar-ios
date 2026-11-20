import AVFoundation
import SwiftUI
import UIKit
import Vision

/// Modo pared (2026-11-07, v0.23): el iPad Pro 12,9" (A2014) fijo en la pared de Terralta, horizontal, enchufado y por
/// Wi-Fi. En un iPad la app entra sola en este modo (Ajustes → Pared lo apaga): menú lateral, inicio en 3 columnas,
/// pantalla siempre encendida que se atenúa sola y despierta con la cámara frontal, vuelta al inicio tras 5 min sin
/// tocar y reporte de batería/estado a HA (script hogar_pared_estado → sensor.pared_bateria; un Shelly en la caja de la
/// pared corta la carga entre 30 y 80 %, ver hogar_paquete.panel_pared()).
/// En el iPad no se usan geocerca, Auto Q6, Live Activities ni avisos push: el panel no es una persona.
enum Pared {
    static var esIPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static var activo: Bool { esIPad && !UserDefaults.standard.bool(forKey: "pared.apagado") }
}

/// Estado de la pantalla del panel: despierta (brillo de día o de noche) o en reposo (reloj grande, casi sin brillo).
@MainActor @Observable
final class ControlPared {
    static let shared = ControlPared()
    enum Estado: String { case despierta, reposo }

    private(set) var estado: Estado = .despierta
    /// Sube cada vez que hay que volver al inicio y cerrar todo (5 min sin tocar): la vista raíz se recrea con este id.
    private(set) var reinicio = 0
    private(set) var camaraActiva = false
    private(set) var ultimaPresencia = Date()
    private(set) var ultimoToque = Date()
    @ObservationIgnored private var volvioAlInicio = true
    @ObservationIgnored private var reloj: Task<Void, Never>?
    @ObservationIgnored private var ultimoReporte = Date.distantPast
    @ObservationIgnored private weak var casa: Casa?
    @ObservationIgnored private let detector = DetectorPresencia()

    // Preferencias (Ajustes → Pared). Brillos 0…1; minutos sin nadie hasta el reposo
    // (las mismas claves que usa AjustesPared con @AppStorage)
    private static func pref(_ k: String, _ d: Double) -> Double { UserDefaults.standard.object(forKey: k) as? Double ?? d }
    var brilloDia: Double { Self.pref("pared.brillo.dia", 0.75) }
    var brilloNoche: Double { Self.pref("pared.brillo.noche", 0.30) }
    var brilloReposo: Double { Self.pref("pared.brillo.reposo", 0.02) }
    var minutosReposo: Double { Self.pref("pared.reposo.min", 2) }
    var minutosInicio: Double { Self.pref("pared.inicio.min", 5) }
    var usarCamara: Bool {
        get { UserDefaults.standard.object(forKey: "pared.camara") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pared.camara") }
    }

    /// Noche = el sol bajo el horizonte (sun.sun de HA); sin dato, por la hora.
    var esNoche: Bool {
        if let s = casa?.e("sun.sun")?.estado { return s == "below_horizon" }
        let h = Calendar.current.component(.hour, from: .now)
        return h >= 21 || h < 7
    }

    func arrancar(_ casa: Casa) {
        self.casa = casa
        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in ControlPared.shared.reportar(forzar: true) }
        }
        detector.alDetectar = { motivo in
            Task { @MainActor in ControlPared.shared.presencia(motivo) }
        }
        primerPlano(true)
    }

    /// La app vuelve o sale del primer plano: la cámara y el reloj solo corren con la app a la vista.
    func primerPlano(_ si: Bool) {
        reloj?.cancel()
        guard si, casa != nil else { detector.detener(); camaraActiva = false; return }
        UIApplication.shared.isIdleTimerDisabled = true
        despertar()
        if usarCamara { Task { camaraActiva = await detector.arrancar() } }
        reloj = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.tic()
            }
        }
    }

    /// Aplica al instante un cambio de Ajustes → Pared (brillos)
    func preferenciasCambiaron() { despertar() }

    func cambiarCamara(_ si: Bool) {
        usarCamara = si
        if si { Task { camaraActiva = await detector.arrancar() } } else { detector.detener(); camaraActiva = false }
    }

    /// Un toque en cualquier parte (reconocedor en la ventana, no le quita el toque a nadie).
    func toque() {
        ultimoToque = .now
        volvioAlInicio = false
        presencia("toque")
    }

    func presencia(_ motivo: String) {
        ultimaPresencia = .now
        if estado == .reposo { despertar() }
    }

    func despertar() {
        estado = .despierta
        Actividad.shared.app = true   // cámaras y fichas vuelven a refrescarse
        aplicarBrillo()
        reportar(forzar: true)
    }

    private func dormir() {
        estado = .reposo
        Actividad.shared.app = false   // pausa cámaras, JS de las fichas y la actividad mientras nadie mira
        aplicarBrillo()
        reportar(forzar: true)
    }

    private func tic() {
        UIApplication.shared.isIdleTimerDisabled = true   // por si algo (video de una cámara) lo devolvió a false
        let ahora = Date.now
        if estado == .despierta, ahora.timeIntervalSince(max(ultimaPresencia, ultimoToque)) > minutosReposo * 60 { dormir() }
        if !volvioAlInicio, ahora.timeIntervalSince(ultimoToque) > minutosInicio * 60 {
            volvioAlInicio = true
            reinicio += 1
        }
        if estado == .despierta { aplicarBrillo() }   // de día a noche sin tocar nada
        reportar(forzar: false)
    }

    private func aplicarBrillo() {
        let b = estado == .reposo ? brilloReposo : (esNoche ? brilloNoche : brilloDia)
        guard let pantalla = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        if abs(pantalla.brightness - b) > 0.01 { pantalla.brightness = b }
    }

    /// Batería, carga y pantalla → HA cada 5 min (o al cambiar algo): script hogar_pared_estado → sensor.pared_bateria.
    func reportar(forzar: Bool) {
        // el estado del iPad vive en Terralta (script y sensores solo allá): mirando Marbella no se reporta
        guard let casa, casa.fase == .conectada, casa.sitio == .terralta else { return }
        guard forzar || Date.now.timeIntervalSince(ultimoReporte) > 300 else { return }
        ultimoReporte = .now
        let d = UIDevice.current
        let carga: String = switch d.batteryState {
        case .charging: "cargando"
        case .full: "llena"
        case .unplugged: "desenchufado"
        default: "desconocido"
        }
        let pantalla = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.brightness ?? 0
        casa.servicio("script", "hogar_pared_estado", datos: [
            // 1.0.4: sin lectura (iOS da −1 / «unknown» con la app en segundo plano) = −1, y HA conserva la última real; antes
            // salía 0 % y la atención avisaba «Pila baja · Pared (0 %)» sin serlo
            "bateria": d.batteryLevel < 0 || d.batteryState == .unknown ? -1 : Int((d.batteryLevel * 100).rounded()),
            "carga": carga, "pantalla": estado.rawValue,
            "brillo": Int((pantalla * 100).rounded()), "camara": camaraActiva,
            "presencia_hace": Int(Date.now.timeIntervalSince(ultimaPresencia)),
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"])
    }
}

/// Presencia por la cámara frontal (pedido del dueño: despertar al acercarse). 3 cuadros/s en baja resolución (0.25: menos carga en el A12X):
/// movimiento = celdas de una grilla de 32×24 que cambian (descontado el cambio de brillo general, p. ej. al prender una
/// luz o al ajustar la exposición) + una cara (Vision) cada ~1 s. Las imágenes nunca salen del iPad ni se guardan.
final class DetectorPresencia: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var alDetectar: (@Sendable (String) -> Void)?
    private let sesion = AVCaptureSession()
    private let cola = DispatchQueue(label: "cl.terralta.hogar.pared.camara")
    private var configurada = false
    private var previo: [Int] = []
    private var ultimoCuadro: CFTimeInterval = 0
    private var ultimaCara: CFTimeInterval = 0
    private static let cols = 32, filas = 24

    func arrancar() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        default: return false
        }
        return await withCheckedContinuation { c in
            cola.async {
                if !self.configurada { self.configurada = self.configurar() }
                if self.configurada, !self.sesion.isRunning { self.sesion.startRunning() }
                c.resume(returning: self.configurada)
            }
        }
    }

    func detener() {
        cola.async { if self.sesion.isRunning { self.sesion.stopRunning() } ; self.previo = [] }
    }

    private func configurar() -> Bool {
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let entrada = try? AVCaptureDeviceInput(device: cam) else { return false }
        sesion.beginConfiguration()
        sesion.sessionPreset = .low
        guard sesion.canAddInput(entrada) else { sesion.commitConfiguration(); return false }
        sesion.addInput(entrada)
        let salida = AVCaptureVideoDataOutput()
        salida.alwaysDiscardsLateVideoFrames = true
        salida.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        salida.setSampleBufferDelegate(self, queue: cola)
        guard sesion.canAddOutput(salida) else { sesion.commitConfiguration(); return false }
        sesion.addOutput(salida)
        sesion.commitConfiguration()
        if (try? cam.lockForConfiguration()) != nil {   // pocos cuadros: menos CPU y calor
            cam.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 3)
            cam.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 3)
            cam.unlockForConfiguration()
        }
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let t = CACurrentMediaTime()
        guard t - ultimoCuadro > 0.3, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        ultimoCuadro = t
        if movimiento(pb) { alDetectar?("movimiento") }
        if t - ultimaCara > 1.5 {
            ultimaCara = t
            let pedido = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up).perform([pedido])
            if let r = pedido.results, !r.isEmpty { alDetectar?("cara") }
        }
    }

    /// Luminancia media por celda; cuenta las celdas que cambian más de 18 niveles respecto del cuadro anterior
    /// (restando el cambio medio de todo el cuadro). Movimiento = más del 4 % de las celdas.
    private func movimiento(_ pb: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return false }
        let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let fila = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let y = base.assumingMemoryBound(to: UInt8.self)
        let C = Self.cols, F = Self.filas
        var celdas = [Int](repeating: 0, count: C * F)
        for cy in 0..<F {
            for cx in 0..<C {   // 4 muestras por celda alcanzan para una luminancia media
                let x0 = cx * w / C, y0 = cy * h / F, dx = max(1, w / C / 2), dy = max(1, h / F / 2)
                var s = 0
                for (px, py) in [(x0, y0), (x0 + dx, y0), (x0, y0 + dy), (x0 + dx, y0 + dy)] {
                    s += Int(y[min(py, h - 1) * fila + min(px, w - 1)])
                }
                celdas[cy * C + cx] = s / 4
            }
        }
        defer { previo = celdas }
        guard previo.count == celdas.count else { return false }
        let medio = zip(celdas, previo).reduce(0) { $0 + ($1.0 - $1.1) } / celdas.count
        let cambian = zip(celdas, previo).filter { abs($0.0 - $0.1 - medio) > 18 }.count
        return Double(cambian) / Double(celdas.count) > 0.04
    }
}

/// Cualquier toque en la ventana avisa a ControlPared, sin quitárselo a los botones ni al desplazamiento.
final class ToqueGlobal: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var alTocar: (() -> Void)?
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // dónde se tocó (en la ventana): lo que se abre desde adentro del panel lateral se apila ahí (0.77)
        if let p = touches.first?.location(in: nil) { MainActor.assumeIsolated { PanelLateral.shared.ultimoToque = p } }
        alTocar?()
        state = .failed
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otro: UIGestureRecognizer) -> Bool { true }
}

/// Instala ToqueGlobal en la ventana que contiene la vista (una sola vez).
struct InstaladorToques: UIViewRepresentable {
    final class Vista: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let w = window, !(w.gestureRecognizers ?? []).contains(where: { $0 is ToqueGlobal }) else { return }
            let g = ToqueGlobal(target: nil, action: nil)
            g.alTocar = { Task { @MainActor in ControlPared.shared.toque() } }
            w.addGestureRecognizer(g)
        }
    }
    func makeUIView(context: Context) -> Vista { let v = Vista(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: Vista, context: Context) {}
}
