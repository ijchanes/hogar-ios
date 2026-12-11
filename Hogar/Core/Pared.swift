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
    /// 1.24.0: sensores del iPad montado en el velador Master → HAOS (luz ambiente, movimiento/cara, estado térmico)
    private(set) var luzLux: Double?
    private(set) var movimientoActivo = false
    private(set) var caraActiva = false
    /// 1.51.2 (dueño: «la vi prendida mucho rato… ¿se puede ajustar el umbral?»): diagnóstico del detector. `cambioVivo` = % de
    /// la imagen que cambia ahora (cada ~0,5 s), `luzGlobalViva` = salto de brillo de todo el cuadro; `ultimoDisparo` = lo que
    /// causó el último movimiento (también va a HA: disparo_pct, disparo_luz)
    private(set) var cambioVivo: Double = 0
    private(set) var luzGlobalViva: Double = 0
    private(set) var ultimoDisparoPct: Double?
    private(set) var ultimoDisparoLuz: Double?
    private(set) var ultimoDisparoT: Date?
    @ObservationIgnored private var volvioAlInicio = true
    @ObservationIgnored private var reloj: Task<Void, Never>?
    @ObservationIgnored private var ultimoReporte = Date.distantPast
    @ObservationIgnored private var ultimoNivelBateria = -1
    @ObservationIgnored private var ultimaLuzReportada: Double?
    @ObservationIgnored private var ultimoReporteLuz = Date.distantPast
    @ObservationIgnored private var arrancandoCamara = false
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
    /// alta (como hasta 1.51.1: un cuadro con > 4 % de la imagen) · media (por omisión) · baja; ver DetectorPresencia.parametros
    var sensibilidad: String { UserDefaults.standard.string(forKey: "pared.sensibilidad") ?? "media" }
    func cambiarSensibilidad(_ s: String) {
        UserDefaults.standard.set(s, forKey: "pared.sensibilidad")
        detector.ajustar(s)
    }
    func medir(_ pct: Double, _ luz: Double) { cambioVivo = pct; luzGlobalViva = luz }
    func disparo(_ pct: Double, _ luz: Double) {
        ultimoDisparoPct = pct; ultimoDisparoLuz = luz; ultimoDisparoT = .now
    }
    /// 1.61.0 (dueño: «dame control total; cuando me acerco se prende sola… la foto la veo menos de un segundo»): qué despierta
    /// la pantalla en reposo. saludo (por omisión) = la mano abierta frente a la cámara; acercarse = como hasta 1.60 (movimiento
    /// o cara); toque = solo tocarla. El timbre despierta siempre.
    var modoDespertar: String {
        get { UserDefaults.standard.string(forKey: "pared.despertar") ?? "saludo" }
        set { UserDefaults.standard.set(newValue, forKey: "pared.despertar"); detector.modoSaludo(newValue == "saludo") }
    }
    /// brillo del reposo con fotos (de día; de 23:30 al amanecer manda el reposo de noche —la casa a oscuras o el reloj rojo— con brilloReposo)
    var brilloFotos: Double { Self.pref("pared.brillo.fotos", 0.45) }
    private(set) var ultimoSaludo = Date.distantPast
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

    /// 1.24.2: pausa la cámara frontal (Vision 3 fps) mientras la casa duerme, está vacía o en modo Cerrada
    /// para bajar ~40 % el consumo en reposo y reducir los ciclos de batería. La pantalla sigue despertando al tocarla.
    var debePausarCamara: Bool {
        guard let casa, casa.sitio == .terralta else { return false }
        if casa.e("binary_sensor.casa_durmiendo")?.estado == "on" { return true }
        if casa.e("input_select.casa_modo")?.estado == "Cerrada" { return true }
        if let s = casa.e("sensor.personas_en_casa")?.estado, let n = Int(s), n == 0 { return true }
        return false
    }

    private func sincronizarCamara() {
        let quiere = usarCamara && !debePausarCamara
        if quiere {
            guard !camaraActiva, !arrancandoCamara else { return }
            arrancandoCamara = true
            Task {
                let ok = await detector.arrancar()
                arrancandoCamara = false
                if usarCamara && !debePausarCamara {
                    camaraActiva = ok
                } else if ok {
                    detector.detener()
                    camaraActiva = false
                }
            }
        } else if camaraActiva {
            detector.detener()
            camaraActiva = false
            movimientoActivo = false
            caraActiva = false
        }
    }

    func arrancar(_ casa: Casa) {
        self.casa = casa
        UIDevice.current.isBatteryMonitoringEnabled = true
        NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in ControlPared.shared.reportar(forzar: true) }
        }
        NotificationCenter.default.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in ControlPared.shared.cambioBateria() }
        }
        detector.ajustar(sensibilidad)
        detector.modoSaludo(modoDespertar == "saludo")
        detector.alMedir = { pct, luz in
            Task { @MainActor in ControlPared.shared.medir(pct, luz) }
        }
        detector.alDisparo = { pct, luz in
            Task { @MainActor in ControlPared.shared.disparo(pct, luz) }
        }
        detector.alDetectar = { motivo in
            Task { @MainActor in ControlPared.shared.presencia(motivo) }
        }
        detector.alMedirLuz = { lx in
            Task { @MainActor in ControlPared.shared.actualizarLuz(lx) }
        }
        primerPlano(true)
    }

    private func cambioBateria() {
        let lvl = UIDevice.current.batteryLevel
        guard lvl >= 0 else { return }
        let pct = Int((lvl * 100).rounded())
        // reportar de inmediato en cada paso real (UIDevice reporta en saltos de 5 %) o al cruzar pisos/techos críticos
        if ultimoNivelBateria < 0 || abs(pct - ultimoNivelBateria) >= 2 || pct <= 25 || pct >= 95 {
            reportar(forzar: true)
        }
    }

    private func actualizarLuz(_ lx: Double) {
        luzLux = lx
        let ahora = Date.now
        guard ahora.timeIntervalSince(ultimoReporteLuz) >= 30 else { return }
        let prev = ultimaLuzReportada ?? -1
        let cambioGrande = prev < 0 || (abs(lx - prev) >= 5 && abs(lx - prev) / max(prev, 1) >= 0.25)
            || (prev >= 5 && lx < 3) || (prev < 3 && lx >= 5)
        if cambioGrande {
            ultimoReporteLuz = ahora
            reportar(forzar: true)
        }
    }

    /// La app vuelve o sale del primer plano: la cámara y el reloj solo corren con la app a la vista.
    func primerPlano(_ si: Bool) {
        reloj?.cancel()
        guard si, casa != nil else { detector.detener(); camaraActiva = false; return }
        UIApplication.shared.isIdleTimerDisabled = true
        despertar()
        sincronizarCamara()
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
        sincronizarCamara()
    }

    /// Un toque en cualquier parte (reconocedor en la ventana, no le quita el toque a nadie).
    func toque() {
        ultimoToque = .now
        volvioAlInicio = false
        presencia("toque")
    }

    func presencia(_ motivo: String) {
        ultimaPresencia = .now
        let eraActivo = movimientoActivo
        if motivo == "movimiento" || motivo == "cara" || motivo == "toque" {
            movimientoActivo = true
            if motivo == "cara" { caraActiva = true }
        }
        if motivo == "saludo" { ultimoSaludo = .now }
        if estado == .reposo {
            let despierta: Bool = switch modoDespertar {
            case "acercarse": true
            case "toque": motivo == "toque" || motivo == "timbre"
            default: motivo == "saludo" || motivo == "toque" || motivo == "timbre"
            }
            if despierta { despertar() }
        } else if !eraActivo && movimientoActivo {
            reportar(forzar: true)
        }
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
        if movimientoActivo, ahora.timeIntervalSince(ultimaPresencia) > 60 {
            movimientoActivo = false
            caraActiva = false
            reportar(forzar: true)
        }
        // 1.61.0: con «saludo» o «toque» la gente que pasa no mantiene la pantalla despierta; solo tocarla o saludar
        let ultimaUso = modoDespertar == "acercarse" ? max(ultimaPresencia, ultimoToque) : max(ultimoSaludo, ultimoToque)
        if estado == .despierta, ahora.timeIntervalSince(ultimaUso) > minutosReposo * 60 { dormir() }
        if !volvioAlInicio, ahora.timeIntervalSince(ultimoToque) > minutosInicio * 60 {
            volvioAlInicio = true
            reinicio += 1
        }
        // de día a noche sin tocar nada; 1.64.0: también en reposo (las fotos siguen la luz de la pieza y la presencia)
        if let casa, casa.sitio == .terralta, casa.e(Self.presenciaPieza) == nil { Task { await casa.suscribirExtra([Self.presenciaPieza]) } }
        aplicarBrillo()
        sincronizarCamara()
        reportar(forzar: false)
    }

    private func aplicarBrillo() {
        // 1.61.0: el reposo con fotos se ve (antes todo reposo bajaba al 2 % y la foto casi no se veía); noche oscura = brilloReposo
        let fotos = estado == .reposo && (UserDefaults.standard.string(forKey: "pared.reposo.estilo") ?? "cuadro") == "cuadro"
            && casa.map { !esNocheOscura($0) } ?? true
        let b = estado == .reposo ? (fotos ? brilloFotosAhora : brilloReposo) : (esNoche ? brilloNoche : brilloDia)
        guard let pantalla = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen else { return }
        if abs(pantalla.brightness - b) > 0.01 { pantalla.brightness = b }
    }

    /// 1.64.0 (dueño: «el brillo del iPad en modo foto debiera seguir la luz del día y si hay alguien en la pieza subirla»):
    /// `brilloFotos` pasa a ser el techo. La luz de la pieza (lux que estima la cámara: ~0 a oscuras, ~120 con lámparas, más
    /// con sol) escala en logaritmo entre un piso de 6 % y ese techo; sin cámara, la elevación del sol. Con alguien en la
    /// pieza (su sensor de presencia en HA o movimiento frente a la cámara en el último minuto) sube un tramo, hasta el
    /// brillo de día. Cambia suave: el `tic` lo reaplica cada 5 s y solo se mueve si difiere en más de 1 %.
    var brilloFotosAhora: Double {
        let piso = 0.06, techo = max(brilloFotos, piso)
        let f: Double
        if let lx = luzLux { f = min(1, max(0, log10(1 + lx) / log10(1 + 300))) }
        else if let el = casa?.e("sun.sun")?.num("elevation") { f = min(1, max(0, (el + 4) / 34)) }
        else { f = esNoche ? 0.2 : 0.8 }
        var b = piso + (techo - piso) * f
        if alguienEnLaPieza { b = min(max(brilloDia, techo), b + 0.25) }
        return b
    }

    /// Presencia en la pieza del iPad (Terralta: el Master) o movimiento frente a la cámara
    var alguienEnLaPieza: Bool {
        if movimientoActivo { return true }
        guard let casa, casa.sitio == .terralta else { return false }
        return casa.e(Self.presenciaPieza)?.estado == "on"
    }
    static let presenciaPieza = "binary_sensor.presencia_pieza_master"

    var estadoTermico: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "normal"
        case .fair: "tibio"
        case .serious: "caliente"
        case .critical: "critico"
        @unknown default: "normal"
        }
    }

    /// Batería, carga, luz, movimiento y pantalla → HA cada 5 min (o al cambiar algo): script hogar_pared_estado.
    func reportar(forzar: Bool) {
        // el estado del iPad vive en Terralta (script y sensores solo allá): mirando Marbella no se reporta
        guard let casa, casa.fase == .conectada, casa.sitio == .terralta else { return }
        guard forzar || Date.now.timeIntervalSince(ultimoReporte) > 300 else { return }
        ultimoReporte = .now
        let d = UIDevice.current
        if !d.isBatteryMonitoringEnabled { d.isBatteryMonitoringEnabled = true }
        let carga: String = switch d.batteryState {
        case .charging: "cargando"
        case .full: "llena"
        case .unplugged: "desenchufado"
        default: "desconocido"
        }
        let bat = d.batteryLevel < 0 || d.batteryState == .unknown ? -1 : Int((d.batteryLevel * 100).rounded())
        if bat >= 0 { ultimoNivelBateria = bat }
        if let lx = luzLux { ultimaLuzReportada = lx }
        let pantalla = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.brightness ?? 0
        var datos: [String: Any] = [
            // 1.0.4: sin lectura (iOS da −1 / «unknown» con la app en segundo plano) = −1, y HA conserva la última real; antes
            // salía 0 % y la atención avisaba «Pila baja · Pared (0 %)» sin serlo
            "bateria": bat,
            "carga": carga, "pantalla": estado.rawValue,
            "brillo": Int((pantalla * 100).rounded()), "camara": camaraActiva,
            "presencia_hace": Int(Date.now.timeIntervalSince(ultimaPresencia)),
            "movimiento": movimientoActivo, "cara": caraActiva, "termico": estadoTermico,
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        ]
        if let lx = luzLux { datos["luz"] = (lx * 10).rounded() / 10 }
        // 1.51.2: diagnóstico del último despertar por movimiento
        datos["sensibilidad"] = sensibilidad
        if let p = ultimoDisparoPct { datos["disparo_pct"] = (p * 1000).rounded() / 10 }
        if let l = ultimoDisparoLuz { datos["disparo_luz"] = (l * 10).rounded() / 10 }
        casa.servicio("script", "hogar_pared_estado", datos: datos, silencioso: true)
    }
}

