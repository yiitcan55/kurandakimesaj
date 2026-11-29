import AVFoundation
import CoreImage
import ImageIO
import Flutter
import GoogleMobileAds
import google_mobile_ads
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoSpeechChannel") {
      VideoSpeechChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReelExportChannel") {
      ReelExportChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VideoTrimChannel") {
      VideoTrimChannel.register(messenger: registrar.messenger())
    }
    FLTGoogleMobileAdsPlugin.registerNativeAdFactory(
      engineBridge.pluginRegistry,
      factoryId: ReelNativeAdFactory.id,
      nativeAdFactory: ReelNativeAdFactory()
    )
  }
}

/// Reels arasındaki sponsorlu sayfa (iOS). Android karşılığı
/// `ReelNativeAdFactory.kt` + `reel_native_ad.xml` — görünüm birlikte değişmeli.
/// Üstte medya, altında reklamveren, başlık, metin, "Sponsorlu", CTA.
/// (Ayrı .swift dosyası pbxproj kaydı gerektirirdi; diğer kanallar gibi burada.)
final class ReelNativeAdFactory: NSObject, FLTNativeAdFactory {
  static let id = "reelAd"

  func createNativeAd(
    _ nativeAd: NativeAd, customOptions: [AnyHashable: Any]? = nil
  ) -> NativeAdView? {
    let adView = NativeAdView()
    adView.backgroundColor = .black

    let media = MediaView()
    media.contentMode = .scaleAspectFit
    media.mediaContent = nativeAd.mediaContent

    let icon = UIImageView(image: nativeAd.icon?.image)
    icon.contentMode = .scaleAspectFill
    icon.clipsToBounds = true
    icon.layer.cornerRadius = 6
    icon.isHidden = nativeAd.icon == nil

    let advertiser = Self.label(nativeAd.advertiser, size: 15, bold: true, lines: 1)
    let headline = Self.label(nativeAd.headline, size: 16, bold: true, lines: 2)
    let body = Self.label(nativeAd.body, size: 14, bold: false, lines: 3)
    body.textColor = UIColor.white.withAlphaComponent(0.9)

    // Reklam olduğu açıkça belirtilir (AdMob native politikası).
    let badge = ReelAdPaddedLabel()
    badge.text = "Sponsorlu"
    badge.font = .boldSystemFont(ofSize: 12)
    badge.textColor = .white
    badge.backgroundColor = UIColor.white.withAlphaComponent(0.35)
    badge.layer.cornerRadius = 6
    badge.clipsToBounds = true

    let cta = UIButton(type: .system)
    let ctaText = nativeAd.callToAction?.trimmingCharacters(in: .whitespaces) ?? ""
    cta.setTitle(ctaText.isEmpty ? "Ziyaret et" : ctaText, for: .normal)
    cta.setTitleColor(.white, for: .normal)
    cta.titleLabel?.font = .boldSystemFont(ofSize: 15)
    cta.backgroundColor = UIColor(red: 0x2E / 255, green: 0x7D / 255, blue: 0x1A / 255, alpha: 1)
    cta.layer.cornerRadius = 12
    // Dokunmayı SDK ele alır; UIButton kendisi yutmasın.
    cta.isUserInteractionEnabled = false

    let header = UIStackView(arrangedSubviews: [icon, advertiser])
    header.axis = .horizontal
    header.spacing = 10
    header.alignment = .center

    let badgeRow = UIStackView(arrangedSubviews: [badge, UIView()])
    badgeRow.axis = .horizontal

    let stack = UIStackView(arrangedSubviews: [header, headline, body, badgeRow, cta])
    stack.axis = .vertical
    stack.spacing = 8
    stack.setCustomSpacing(12, after: badgeRow)

    for v in [media, stack] as [UIView] {
      v.translatesAutoresizingMaskIntoConstraints = false
      adView.addSubview(v)
    }
    icon.translatesAutoresizingMaskIntoConstraints = false
    cta.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      media.topAnchor.constraint(equalTo: adView.topAnchor),
      // Medya kendi alanında; öğeler MediaView'un üstüne binmez (native politika).
      media.bottomAnchor.constraint(equalTo: stack.topAnchor, constant: -12),
      media.leadingAnchor.constraint(equalTo: adView.leadingAnchor),
      media.trailingAnchor.constraint(equalTo: adView.trailingAnchor),
      stack.leadingAnchor.constraint(equalTo: adView.leadingAnchor, constant: 16),
      stack.trailingAnchor.constraint(equalTo: adView.trailingAnchor, constant: -16),
      stack.bottomAnchor.constraint(equalTo: adView.bottomAnchor, constant: -28),
      icon.widthAnchor.constraint(equalToConstant: 36),
      icon.heightAnchor.constraint(equalToConstant: 36),
      cta.heightAnchor.constraint(equalToConstant: 48),
    ])

    adView.mediaView = media
    adView.iconView = icon
    adView.advertiserView = advertiser
    adView.headlineView = headline
    adView.bodyView = body
    adView.callToActionView = cta
    adView.nativeAd = nativeAd
    return adView
  }

  private static func label(_ text: String?, size: CGFloat, bold: Bool, lines: Int) -> UILabel {
    let l = UILabel()
    l.text = text
    l.isHidden = (text ?? "").isEmpty
    l.textColor = .white
    l.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
    l.numberOfLines = lines
    return l
  }
}

