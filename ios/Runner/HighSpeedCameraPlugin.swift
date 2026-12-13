import AVFoundation
import Flutter
import UIKit

/// Caméra haute vitesse pour iPhone : même pont que la version Android
/// (HighSpeedCameraPlugin.kt), pour que le code Dart soit identique.
///
/// - `safit/highspeed` (méthodes) : start, stop, setRoi, setExposureLocked,
///   setExposureCompensation, setFocusLocked, setTorch (mémorisé), describe, loadRoi, saveRoi,
///   startRecording, stopRecording, outputDirectory.
/// - `safit/highspeed/samples` (flux) : toutes les ~50 ms, un lot
///   `{t, y, sensorFrames, encodedFrames, lastEncodedNs, exposureTimeNs, iso, afState}`.
///
/// Différence avec Android : iOS donne directement chaque image filmée. On lit
/// la luminosité de la zone sur l'image elle-même, sans passer par un encodeur
/// vidéo puis un décodeur : pas de retard d'analyse et pas d'images perdues
/// par l'encodeur. La vidéo n'est encodée que pendant un enregistrement.
final class HighSpeedCameraPlugin: NSObject, FlutterPlugin, FlutterStreamHandler,
  AVCaptureVideoDataOutputSampleBufferDelegate
{
  private let textures: FlutterTextureRegistry
  private var sink: FlutterEventSink?

  /// File où arrivent les images (une à la fois, dans l'ordre).
  private let queue = DispatchQueue(label: "safit.highspeed.frames", qos: .userInteractive)

  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?
  private var output: AVCaptureVideoDataOutput?
  private var preview: PreviewTexture?
  private var previewId: Int64?
  private var flushTimer: Timer?

  // Protégé par `lock` : partagé entre la file des images et le fil principal.
  private let lock = NSLock()
  private var roi = CGRect(x: 0.2, y: 0.4, width: 0.6, height: 0.15)
  private var times: [Int64] = []
  private var lumas: [Float] = []
  private var receivedFrames: Int64 = 0
  private var droppedFrames: Int64 = 0
  private var lastFrameNs: Int64 = -1
  private var recorder: Recorder?

  private static let roiKey = "safit_camera_roi"
  private static let torchKey = "safit_camera_torch"

  /// Sur iOS, les états de mise au point sont traduits dans les codes Android
  /// (CaptureResult.CONTROL_AF_STATE) qu'affiche l'écran caméra.
  private enum AfState {
    static let scanning = 1
    static let focused = 2
    static let locked = 4
  }

  init(textures: FlutterTextureRegistry) {
    self.textures = textures
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = HighSpeedCameraPlugin(textures: registrar.textures())
    let methods = FlutterMethodChannel(name: "safit/highspeed", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(plugin, channel: methods)
    let events = FlutterEventChannel(name: "safit/highspeed/samples", binaryMessenger: registrar.messenger())
    events.setStreamHandler(plugin)
  }

  // MARK: Méthodes appelées depuis Dart

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      let args = call.arguments as? [String: Any]
      if let r = Self.rect(args?["roi"]) { setRoi(r) }
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async {
          if granted {
            self.start(result: result)
          } else {
            result(FlutterError(code: "permission", message: "Permission caméra refusée", details: nil))
          }
        }
      }
    case "stop":
      stop { result(nil) }
    case "setRoi":
      if let r = Self.rect(call.arguments) { setRoi(r) }
      result(nil)
    case "setExposureLocked":
      let locked = call.arguments as? Bool ?? false
      configure { d in
        let mode: AVCaptureDevice.ExposureMode = locked ? .locked : .continuousAutoExposure
        if d.isExposureModeSupported(mode) { d.exposureMode = mode }
      }
      result(nil)
    case "setExposureCompensation":
      let steps = call.arguments as? Int ?? 0
      configure { d in
        let bias = min(max(Float(steps) * Self.biasStep, d.minExposureTargetBias), d.maxExposureTargetBias)
        d.setExposureTargetBias(bias, completionHandler: nil)
      }
      result(nil)
    case "setFocusLocked":
      let locked = call.arguments as? Bool ?? false
      configure { d in
        let mode: AVCaptureDevice.FocusMode = locked ? .locked : .continuousAutoFocus
        if d.isFocusModeSupported(mode) { d.focusMode = mode }
      }
      result(nil)
    case "setTorch":
      let on = call.arguments as? Bool ?? false
      UserDefaults.standard.set(on, forKey: Self.torchKey)
      configure { d in Self.applyTorch(on, to: d) }
      result(nil)
    case "startRecording":
      startRecording(result: result)
    case "stopRecording":
      stopRecording { path in result(path) }
    case "outputDirectory":
      result(Self.documents().path)
    case "describe":
      describe(result: result)
    case "loadRoi":
      let saved = UserDefaults.standard.array(forKey: Self.roiKey) as? [Double]
      result(saved?.count == 4 ? saved : nil)
    case "saveRoi":
      if let r = call.arguments as? [Double], r.count == 4 {
        UserDefaults.standard.set(r, forKey: Self.roiKey)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Choix du mode de la caméra

  /// Pas de la correction d'exposition proposé à l'écran : 1/3 EV.
  private static let biasStep: Float = 1.0 / 3.0

  private struct Config {
    let format: AVCaptureDevice.Format
    let fps: Int
    let width: Int
    let height: Int
    let highSpeed: Bool
    let options: [String]
  }

  private static func backCamera() -> AVCaptureDevice? {
    AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
  }

  /// Mode le plus rapide disponible, en 1280×720 de préférence (comme sur
  /// Android) : assez de pixels pour la zone, et 240 images/s sur tous les
  /// iPhone récents.
  private static func selectConfig(_ device: AVCaptureDevice) -> Config? {
    var options = Set<String>()
    var best: (format: AVCaptureDevice.Format, fps: Int, w: Int, h: Int)?
    for format in device.formats {
      let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      let fps = Int(format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
      if fps >= 120 { options.insert("\(dims.width)x\(dims.height)@\(fps)") }
      guard dims.width <= 1920 else { continue }
      let score = fps * 10 + (dims.width == 1280 && dims.height == 720 ? 5 : 0)
      if let b = best {
        let bestScore = b.fps * 10 + (b.w == 1280 && b.h == 720 ? 5 : 0)
        if score <= bestScore { continue }
      }
      best = (format: format, fps: fps, w: Int(dims.width), h: Int(dims.height))
    }
    guard let b = best else { return nil }
    return Config(
      format: b.format, fps: b.fps, width: b.w, height: b.h,
      highSpeed: b.fps >= 200, options: options.sorted())
  }

  /// Ce que la caméra permet, sans l'allumer.
  private func describe(result: FlutterResult) {
    guard let cam = Self.backCamera(), let config = Self.selectConfig(cam) else {
      let missing: [String: Any] = ["available": false, "error": "Aucune caméra arrière utilisable."]
      result(missing)
      return
    }
    let description: [String: Any] = [
      "available": true,
      "highSpeed": config.highSpeed,
      "fps": config.fps,
      "captureWidth": config.width,
      "captureHeight": config.height,
    ]
    result(description)
  }

  // MARK: Démarrage et arrêt

  private func start(result: @escaping FlutterResult) {
    releaseNow()
    guard let cam = Self.backCamera(), let config = Self.selectConfig(cam) else {
      result(FlutterError(code: "camera", message: "Aucune caméra arrière utilisable.", details: nil))
      return
    }
    do {
      let session = AVCaptureSession()
      session.beginConfiguration()
      let input = try AVCaptureDeviceInput(device: cam)
      guard session.canAddInput(input) else { throw Self.failure("Entrée caméra refusée") }
      session.addInput(input)

      let output = AVCaptureVideoDataOutput()
      // YUV « pleine échelle » : le plan Y est directement la luminosité 0..255.
      output.videoSettings = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
      ]
      output.alwaysDiscardsLateVideoFrames = false
      output.setSampleBufferDelegate(self, queue: queue)
      guard session.canAddOutput(output) else { throw Self.failure("Sortie caméra refusée") }
      session.addOutput(output)

      // Images en portrait, comme l'aperçu : la zone de détection garde les
      // mêmes coordonnées qu'à l'écran.
      if let connection = output.connection(with: .video) {
        if #available(iOS 17.0, *) {
          if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        } else if connection.isVideoOrientationSupported {
          connection.videoOrientation = .portrait
        }
      }

      try applyFormat(config, to: cam)
      session.commitConfiguration()

      let preview = PreviewTexture()
      let id = textures.register(preview)
      preview.onFrame = { [weak self] in self?.textures.textureFrameAvailable(id) }

      self.session = session
      self.device = cam
      self.output = output
      self.preview = preview
      self.previewId = id
      lock.lock()
      times.removeAll()
      lumas.removeAll()
      receivedFrames = 0
      droppedFrames = 0
      lastFrameNs = -1
      lock.unlock()

      queue.async {
        session.startRunning()
        // Certains iPhone reprennent leur cadence par défaut au démarrage.
        try? self.applyFormat(config, to: cam)
        // Le flash ne s'allume qu'une fois la caméra en marche.
        let torchOn = cam.hasTorch && UserDefaults.standard.bool(forKey: Self.torchKey)
        if torchOn, (try? cam.lockForConfiguration()) != nil {
          Self.applyTorch(true, to: cam)
          cam.unlockForConfiguration()
        }
        DispatchQueue.main.async {
          self.flushTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.flush()
          }
          let minBias = Int((cam.minExposureTargetBias / Self.biasStep).rounded(.up))
          let maxBias = Int((cam.maxExposureTargetBias / Self.biasStep).rounded(.down))
          let opened: [String: Any] = [
            "textureId": id,
            "previewWidth": config.height,
            "previewHeight": config.width,
            "captureWidth": config.width,
            "captureHeight": config.height,
            "fps": config.fps,
            "highSpeed": config.highSpeed,
            "cameraId": cam.uniqueID,
            "sensorOrientation": 90,
            "highSpeedOptions": config.options,
            "aeCompensationMin": minBias,
            "aeCompensationMax": maxBias,
            "aeCompensationStep": Double(Self.biasStep),
            "hasTorch": cam.hasTorch,
            "torchOn": torchOn,
          ]
          result(opened)
        }
      }
    } catch {
      releaseNow()
      result(FlutterError(code: "camera", message: error.localizedDescription, details: nil))
    }
  }

  private func applyFormat(_ config: Config, to cam: AVCaptureDevice) throws {
    try cam.lockForConfiguration()
    cam.activeFormat = config.format
    let duration = CMTime(value: 1, timescale: CMTimeScale(config.fps))
    cam.activeVideoMinFrameDuration = duration
    cam.activeVideoMaxFrameDuration = duration
    if cam.isFocusModeSupported(.continuousAutoFocus) { cam.focusMode = .continuousAutoFocus }
    cam.unlockForConfiguration()
  }

  /// Flash en continu (à appeler pendant `lockForConfiguration`).
  private static func applyTorch(_ on: Bool, to cam: AVCaptureDevice) {
    let mode: AVCaptureDevice.TorchMode = on ? .on : .off
    if cam.hasTorch, cam.isTorchModeSupported(mode) { cam.torchMode = mode }
  }

  /// Arrêt : on coupe la caméra, on envoie les dernières mesures, puis on libère.
  private func stop(onDone: @escaping () -> Void) {
    let session = self.session
    stopRecording { _ in
      self.queue.async {
        session?.stopRunning()
        DispatchQueue.main.async {
          self.flush()
          self.releaseNow()
          onDone()
        }
      }
    }
  }

  private func releaseNow() {
    flushTimer?.invalidate()
    flushTimer = nil
    output?.setSampleBufferDelegate(nil, queue: nil)
    if let s = session, s.isRunning { s.stopRunning() }
    session = nil
    device = nil
    output = nil
    if let id = previewId { textures.unregisterTexture(id) }
    previewId = nil
    preview = nil
  }

  private func configure(_ change: (AVCaptureDevice) -> Void) {
    guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
    change(d)
    d.unlockForConfiguration()
  }

  // MARK: Analyse de chaque image

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    let ns = Int64(CMTimeGetSeconds(time) * 1e9)

    lock.lock()
    let zone = roi
    let rec = recorder
    lock.unlock()

    let luma = Self.meanLuma(pixels, in: zone)
    rec?.append(sampleBuffer)
    preview?.update(pixels)

    lock.lock()
    times.append(ns)
    lumas.append(luma)
    receivedFrames += 1
    lastFrameNs = ns
    lock.unlock()
  }

  func captureOutput(
    _ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    lock.lock()
    droppedFrames += 1
    lock.unlock()
  }

  /// Luminosité moyenne (0..1) de la zone, sur une grille d'au plus 32 × 32
  /// points du plan Y (comme sur Android).
  private static func meanLuma(_ pixels: CVPixelBuffer, in zone: CGRect) -> Float {
    CVPixelBufferLockBaseAddress(pixels, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return 0 }
    let width = CVPixelBufferGetWidthOfPlane(pixels, 0)
    let height = CVPixelBufferGetHeightOfPlane(pixels, 0)
    let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
    let bytes = base.assumingMemoryBound(to: UInt8.self)

    let x0 = max(0, min(width - 1, Int(zone.minX * CGFloat(width))))
    let x1 = max(x0 + 1, min(width, Int(zone.maxX * CGFloat(width))))
    let y0 = max(0, min(height - 1, Int(zone.minY * CGFloat(height))))
    let y1 = max(y0 + 1, min(height, Int(zone.maxY * CGFloat(height))))
    let stepX = max(1, (x1 - x0) / 32)
    let stepY = max(1, (y1 - y0) / 32)

    var sum = 0
    var count = 0
    var y = y0
    while y < y1 {
      let row = bytes + y * stride
      var x = x0
      while x < x1 {
        sum += Int(row[x])
        count += 1
        x += stepX
      }
      y += stepY
    }
    return count == 0 ? 0 : Float(sum) / Float(count) / 255
  }

  private func setRoi(_ r: CGRect) {
    lock.lock()
    roi = r
    lock.unlock()
  }

  // MARK: Envoi des mesures à Dart

  private func flush() {
    lock.lock()
    let t = times
    let y = lumas
    times.removeAll(keepingCapacity: true)
    lumas.removeAll(keepingCapacity: true)
    let received = receivedFrames
    let dropped = droppedFrames
    let last = lastFrameNs
    lock.unlock()

    guard let sink = sink else { return }
    let d = device
    let afState: Int
    if let d = d {
      afState = d.focusMode == .locked ? AfState.locked : (d.isAdjustingFocus ? AfState.scanning : AfState.focused)
    } else {
      afState = -1
    }
    let batch: [String: Any] = [
      "t": FlutterStandardTypedData(int64: t.withUnsafeBufferPointer { Data(buffer: $0) }),
      "y": FlutterStandardTypedData(float32: y.withUnsafeBufferPointer { Data(buffer: $0) }),
      // Images sorties du capteur = analysées + jetées faute de temps.
      "sensorFrames": session == nil ? -1 : received + dropped,
      "encodedFrames": session == nil ? -1 : received,
      "lastEncodedNs": last,
      "exposureTimeNs": d.map { Int64(CMTimeGetSeconds($0.exposureDuration) * 1e9) } ?? -1,
      "iso": d.map { Int($0.iso) } ?? -1,
      "afState": afState,
    ]
    sink(batch)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  // MARK: Enregistrement vidéo

  private static func documents() -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
  }

  private func startRecording(result: FlutterResult) {
    guard let output = output, session != nil else {
      result(FlutterError(code: "recording", message: "Caméra non démarrée", details: nil))
      return
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    let url = Self.documents().appendingPathComponent("safit_video_\(formatter.string(from: Date())).mp4")
    do {
      let settings = output.recommendedVideoSettingsForAssetWriter(writingTo: .mp4)
      let rec = try Recorder(url: url, settings: settings)
      lock.lock()
      recorder = rec
      lock.unlock()
      result(url.path)
    } catch {
      result(FlutterError(code: "recording", message: error.localizedDescription, details: nil))
    }
  }

  private func stopRecording(onDone: @escaping (String?) -> Void) {
    lock.lock()
    let rec = recorder
    recorder = nil
    lock.unlock()
    guard let rec = rec else {
      onDone(nil)
      return
    }
    // On attend que la file des images ait fini d'écrire la dernière image.
    queue.async {
      rec.finish { path in DispatchQueue.main.async { onDone(path) } }
    }
  }

  // MARK: Utilitaires

  private static func rect(_ value: Any?) -> CGRect? {
    guard let r = value as? [Double], r.count == 4 else { return nil }
    return CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
  }

  private static func failure(_ message: String) -> NSError {
    NSError(domain: "safit.camera", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

/// Aperçu : dernière image filmée, affichée par Flutter (environ 60 fois par
/// seconde suffit à l'œil, on ne prévient Flutter qu'une image sur 4).
final class PreviewTexture: NSObject, FlutterTexture {
  var onFrame: (() -> Void)?
  private let lock = NSLock()
  private var latest: CVPixelBuffer?
  private var count = 0

  func update(_ pixels: CVPixelBuffer) {
    lock.lock()
    latest = pixels
    count += 1
    let notify = count % 4 == 0
    lock.unlock()
    if notify { onFrame?() }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let pixels = latest else { return nil }
    return Unmanaged.passRetained(pixels)
  }
}

/// Écrit les images filmées dans un fichier MP4 (appelé depuis la file des images).
final class Recorder {
  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private var started = false

  init(url: URL, settings: [String: Any]?) throws {
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = true
    guard writer.canAdd(input) else {
      throw NSError(
        domain: "safit.camera", code: 2,
        userInfo: [NSLocalizedDescriptionKey: "Enregistrement vidéo impossible"])
    }
    writer.add(input)
  }

  func append(_ sample: CMSampleBuffer) {
    if !started {
      guard writer.startWriting() else { return }
      writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sample))
      started = true
    }
    if input.isReadyForMoreMediaData { input.append(sample) }
  }

  func finish(onDone: @escaping (String?) -> Void) {
    guard started else {
      onDone(nil)
      return
    }
    input.markAsFinished()
    let path = writer.outputURL.path
    writer.finishWriting { onDone(self.writer.status == .completed ? path : nil) }
  }
}