/// Presencia y luz ambiente por la cámara frontal (pedido del dueño: despertar al acercarse + sensores a HAOS). 3 cuadros/s
/// en baja resolución (menos carga en el A12X): movimiento = celdas de una grilla de 32×24 que cambian (descontado el cambio de
/// brillo general) + una cara (Vision) cada ~1,5 s + estimación de lux (ISO + exposición + luminancia Y). Nada sale del iPad.
final class DetectorPresencia: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var alDetectar: (@Sendable (String) -> Void)?
    var alMedirLuz: (@Sendable (Double) -> Void)?
    /// 1.51.2: % de la imagen que cambia (cada ~0,5 s, para el medidor de Ajustes) y lo que causó un movimiento
    var alMedir: (@Sendable (Double, Double) -> Void)?
    var alDisparo: (@Sendable (Double, Double) -> Void)?
    /// cuadros seguidos que tienen que cambiar, fracción de celdas, cambio mínimo de una celda (niveles de luminancia) y salto
    /// de brillo de todo el cuadro sobre el cual el cuadro no cuenta (la cámara reajustando la exposición, sol, una luz)
    private var sens = DetectorPresencia.parametros("media")
    private var racha = 0
    private var ultimaMedicion: CFTimeInterval = 0
    static func parametros(_ s: String) -> (frames: Int, pct: Double, nivel: Int, global: Double) {
        switch s {
        case "alta": return (1, 0.04, 18, 999)   // como hasta 1.51.1
        case "baja": return (3, 0.10, 28, 8)
        default: return (2, 0.06, 22, 10)        // media
        }
    }
    func ajustar(_ s: String) { cola.async { self.sens = Self.parametros(s); self.racha = 0 } }
    /// 1.61.0: saludo = una mano abierta (≥ 4 dedos estirados) en 2 de 3 cuadros analizados; solo se busca después de un
    /// movimiento (ahorra CPU). La cámara sube a resolución media para ver los dedos.
    private var buscarSaludo = false
    private var hastaSaludo: CFTimeInterval = 0
    private var manos: [Bool] = []
    private var ultimoSaludoT: CFTimeInterval = 0
    func modoSaludo(_ si: Bool) {
        cola.async {
            self.buscarSaludo = si
            guard self.configurada else { return }
            self.sesion.beginConfiguration()
            self.sesion.sessionPreset = si ? .medium : .low
            self.sesion.commitConfiguration()
        }
    }

    private func manoAbierta(_ pb: CVPixelBuffer) -> Bool {
        let pedido = VNDetectHumanHandPoseRequest()
        pedido.maximumHandCount = 2
        try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up).perform([pedido])
        for mano in pedido.results ?? [] {
            guard let pts = try? mano.recognizedPoints(.all), let muneca = pts[.wrist], muneca.confidence > 0.3 else { continue }
            let dedos: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] =
                [(.thumbTip, .thumbIP), (.indexTip, .indexPIP), (.middleTip, .middlePIP), (.ringTip, .ringPIP), (.littleTip, .littlePIP)]
            let d: (CGPoint, CGPoint) -> CGFloat = { hypot($0.x - $1.x, $0.y - $1.y) }
            let estirados = dedos.filter { tip, medio in
                guard let a = pts[tip], let b = pts[medio], a.confidence > 0.3, b.confidence > 0.3 else { return false }
                return d(a.location, muneca.location) > d(b.location, muneca.location) * 1.1   // la punta más lejos de la muñeca
            }.count
            if estirados >= 4 { return true }
        }
        return false
    }
    private let sesion = AVCaptureSession()
    private let cola = DispatchQueue(label: "cl.terralta.hogar.pared.camara")
    private var configurada = false
    private var camara: AVCaptureDevice?
    private var previo: [Int] = []
    private var ultimoCuadro: CFTimeInterval = 0
    private var ultimaCara: CFTimeInterval = 0
    private var ultimaLuz: CFTimeInterval = 0
    private var luxSuave: Double?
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
        camara = cam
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
        let (pct, mediaY, salto) = analizar(pb)
        if pct > sens.pct && salto <= sens.global { racha += 1 } else { racha = 0 }
        if racha >= sens.frames {
            racha = 0
            alDisparo?(pct, salto)
            alDetectar?("movimiento")
        }
        // 1.61.0: tras un movimiento, 4 s buscando una mano abierta (2 de los últimos 3 cuadros)
        if buscarSaludo {
            if pct > sens.pct * 0.5 { hastaSaludo = t + 4 }
            if t < hastaSaludo, t - ultimoSaludoT > 3 {
                manos.append(manoAbierta(pb)); if manos.count > 3 { manos.removeFirst() }
                if manos.filter({ $0 }).count >= 2 { manos = []; ultimoSaludoT = t; alDetectar?("saludo") }
            } else if t >= hastaSaludo { manos = [] }
        }
        if t - ultimaMedicion > 0.5 { ultimaMedicion = t; alMedir?(pct, salto) }
        if t - ultimaLuz > 2.0, let cam = camara {
            ultimaLuz = t
            let iso = Double(cam.iso), exp = cam.exposureDuration.seconds, f = Double(cam.lensAperture)
            if iso > 0, exp > 0, f > 0 {
                let ev100 = log2((f * f) / exp) - log2(iso / 100.0)
                let crudo = mediaY < 5 ? 0.0 : 2.5 * pow(2.0, ev100) * (mediaY / 118.0)
                let acotado = min(50000, max(0, crudo))
                let s = luxSuave.map { $0 * 0.75 + acotado * 0.25 } ?? acotado
                luxSuave = s
                alMedirLuz?(s)
            }
        }
        if t - ultimaCara > 1.5 {
            ultimaCara = t
            let pedido = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up).perform([pedido])
            if let r = pedido.results, !r.isEmpty { alDetectar?("cara") }
        }
    }

    /// Luminancia media por celda; cuenta las celdas que cambian más de 18 niveles respecto del cuadro anterior
    /// (restando el cambio medio de todo el cuadro). 1.51.2: devuelve la fracción de celdas que cambian más de `sens.nivel`, la
    /// luminancia media y el salto medio de todo el cuadro (el umbral y los cuadros seguidos los aplica captureOutput).
    private func analizar(_ pb: CVPixelBuffer) -> (Double, Double, Double) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return (0, 0, 0) }
        let w = CVPixelBufferGetWidthOfPlane(pb, 0), h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let fila = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let y = base.assumingMemoryBound(to: UInt8.self)
        let C = Self.cols, F = Self.filas
        var celdas = [Int](repeating: 0, count: C * F)
        var sumaTotal = 0
        for cy in 0..<F {
            for cx in 0..<C {   // 4 muestras por celda alcanzan para una luminancia media
                let x0 = cx * w / C, y0 = cy * h / F, dx = max(1, w / C / 2), dy = max(1, h / F / 2)
                var s = 0
                for (px, py) in [(x0, y0), (x0 + dx, y0), (x0, y0 + dy), (x0 + dx, y0 + dy)] {
                    s += Int(y[min(py, h - 1) * fila + min(px, w - 1)])
                }
                let v = s / 4
                celdas[cy * C + cx] = v
                sumaTotal += v
            }
        }
        let mediaY = Double(sumaTotal) / Double(celdas.count)
        defer { previo = celdas }
        guard previo.count == celdas.count else { return (0, mediaY, 0) }
        let medio = zip(celdas, previo).reduce(0) { $0 + ($1.0 - $1.1) } / celdas.count
        let cambian = zip(celdas, previo).filter { abs($0.0 - $0.1 - medio) > sens.nivel }.count
        return (Double(cambian) / Double(celdas.count), mediaY, Double(abs(medio)))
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