private final class ReelAdPaddedLabel: UILabel {
  private let insets = UIEdgeInsets(top: 2, left: 8, bottom: 2, right: 8)
  override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
  override var intrinsicContentSize: CGSize {
    let s = super.intrinsicContentSize
    return CGSize(
      width: s.width + insets.left + insets.right,
      height: s.height + insets.top + insets.bottom)
  }
}


/// Video Edit "Kırp" (iOS): yeniden kodlamadan keser (passthrough dışa
/// aktarım + timeRange). Android karşılığı VideoTrimChannel.kt. Çıktı geçici
/// dizinde (MealVideoStore'un sildiği kök).
final class VideoTrimChannel {
  private static var instance: VideoTrimChannel?
  private let channel: FlutterMethodChannel

  static func register(messenger: FlutterBinaryMessenger) {
    instance = VideoTrimChannel(messenger: messenger)
  }

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "kurandakimesaj/video_trim", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      VideoTrimChannel.handle(call, result)
    }
  }

  private static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    guard let path = args?["path"] as? String,
          FileManager.default.isReadableFile(atPath: path) else {
      result(FlutterError(code: "trim_args", message: "Geçersiz kesme isteği", details: nil))
      return
    }
    let source = AVURLAsset(url: URL(fileURLWithPath: path))
    switch call.method {
    case "trim":
      guard let s = (args?["startMs"] as? NSNumber)?.int64Value,
            let e = (args?["endMs"] as? NSNumber)?.int64Value, s >= 0, e > s else {
        result(FlutterError(code: "trim_args", message: "Geçersiz kesme isteği", details: nil))
        return
      }
      export(source, range: CMTimeRange(
        start: CMTime(value: s, timescale: 1000),
        end: CMTime(value: e, timescale: 1000)), startMs: s, result)
    case "extract":
      // Ses ayırma: yalnız seçilen türdeki izlerle bir kompozisyon kur.
      let keep = args?["keep"] as? String
      guard keep == "video" || keep == "audio" else {
        result(FlutterError(code: "trim_args", message: "Geçersiz kesme isteği", details: nil))
        return
      }
      let type: AVMediaType = keep == "video" ? .video : .audio
      let comp = AVMutableComposition()
      let full = CMTimeRange(start: .zero, duration: source.duration)
      for t in source.tracks(withMediaType: type) {
        guard let ct = comp.addMutableTrack(withMediaType: type,
                                            preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
        // Eklenemeyen iz boş kalmasın (yoksa "iz var" sanılıp boş dışa aktarılır).
        guard (try? ct.insertTimeRange(full, of: t, at: .zero)) != nil else {
          comp.removeTrack(ct)
          continue
        }
        ct.preferredTransform = t.preferredTransform
      }
      guard !comp.tracks.isEmpty else {
        result(FlutterError(code: "no_track", message: "Videoda bu türde iz yok", details: nil))
        return
      }
      export(comp, range: nil, startMs: 0, result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func export(
    _ asset: AVAsset, range: CMTimeRange?, startMs s: Int64, _ result: @escaping FlutterResult
  ) {
    guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
      result(FlutterError(code: "trim_failed", message: "Dışa aktarım kurulamadı", details: nil))
      return
    }
    // mp4 → (yalnız ses) m4a: ikisi de mp4 kapsayıcısı, video/mp4 olarak
    // yüklenebilir. Son çare mov.
    let types = export.supportedFileTypes
    let (type, ext): (AVFileType, String) =
      types.contains(.mp4) ? (.mp4, "mp4") : types.contains(.m4a) ? (.m4a, "m4a") : (.mov, "mov")
    let out = FileManager.default.temporaryDirectory.appendingPathComponent(
      "trim_\(Int64(Date().timeIntervalSince1970 * 1000)).\(ext)")
    export.outputURL = out
    export.outputFileType = type
    if let range = range { export.timeRange = range }
    export.exportAsynchronously {
      DispatchQueue.main.async {
        if export.status == .completed {
          let d = CMTimeGetSeconds(AVURLAsset(url: out).duration)
          result(["path": out.path, "actualStartMs": s, "durationMs": Int64((d.isFinite ? d : 0) * 1000)])
        } else {
          try? FileManager.default.removeItem(at: out)
          result(FlutterError(
            code: "trim_failed",
            message: export.error?.localizedDescription ?? "Kesme başarısız",
            details: nil))
        }
      }
    }
  }
}

/// Videodan Meal (iOS): videonun sesini CİHAZIN konuşma tanıyıcısıyla metne
/// çevirir; video uygulamadan yüklenmez. Android karşılığı VideoSpeechChannel.kt.
/// Ses AVAssetReader ile 16 kHz mono'ya çevrilir, ~50 sn'lik parçalar (kesim en
/// sessiz 100 ms'de) SFSpeechRecognizer'a verilir. Kelime düzeyinde zaman döner;
/// bölümlere ayırma Dart'ta (wordsToSegments). Şartname:
/// docs/superpowers/specs/2026-11-08-iphone-videodan-ayet-design.md
final class VideoSpeechChannel {
  private static var instance: VideoSpeechChannel?
  private let channel: FlutterMethodChannel
  private var session: VideoSpeechSession?

  static func register(messenger: FlutterBinaryMessenger) {
    instance = VideoSpeechChannel(messenger: messenger)
  }

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "kurandakimesaj/video_speech", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))?.isAvailable == true)
    case "requestPermission":
      SFSpeechRecognizer.requestAuthorization { status in
        DispatchQueue.main.async { result(status == .authorized) }
      }
    case "transcribe":
      transcribe(call.arguments as? [String: Any], result)
    case "cancel":
      session?.cancel()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func transcribe(_ args: [String: Any]?, _ result: @escaping FlutterResult) {
    if session != nil {
      result(FlutterError(code: "speech_busy", message: "Başka bir tanıma sürüyor", details: nil))
      return
    }
    guard let path = args?["path"] as? String, FileManager.default.isReadableFile(atPath: path) else {
      result(FlutterError(code: "speech_no_audio", message: "Video okunamadı", details: nil))
      return
    }
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
      result(FlutterError(code: "speech_permission", message: "Konuşma tanıma izni yok", details: nil))
      return
    }
    let locale = args?["locale"] as? String ?? "ar-SA"
    guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.isAvailable else {
      result(FlutterError(code: "speech_language", message: "Tanıyıcı bu dili desteklemiyor", details: nil))
      return
    }
    let s = VideoSpeechSession(url: URL(fileURLWithPath: path), recognizer: recognizer) { [weak self] outcome in
      self?.session = nil
      switch outcome {
      case .success(let words): result(words)
      case .failure(let f): result(FlutterError(code: f.code, message: f.message, details: nil))
      }
    }
    session = s
    s.start()
  }
}

struct VideoSpeechFailure: Error {
  let code: String
  let message: String
}

/// Tek tanıma oturumu. Sonuç yalnız BİR kez döner; tanıyıcı işleri ana iş
/// parçacığında, ses okuma arka planda.
final class VideoSpeechSession {
  static let rate = 16000.0
  private let url: URL
  private let recognizer: SFSpeechRecognizer
  private let completion: (Result<[[String: Any]], VideoSpeechFailure>) -> Void
  private var useOnDevice: Bool
  private var task: SFSpeechRecognitionTask?
  private var timeout: DispatchWorkItem?
  private var words: [[String: Any]] = []
  private var finished = false

  init(url: URL, recognizer: SFSpeechRecognizer,
       completion: @escaping (Result<[[String: Any]], VideoSpeechFailure>) -> Void) {
    self.url = url
    self.recognizer = recognizer
    self.completion = completion
    self.useOnDevice = recognizer.supportsOnDeviceRecognition
  }

  func start() {
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let pcm = try VideoSpeechSession.readPCM(self.url)
        let ranges = VideoSpeechSession.chunkRanges(count: pcm.count, pcm: pcm)
        DispatchQueue.main.async { self.run(pcm, ranges, 0, retried: false) }
      } catch let f as VideoSpeechFailure {
        DispatchQueue.main.async { self.finish(.failure(f)) }
      } catch {
        DispatchQueue.main.async {
          self.finish(.failure(VideoSpeechFailure(code: "speech_no_audio", message: error.localizedDescription)))
        }
      }
    }
  }

  func cancel() {
    task?.cancel()
    finish(.failure(VideoSpeechFailure(code: "speech_unavailable", message: "iptal edildi")))
  }

  private func finish(_ outcome: Result<[[String: Any]], VideoSpeechFailure>) {
    if finished { return }
    finished = true
    timeout?.cancel()
    task = nil
    completion(outcome)
  }

  /// Video → 16 kHz mono 16-bit PCM (AVAssetReader dönüştürür).
  static func readPCM(_ url: URL) throws -> [Int16] {
    let asset = AVURLAsset(url: url)
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw VideoSpeechFailure(code: "speech_no_audio", message: "Videoda ses izi yok")
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: rate,
      AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ])
    reader.add(output)
    guard reader.startReading() else {
      throw VideoSpeechFailure(code: "speech_no_audio", message: reader.error?.localizedDescription ?? "Ses okunamadı")
    }
    var pcm: [Int16] = []
    while let sample = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      let length = CMBlockBufferGetDataLength(block)
      if length < 2 { continue }
      var chunk = [Int16](repeating: 0, count: length / 2)
      chunk.withUnsafeMutableBytes { raw in
        _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: (length / 2) * 2, destination: raw.baseAddress!)
      }
      pcm.append(contentsOf: chunk)
    }
    if reader.status == .failed {
      throw VideoSpeechFailure(code: "speech_no_audio", message: reader.error?.localizedDescription ?? "Ses okunamadı")
    }
    if pcm.isEmpty {
      throw VideoSpeechFailure(code: "speech_no_audio", message: "Ses izi boş")
    }
    return pcm
  }

  /// ~50 sn'lik parçalar; kesim 45–55 sn arasındaki en sessiz 100 ms'nin ortası.
  static func chunkRanges(count: Int, pcm: [Int16]) -> [Range<Int>] {
    let r = Int(rate)
    let lo = 45 * r, hi = 55 * r, win = r / 10
    var ranges: [Range<Int>] = []
    var start = 0
    while count - start > hi {
      var bestCut = start + 50 * r
      var bestEnergy = Int64.max
      var w = start + lo
      while w + win <= start + hi {
        var e: Int64 = 0
        for i in w..<(w + win) {
          let v = Int64(pcm[i])
          e += v * v
        }
        if e < bestEnergy {
          bestEnergy = e
          bestCut = w + win / 2
        }
        w += win
      }
      ranges.append(start..<bestCut)
      start = bestCut
    }
    ranges.append(start..<count)
    return ranges
  }

  private func run(_ pcm: [Int16], _ ranges: [Range<Int>], _ index: Int, retried: Bool) {
    if finished { return }
    if index >= ranges.count {
      finish(.success(words))
      return
    }
    let range = ranges[index]
    let offset = Double(range.lowerBound) / VideoSpeechSession.rate
    guard let format = AVAudioFormat(standardFormatWithSampleRate: VideoSpeechSession.rate, channels: 1) else {
      finish(.failure(VideoSpeechFailure(code: "speech_unavailable", message: "Ses biçimi kurulamadı")))
      return
    }
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = false
    request.taskHint = .dictation
    request.requiresOnDeviceRecognition = useOnDevice
    if #available(iOS 16.0, *) {
      request.addsPunctuation = false
    }

    var handled = false
    let resume: (Error?, SFSpeechRecognitionResult?) -> Void = { [weak self] error, result in
      guard let self = self, !self.finished, !handled else { return }
      if let result = result, !result.isFinal, error == nil { return }
      handled = true
      self.timeout?.cancel()
      if let result = result, result.isFinal {
        for seg in result.bestTranscription.segments {
          let start = offset + seg.timestamp
          self.words.append(["text": seg.substring, "start": start, "end": start + seg.duration])
        }
        self.run(pcm, ranges, index + 1, retried: false)
        return
      }
      let ns = (error ?? NSError(domain: "VideoSpeech", code: -1)) as NSError
      // "Konuşma algılanmadı" (kAFAssistantErrorDomain 1110; sunucu modunda bazen
      // 203 "Retry"): boş parça, hata değil — o parçadan kelime gelmez.
      if ns.domain == "kAFAssistantErrorDomain" && (ns.code == 1110 || ns.code == 203) {
        self.run(pcm, ranges, index + 1, retried: false)
        return
      }
      // Cihaz üstü model yok/inmedi: aynı parçayı bir kez sunucu moduyla dene.
      if self.useOnDevice && !retried {
        self.useOnDevice = false
        self.run(pcm, ranges, index, retried: true)
        return
      }
      let code = ns.domain == NSURLErrorDomain ? "speech_network" : "speech_unavailable"
      self.finish(.failure(VideoSpeechFailure(code: code, message: "\(ns.domain) \(ns.code): \(ns.localizedDescription)")))
    }

    task = recognizer.recognitionTask(with: request) { result, error in
      DispatchQueue.main.async { resume(error, result) }
    }

    var i = range.lowerBound
    let step = Int(VideoSpeechSession.rate)
    while i < range.upperBound {
      let n = min(step, range.upperBound - i)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)),
            let dst = buffer.floatChannelData?[0] else { break }
      buffer.frameLength = AVAudioFrameCount(n)
      for k in 0..<n {
        dst[k] = Float(pcm[i + k]) / 32768.0
      }
      request.append(buffer)
      i += n
    }
    request.endAudio()

    let work = DispatchWorkItem { [weak self] in
      guard let self = self, !self.finished, !handled else { return }
      handled = true
      self.task?.cancel()
      self.finish(.failure(VideoSpeechFailure(code: "speech_unavailable", message: "Tanıyıcı 60 sn yanıt vermedi")))
    }
    timeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
  }
}

/// Video Edit "Reelsi kaydet" (iOS): cihazda GERÇEK MP4 (K1 2026-11-21'de
/// kullanıcı kararıyla kaldırıldı). Android karşılığı ReelExportChannel.kt —
/// aynı spec: { w, h, durationMs, bg{type,path,fx,keepAudio},
/// elements[band{segments}|video{...}], audio[[{path,startMs,endMs}]] }.
///  1) Kareler: AVAssetWriter + Core Image; arka plan (PNG ya da video, efektli)
///     + z-sıralı bant PNG'leri + video katmanı kareleri (AVAssetReader, sıralı).
///  2) Ses varsa: AVMutableComposition (sessiz video + ses izleri) yeniden
///     kodlanarak dışa aktarılır (ses izleri karışır).
/// ponytail: Windows'ta derlenip cihazda DENENMEDİ; ilk iPhone derlemesinde doğrula.
final class ReelExportChannel {
  private static var instance: ReelExportChannel?
  private let channel: FlutterMethodChannel
  // Ana iş parçacığında yazılır, arka planda okunur → kilitli.
  private let lock = NSLock()
  private var _cancelled = false
  private var cancelled: Bool {
    get { lock.lock(); defer { lock.unlock() }; return _cancelled }
    set { lock.lock(); _cancelled = newValue; lock.unlock() }
  }
  private var busy = false

  static func register(messenger: FlutterBinaryMessenger) {
    instance = ReelExportChannel(messenger: messenger)
  }

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "kurandakimesaj/reel_export", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "export":
        guard !self.busy, let spec = call.arguments as? [String: Any] else {
          result(FlutterError(code: "busy", message: "Bir dışa aktarma zaten sürüyor.", details: nil))
          return
        }
        self.busy = true
        self.cancelled = false
        DispatchQueue.global(qos: .userInitiated).async {
          let out: Result<URL, Error>
          do { out = .success(try self.render(spec)) } catch { out = .failure(error) }
          DispatchQueue.main.async {
            self.busy = false
            switch out {
            case .success(let url): result(["path": url.path])
            case .failure(let e):
              result(FlutterError(
                code: "export_failed",
                message: self.cancelled ? "İptal edildi" : "Video hazırlanamadı (\(e.localizedDescription)).",
                details: nil))
            }
          }
        }
      case "cancel":
        self.cancelled = true
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func progress(_ p: Double) {
    DispatchQueue.main.async { self.channel.invokeMethod("progress", arguments: p) }
  }

  struct ExportError: LocalizedError {
    let errorDescription: String?
    init(_ m: String) { errorDescription = m }
  }

  // MARK: - Efekt (Flutter FxView sırası: renk → bulanıklık → kırp → aynala → döndür)

  private static func applyFx(_ input: CIImage, _ fx: [String: Any]?) -> CIImage {
    guard let fx = fx else { return input }
    var img = input
    let ext = input.extent
    if let m = (fx["matrix"] as? [NSNumber])?.map({ CGFloat($0.doubleValue) }), m.count == 20,
       let f = CIFilter(name: "CIColorMatrix") {
      f.setValue(img, forKey: kCIInputImageKey)
      f.setValue(CIVector(x: m[0], y: m[1], z: m[2], w: m[3]), forKey: "inputRVector")
      f.setValue(CIVector(x: m[5], y: m[6], z: m[7], w: m[8]), forKey: "inputGVector")
      f.setValue(CIVector(x: m[10], y: m[11], z: m[12], w: m[13]), forKey: "inputBVector")
      f.setValue(CIVector(x: m[15], y: m[16], z: m[17], w: m[18]), forKey: "inputAVector")
      f.setValue(CIVector(x: m[4] / 255, y: m[9] / 255, z: m[14] / 255, w: m[19] / 255),
                 forKey: "inputBiasVector")
      img = f.outputImage ?? img
    }
    if let blur = (fx["blur"] as? NSNumber)?.doubleValue, blur > 0 {
      img = img.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: ext)
    }
    if let c = (fx["crop"] as? [NSNumber])?.map({ CGFloat($0.doubleValue) }), c.count == 4 {
      // CI'de köken sol-alt: alttan kırpma y'yi kaydırır.
      let r = CGRect(x: ext.minX + ext.width * c[0], y: ext.minY + ext.height * c[3],
                     width: ext.width * (1 - c[0] - c[2]), height: ext.height * (1 - c[1] - c[3]))
      img = img.cropped(to: r)
    }
    if (fx["flipH"] as? Bool) == true {
      img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
    }
    if let q = (fx["q"] as? NSNumber)?.intValue, q != 0 {
      // Flutter saat yönünde; CI y-yukarı → negatif açı.
      img = img.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(q) * .pi / 2))
    }
    return img.transformed(by: CGAffineTransform(
      translationX: -img.extent.minX, y: -img.extent.minY))
  }

  /// Kaplayacak biçimde (cover) w×h'ye ölçekle ve ortala.
  private static func cover(_ img: CIImage, _ w: CGFloat, _ h: CGFloat) -> CIImage {
    let e = img.extent
    let s = max(w / e.width, h / e.height)
    let scaled = img.transformed(by: CGAffineTransform(scaleX: s, y: s))
    let se = scaled.extent
    return scaled.transformed(by: CGAffineTransform(
      translationX: (w - se.width) / 2 - se.minX, y: (h - se.height) / 2 - se.minY))
      .cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
  }

  // MARK: - Sıralı video karesi okuyucu

  private final class FrameReader {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private let orientation: CGImagePropertyOrientation
    private var current: CIImage?
    private var next: CMSampleBuffer?
    let durationSec: Double

    init?(path: String) {
      let asset = AVURLAsset(url: URL(fileURLWithPath: path))
      guard let track = asset.tracks(withMediaType: .video).first,
            let r = try? AVAssetReader(asset: asset) else { return nil }
      let o = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      ])
      o.alwaysCopiesSampleData = false
      guard r.canAdd(o) else { return nil }
      r.add(o)
      guard r.startReading() else { return nil }
      reader = r
      output = o
      durationSec = CMTimeGetSeconds(asset.duration)
      let t = track.preferredTransform
      if t.a == 0 && t.b == 1 && t.c == -1 && t.d == 0 {
        orientation = .right
      } else if t.a == 0 && t.b == -1 && t.c == 1 && t.d == 0 {
        orientation = .left
      } else if t.a == -1 && t.d == -1 {
        orientation = .down
      } else {
        orientation = .up
      }
    }

    /// [sec] anındaki kare (yoksa son kare).
    func frame(at sec: Double) -> CIImage? {
      while true {
        if next == nil { next = output.copyNextSampleBuffer() }
        guard let n = next else { break }
        let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(n))
        if pts > sec + 0.001 && current != nil { break }
        if let pb = CMSampleBufferGetImageBuffer(n) {
          current = CIImage(cvPixelBuffer: pb).oriented(orientation)
        }
        next = nil
      }
      return current
    }

    func cancel() { reader.cancelReading() }
  }

  private enum El {
    case band([(Double, Double, String)])
    case video(FrameReader, [String: Any])
  }

  private static func num(_ v: Any?) -> CGFloat {
    CGFloat((v as? NSNumber)?.doubleValue ?? 0)
  }

  // MARK: - Üretim

  private func render(_ spec: [String: Any]) throws -> URL {
    guard let wN = spec["w"] as? NSNumber, let hN = spec["h"] as? NSNumber,
          let durN = spec["durationMs"] as? NSNumber, let bg = spec["bg"] as? [String: Any],
          let bgPath = bg["path"] as? String else { throw ExportError("Geçersiz istek") }
    let w = wN.intValue, h = hN.intValue
    let W = CGFloat(w), H = CGFloat(h)
    let dur = durN.doubleValue / 1000
    let fps = 30.0
    let frames = max(1, Int((dur * fps).rounded()))
    let tmp = FileManager.default.temporaryDirectory
    let stamp = Int64(Date().timeIntervalSince1970 * 1000)
    let silent = tmp.appendingPathComponent("reel_v_\(stamp).mp4")
    let finalURL = tmp.appendingPathComponent("reel_\(stamp).mp4")
    let ctx = CIContext()

    // Arka plan.
    let bgIsVideo = (bg["type"] as? String) == "video"
    let bgFx = bg["fx"] as? [String: Any]
    let bgStill = bgIsVideo
      ? nil : CIImage(contentsOf: URL(fileURLWithPath: bgPath)).map { Self.cover($0, W, H) }
    let bgReader = bgIsVideo ? FrameReader(path: bgPath) : nil
    if !bgIsVideo && bgStill == nil { throw ExportError("Arka plan okunamadı") }

    // Üst öğeler (z-sırası).
    var els: [El] = []
    for e in (spec["elements"] as? [[String: Any]]) ?? [] {
      if e["type"] as? String == "band" {
        let segs = ((e["segments"] as? [[String: Any]]) ?? []).compactMap { s -> (Double, Double, String)? in
          guard let a = s["startMs"] as? NSNumber, let b = s["endMs"] as? NSNumber,
                let p = s["path"] as? String else { return nil }
          return (a.doubleValue / 1000, b.doubleValue / 1000, p)
        }
        els.append(.band(segs))
      } else if e["type"] as? String == "video", let p = e["path"] as? String,
                let r = FrameReader(path: p) {
        els.append(.video(r, e))
      }
    }
    defer {
      bgReader?.cancel()
      for case .video(let r, _) in els { r.cancel() }
    }
    var bandPath: String?
    var bandImage: CIImage?

    // Yazıcı.
    let writer = try AVAssetWriter(outputURL: silent, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
      ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? ExportError("Yazıcı açılamadı") }
    writer.startSession(atSourceTime: .zero)
    var succeeded = false
    defer {
      if writer.status == .writing { writer.cancelWriting() }
      if !succeeded {
        try? FileManager.default.removeItem(at: silent)
        try? FileManager.default.removeItem(at: finalURL)
      }
    }
    let rect = CGRect(x: 0, y: 0, width: W, height: H)

    for i in 0..<frames {
      // Kare başına Core Image/CVPixelBuffer geçicileri hemen bırakılsın (bellek).
      try autoreleasepool {
      if cancelled { throw ExportError("İptal edildi") }
      let t = Double(i) / fps
      var img = CIImage(color: .black).cropped(to: rect)
      if let s = bgStill {
        img = s.composited(over: img)
      } else if let f = bgReader?.frame(at: t) {
        img = Self.cover(Self.applyFx(f, bgFx), W, H).composited(over: img)
      }
      for el in els {
        switch el {
        case .band(let segs):
          guard let seg = segs.first(where: { t >= $0.0 && t < $0.1 }) else { continue }
          if seg.2 != bandPath {
            bandPath = seg.2
            bandImage = CIImage(contentsOf: URL(fileURLWithPath: seg.2)).map {
              $0.transformed(by: CGAffineTransform(
                scaleX: W / $0.extent.width, y: H / $0.extent.height))
            }
          }
          if let b = bandImage { img = b.composited(over: img) }
        case .video(let r, let e):
          let start = Double(Self.num(e["startMs"])) / 1000
          let end = Double(Self.num(e["endMs"])) / 1000
          let local = t - start
          guard t >= start, t < end, local < r.durationSec,
                let raw = r.frame(at: local) else { continue }
          let fxd = Self.applyFx(raw, e["fx"] as? [String: Any])
          let dw = Self.num(e["w"]), dh = Self.num(e["h"])
          let fe = fxd.extent
          guard fe.width > 0, fe.height > 0, dw > 0, dh > 0 else { continue }
          // Ölçek → merkeze al → döndür (Flutter saat yönü; CI y-yukarı) → yerleştir.
          var layer = fxd
            .transformed(by: CGAffineTransform(scaleX: dw / fe.width, y: dh / fe.height))
            .transformed(by: CGAffineTransform(translationX: -dw / 2, y: -dh / 2))
            .transformed(by: CGAffineTransform(rotationAngle: -Self.num(e["rotation"])))
            .transformed(by: CGAffineTransform(
              translationX: Self.num(e["cx"]), y: H - Self.num(e["cy"])))
          let alpha = (e["opacity"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 1
          if alpha < 1, let f = CIFilter(name: "CIColorMatrix") {
            f.setValue(layer, forKey: kCIInputImageKey)
            f.setValue(CIVector(x: 0, y: 0, z: 0, w: alpha), forKey: "inputAVector")
            layer = f.outputImage ?? layer
          }
          img = layer.composited(over: img)
        }
      }
      while !input.isReadyForMoreMediaData {
        if cancelled { throw ExportError("İptal edildi") }
        usleep(2000)
      }
      guard let pool = adaptor.pixelBufferPool else { throw ExportError("Tampon yok") }
      var pb: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
      guard let buffer = pb else { throw ExportError("Tampon ayrılamadı") }
      ctx.render(img.cropped(to: rect), to: buffer, bounds: rect,
                 colorSpace: CGColorSpaceCreateDeviceRGB())
      guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30)) else {
        throw writer.error ?? ExportError("Kare yazılamadı")
      }
      if i % 15 == 0 { progress(Double(i) / Double(frames) * 85) }
      }
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? ExportError("Yazılamadı") }

    // Ses.
    let keepBgAudio = bgIsVideo && (bg["keepAudio"] as? Bool) == true
    let audioSeqs = (spec["audio"] as? [[[String: Any]]]) ?? []
    if !keepBgAudio && audioSeqs.isEmpty {
      progress(100)
      succeeded = true
      return silent
    }

    let comp = AVMutableComposition()
    let total = CMTime(seconds: dur, preferredTimescale: 600)
    let vAsset = AVURLAsset(url: silent)
    if let vt = vAsset.tracks(withMediaType: .video).first,
       let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
      try ct.insertTimeRange(CMTimeRange(start: .zero, duration: vAsset.duration), of: vt, at: .zero)
    }
    func addAudio(_ path: String, from: Double, to: Double, at: CMTime,
                  into track: AVMutableCompositionTrack) throws -> CMTime {
      let a = AVURLAsset(url: URL(fileURLWithPath: path))
      guard let src = a.tracks(withMediaType: .audio).first else { return at }
      let start = CMTime(seconds: from, preferredTimescale: 600)
      var len = CMTimeSubtract(CMTime(seconds: to, preferredTimescale: 600), start)
      len = CMTimeMinimum(len, CMTimeSubtract(src.timeRange.end, start))
      len = CMTimeMinimum(len, CMTimeSubtract(total, at))
      if CMTimeCompare(len, .zero) <= 0 { return at }
      try track.insertTimeRange(CMTimeRange(start: start, duration: len), of: src, at: at)
      return CMTimeAdd(at, len)
    }
    if keepBgAudio,
       let t = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
      _ = try addAudio(bgPath, from: 0, to: dur, at: .zero, into: t)
    }
    for seq in audioSeqs {
      guard let t = comp.addMutableTrack(
        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
      var cursor = CMTime.zero
      for item in seq {
        guard let p = item["path"] as? String else { continue }
        cursor = try addAudio(p, from: Double(Self.num(item["startMs"])) / 1000,
                              to: Double(Self.num(item["endMs"])) / 1000, at: cursor, into: t)
      }
    }
    guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
      throw ExportError("Ses eklenemedi")
    }
    export.outputURL = finalURL
    export.outputFileType = .mp4
    let sem = DispatchSemaphore(value: 0)
    export.exportAsynchronously { sem.signal() }
    // İptal ses aşamasında da işlesin.
    while sem.wait(timeout: .now() + 0.2) == .timedOut {
      if cancelled { export.cancelExport() }
    }
    try? FileManager.default.removeItem(at: silent)
    if cancelled { throw ExportError("İptal edildi") }
    guard export.status == .completed else { throw export.error ?? ExportError("Ses eklenemedi") }
    progress(100)
    succeeded = true
    return finalURL
  }
}
