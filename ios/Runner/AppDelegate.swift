import Flutter
import UIKit
import AVFoundation
import EventKit
import PushKit
#if canImport(AlarmKit) && canImport(SwiftUI)
import AlarmKit
import SwiftUI
#endif
#if canImport(flutter_callkit_incoming)
import flutter_callkit_incoming
#endif
#if canImport(GoogleMaps)
import GoogleMaps
#endif
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseMessaging)
import FirebaseMessaging
#endif
import UserNotifications

#if canImport(AlarmKit) && canImport(SwiftUI)
@available(iOS 26.0, *)
nonisolated struct ApothicareAlarmMetadata: AlarmMetadata {}
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, PKPushRegistryDelegate {
  private var calendarChannel: FlutterMethodChannel?
  private var authConfigChannel: FlutterMethodChannel?
  private var callAudioChannel: FlutterMethodChannel?
  private var callAudioPlayer: AVAudioPlayer?
  private var treatmentAlarmChannel: FlutterMethodChannel?
  private var treatmentAlarmPlayer: AVAudioPlayer?
  private var voipRegistry: PKPushRegistry?
  private var ringCancelTimer: Timer?
  private var activeRingingCallId: String?
  private var activeRingingCallUuid: String?
  private var ringCancelPollCount: Int = 0
  private let calendarSyncQueue = DispatchQueue(label: "tn.apothicare.calendarSync")

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    #if canImport(GoogleMaps)
    GMSServices.provideAPIKey("AIzaSyCouk0OQNVCbuxgDSQAC2C5xi7jF93Zus8")
    #endif

    #if canImport(FirebaseCore)
    // Configure Firebase safely only if GoogleService-Info.plist is bundled
    if FirebaseApp.app() == nil,
       Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
      FirebaseApp.configure()
    }
    #endif

    // Set notification delegate and register for APNs without prompting during launch
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    application.registerForRemoteNotifications()

    let voip = PKPushRegistry(queue: DispatchQueue.main)
    voip.delegate = self
    voip.desiredPushTypes = [.voIP]
    self.voipRegistry = voip

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "apothicare/calendar_sync",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] (call, result) in
      if call.method == "syncGardes" {
        let args = call.arguments as? [String: Any]
        let events = args?["events"] as? [[String: Any]] ?? []
        self?.syncGardesToEventKit(events: events, result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.calendarChannel = channel

    let authChannel = FlutterMethodChannel(
      name: "apothicare/native_auth_config",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    authChannel.setMethodCallHandler { (call, result) in
      if call.method == "getGoogleIosConfig" {
        var clientId = (Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String ?? "")
          .trimmingCharacters(in: .whitespacesAndNewlines)
        var reversedClientId = ""

        if let plistPath = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let plist = NSDictionary(contentsOfFile: plistPath) {
          if clientId.isEmpty {
            clientId = (plist["CLIENT_ID"] as? String ?? "")
              .trimmingCharacters(in: .whitespacesAndNewlines)
          }
          reversedClientId = (plist["REVERSED_CLIENT_ID"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if reversedClientId.isEmpty && !clientId.isEmpty {
          reversedClientId = clientId.split(separator: ".").reversed().joined(separator: ".")
        }

        var schemes: [String] = []
        if let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
          for urlType in urlTypes {
            if let urlSchemes = urlType["CFBundleURLSchemes"] as? [String] {
              schemes.append(contentsOf: urlSchemes)
            }
          }
        }

        let hasUrlScheme = !reversedClientId.isEmpty && schemes.contains(reversedClientId)
        result([
          "configured": (!clientId.isEmpty && hasUrlScheme),
          "clientId": clientId,
        ])
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.authConfigChannel = authChannel

    let audioChannel = FlutterMethodChannel(
      name: "apothicare/call_audio",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    audioChannel.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "startOutgoingRingback":
        let args = call.arguments as? [String: Any]
        let speaker = (args?["speaker"] as? Bool) ?? false
        self?.startCallTone(isRingback: true, speaker: speaker)
        result(true)
      case "startIncomingRingtone":
        self?.startCallTone(isRingback: false, speaker: true)
        result(true)
      case "stopCallTones":
        self?.stopCallTones()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.callAudioChannel = audioChannel

    let alarmChannel = FlutterMethodChannel(
      name: "apothicare/treatment_alarm",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    alarmChannel.setMethodCallHandler { [weak self] (call, result) in
      switch call.method {
      case "playAlarmSound":
        self?.playTreatmentAlarmSound()
        result(true)
      case "stopAlarmSound":
        self?.stopTreatmentAlarmSound()
        result(true)
      case "scheduleAlarmKit":
        let args = call.arguments as? [String: Any] ?? [:]
        self?.scheduleAlarmKitIfAvailable(args: args, result: result)
      case "cancelAllAlarms":
        self?.cancelAllAlarmKitAlarms()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.treatmentAlarmChannel = alarmChannel
  }

  private let alarmKitIdsDefaultsKey = "apothicare_alarmkit_ids"

  private func scheduleAlarmKitIfAvailable(args: [String: Any], result: @escaping FlutterResult) {
    #if canImport(AlarmKit) && canImport(SwiftUI)
    if #available(iOS 26.0, *) {
      let alarmIdInt = (args["alarmId"] as? NSNumber)?.uint64Value ?? 100001
      let produit = (args["produit"] as? String) ?? "Médicament"
      let timeStr = (args["timeStr"] as? String) ?? ""
      let isArabic = (args["isArabic"] as? Bool) ?? false
      let repeatDaily = (args["repeatDaily"] as? Bool) ?? true
      let hour = (args["hour"] as? NSNumber)?.intValue ?? 8
      let minute = (args["minute"] as? NSNumber)?.intValue ?? 0
      let triggerAtMillis = (args["triggerAtMillis"] as? NSNumber)?.doubleValue ?? 0

      let uuidStr = String(format: "00000000-0000-4000-8000-%012llu", alarmIdInt)
      guard let uuid = UUID(uuidString: uuidStr) else {
        result(false)
        return
      }

      Task {
        let manager = AlarmManager.shared
        var authorized = false
        switch manager.authorizationState {
        case .authorized:
          authorized = true
        case .notDetermined:
          do {
            let state = try await manager.requestAuthorization()
            authorized = (state == .authorized)
          } catch {
            authorized = false
          }
        default:
          authorized = false
        }

        guard authorized else {
          DispatchQueue.main.async { result(false) }
          return
        }

        let titleText = isArabic
          ? "⏰ \(produit)\(timeStr.isEmpty ? "" : " • \(timeStr)")"
          : "⏰ \(produit)\(timeStr.isEmpty ? "" : " • \(timeStr)")"
        let stopText = isArabic ? "تم التناول ✓" : "Pris ✓"
        let snoozeText = isArabic ? "تذكير (+10 د)" : "Rappeler (+10 min)"

        let alertPresentation = AlarmPresentation.Alert(
          title: LocalizedStringResource(stringLiteral: titleText),
          stopButton: AlarmButton(
            text: LocalizedStringResource(stringLiteral: stopText),
            textColor: .white,
            systemImageName: "checkmark.circle.fill"
          ),
          secondaryButton: AlarmButton(
            text: LocalizedStringResource(stringLiteral: snoozeText),
            textColor: .white,
            systemImageName: "clock.arrow.circlepath"
          ),
          secondaryButtonBehavior: .countdown
        )

        let presentation = AlarmPresentation(alert: alertPresentation)
        let attributes = AlarmAttributes<ApothicareAlarmMetadata>(
          presentation: presentation,
          metadata: ApothicareAlarmMetadata(),
          tintColor: Color(red: 0.443, green: 0.635, blue: 0.275)
        )

        let schedule: Alarm.Schedule
        if repeatDaily {
          let relTime = Alarm.Schedule.Relative.Time(hour: hour, minute: minute)
          schedule = .relative(.init(
            time: relTime,
            repeats: .weekly([.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday])
          ))
        } else if triggerAtMillis > 0 {
          schedule = .fixed(Date(timeIntervalSince1970: triggerAtMillis / 1000.0))
        } else {
          schedule = .fixed(Date().addingTimeInterval(600))
        }

        let config = AlarmManager.AlarmConfiguration<ApothicareAlarmMetadata>(
          countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: 600),
          schedule: schedule,
          attributes: attributes,
          sound: .named("apothicare_alarm.wav")
        )

        do {
          try? manager.cancel(id: uuid)
          _ = try await manager.schedule(id: uuid, configuration: config)
          var saved = UserDefaults.standard.stringArray(forKey: self.alarmKitIdsDefaultsKey) ?? []
          if !saved.contains(uuid.uuidString) {
            saved.append(uuid.uuidString)
            UserDefaults.standard.set(saved, forKey: self.alarmKitIdsDefaultsKey)
          }
          DispatchQueue.main.async { result(true) }
        } catch {
          print("[AlarmKit] schedule failed: \(error.localizedDescription)")
          DispatchQueue.main.async { result(false) }
        }
      }
      return
    }
    #endif
    result(false)
  }

  private func cancelAllAlarmKitAlarms() {
    #if canImport(AlarmKit)
    if #available(iOS 26.0, *) {
      let saved = UserDefaults.standard.stringArray(forKey: alarmKitIdsDefaultsKey) ?? []
      for idStr in saved {
        if let uuid = UUID(uuidString: idStr) {
          try? AlarmManager.shared.cancel(id: uuid)
        }
      }
      UserDefaults.standard.removeObject(forKey: alarmKitIdsDefaultsKey)
    }
    #endif
  }

  private func playTreatmentAlarmSound() {
    stopTreatmentAlarmSound()
    guard let url = Bundle.main.url(forResource: "apothicare_alarm", withExtension: "wav") else {
      return
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [.duckOthers])
      try session.setActive(true)
      let player = try AVAudioPlayer(contentsOf: url)
      player.numberOfLoops = 0 // Joue exactement 1 fois (8 secondes)
      player.volume = 1.0
      player.prepareToPlay()
      player.play()
      self.treatmentAlarmPlayer = player
    } catch {}
  }

  private func stopTreatmentAlarmSound() {
    treatmentAlarmPlayer?.stop()
    treatmentAlarmPlayer = nil
  }

  private func buildToneWavData(isRingback: Bool) -> Foundation.Data {
    let sampleRate = 22050
    let durationSec = isRingback ? 3.2 : 2.2
    let numSamples = Int(Double(sampleRate) * durationSec)
    let dataSize = numSamples * 2
    var data = Foundation.Data(capacity: 44 + dataSize)

    func appendUInt32LE(_ val: UInt32) {
      var v = val.littleEndian
      data.append(Foundation.Data(bytes: &v, count: 4))
    }
    func appendUInt16LE(_ val: UInt16) {
      var v = val.littleEndian
      data.append(Foundation.Data(bytes: &v, count: 2))
    }

    data.append("RIFF".data(using: .ascii)!)
    appendUInt32LE(UInt32(36 + dataSize))
    data.append("WAVE".data(using: .ascii)!)
    data.append("fmt ".data(using: .ascii)!)
    appendUInt32LE(16)
    appendUInt16LE(1)
    appendUInt16LE(1)
    appendUInt32LE(UInt32(sampleRate))
    appendUInt32LE(UInt32(sampleRate * 2))
    appendUInt16LE(2)
    appendUInt16LE(16)
    data.append("data".data(using: .ascii)!)
    appendUInt32LE(UInt32(dataSize))

    for i in 0..<numSamples {
      let t = Double(i) / Double(sampleRate)
      var env = 0.0
      if isRingback {
        if t <= 1.0 {
          env = min(min(1.0, t / 0.02), min(1.0, (1.0 - t) / 0.02))
        }
      } else {
        let b1 = (t >= 0.0 && t <= 0.42) ? min(min(1.0, t / 0.02), min(1.0, (0.42 - t) / 0.02)) : 0.0
        let b2 = (t >= 0.52 && t <= 0.94) ? min(min(1.0, (t - 0.52) / 0.02), min(1.0, (0.94 - t) / 0.02)) : 0.0
        env = max(b1, b2)
      }
      let f1 = isRingback ? 440.0 : 523.25
      let f2 = isRingback ? 480.0 : 659.25
      let sig = env * (0.5 * sin(2.0 * .pi * f1 * t) + 0.5 * sin(2.0 * .pi * f2 * t))
      let clamped = max(-32767.0, min(32767.0, sig * (isRingback ? 16000.0 : 22000.0)))
      var sample = Int16(clamped).littleEndian
      data.append(Foundation.Data(bytes: &sample, count: 2))
    }
    return data
  }

  private func startCallTone(isRingback: Bool, speaker: Bool) {
    stopCallTones()
    do {
      let session = AVAudioSession.sharedInstance()
      let opts: AVAudioSession.CategoryOptions = speaker ? [.defaultToSpeaker, .allowBluetooth, .mixWithOthers] : [.allowBluetooth, .mixWithOthers]
      try session.setCategory(.playAndRecord, mode: .voiceChat, options: opts)
      try session.setActive(true)
      let wav = buildToneWavData(isRingback: isRingback)
      let player = try AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue)
      player.numberOfLoops = -1
      player.volume = isRingback ? 0.65 : 0.9
      player.prepareToPlay()
      player.play()
      self.callAudioPlayer = player
    } catch {}
  }

  private func stopCallTones() {
    callAudioPlayer?.stop()
    callAudioPlayer = nil
  }

  private func isApothicareEvent(_ event: EKEvent) -> Bool {
    let notes = event.notes ?? ""
    if notes.contains("[APOTHICARE-UID:") {
      return true
    }
    let title = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if title == "Semaine de Garde - Apothicare" {
      return true
    }
    if title.hasPrefix("Garde Jour Férié") && title.hasSuffix("- Apothicare") {
      return true
    }
    return false
  }

  private func deleteAllApothicareEvents(store: EKEventStore, events: [[String: Any]]) {
    let writableCalendars = store.calendars(for: .event).filter { $0.allowsContentModifications }
    guard !writableCalendars.isEmpty else { return }

    let now = Date()
    let oneYearSeconds: TimeInterval = 365 * 86400
    var minDate = now.addingTimeInterval(-oneYearSeconds)
    var maxDate = now.addingTimeInterval(oneYearSeconds * 2)

    for ev in events {
      if let startNum = ev["startMs"] as? NSNumber {
        let d = Date(timeIntervalSince1970: startNum.doubleValue / 1000.0).addingTimeInterval(-30 * 86400)
        if d < minDate { minDate = d }
      }
      if let endNum = ev["endMs"] as? NSNumber {
        let d = Date(timeIntervalSince1970: endNum.doubleValue / 1000.0).addingTimeInterval(30 * 86400)
        if d > maxDate { maxDate = d }
      }
    }

    // EventKit limite predicateForEvents à ~4 ans par requête : on découpe par fenêtres de 3 ans
    let windowSeconds: TimeInterval = 3 * 365 * 86400
    var removedIds = Set<String>()
    var chunkStart = minDate
    while chunkStart < maxDate {
      let chunkEnd = min(chunkStart.addingTimeInterval(windowSeconds), maxDate)
      let predicate = store.predicateForEvents(
        withStart: chunkStart,
        end: chunkEnd,
        calendars: writableCalendars
      )
      for existing in store.events(matching: predicate) where isApothicareEvent(existing) {
        let eid = existing.eventIdentifier ?? UUID().uuidString
        if removedIds.insert(eid).inserted {
          try? store.remove(existing, span: .thisEvent, commit: false)
        }
      }
      chunkStart = chunkEnd
    }
  }

  private func syncGardesToEventKit(events: [[String: Any]], result: @escaping FlutterResult) {
    let store = EKEventStore()
    let completion: (Bool, Error?) -> Void = { [weak self] granted, _ in
      guard let self = self else { return }
      if !granted {
        DispatchQueue.main.async {
          result(["success": false, "reason": "permission_denied", "synced": 0])
        }
        return
      }
      self.calendarSyncQueue.async {
        guard let calendar = store.defaultCalendarForNewEvents else {
          DispatchQueue.main.async {
            result(["success": false, "reason": "no_calendar_found", "synced": 0])
          }
          return
        }

        // Toujours supprimer tous les événements Apothicare existants avant d'insérer les nouveaux
        self.deleteAllApothicareEvents(store: store, events: events)

        var syncedCount = 0
        for ev in events {
          guard let uid = ev["uid"] as? String,
                let startNum = ev["startMs"] as? NSNumber,
                let endNum = ev["endMs"] as? NSNumber else { continue }
          let title = (ev["title"] as? String) ?? "Garde Pharmacie"
          let desc = (ev["description"] as? String) ?? ""
          let location = (ev["location"] as? String) ?? ""
          let uidMarker = "[APOTHICARE-UID:\(uid)]"
          let startDate = Date(timeIntervalSince1970: startNum.doubleValue / 1000.0)
          let endDate = Date(timeIntervalSince1970: endNum.doubleValue / 1000.0)

          let targetEvent = EKEvent(eventStore: store)
          targetEvent.calendar = calendar
          targetEvent.title = title
          targetEvent.location = location
          targetEvent.startDate = startDate
          targetEvent.endDate = endDate
          targetEvent.isAllDay = true
          targetEvent.notes = desc.contains(uidMarker) ? desc : "\(desc)\n\(uidMarker)"
          targetEvent.addAlarm(EKAlarm(relativeOffset: -3600 * 9))
          do {
            try store.save(targetEvent, span: .thisEvent, commit: false)
            syncedCount += 1
          } catch {}
        }
        do {
          try store.commit()
        } catch {}
        DispatchQueue.main.async {
          result([
            "success": true,
            "synced": syncedCount,
            "accountName": calendar.title,
            "isGoogle": calendar.title.lowercased().contains("gmail") || calendar.title.lowercased().contains("google")
          ])
        }
      }
    }

    if #available(iOS 17.0, *) {
      store.requestFullAccessToEvents(completion: completion)
    } else {
      store.requestAccess(to: .event, completion: completion)
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Foundation.Data
  ) {
    #if canImport(FirebaseMessaging)
    // Explicitly link APNs device token to Firebase Messaging (identical to React setup)
    Messaging.messaging().apnsToken = deviceToken
    #endif
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("[APNs Registration Failed] \(error.localizedDescription)")
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  // Ensure push notifications show heads-up banner even when app is active or in background
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let content = notification.request.content
    let category = content.categoryIdentifier
    let payloadStr = (content.userInfo["payload"] as? String) ?? ""
    if category == "apothicare_alarm_fr" ||
       category == "apothicare_alarm_ar" ||
       payloadStr.contains("rappel_medicament") {
      // En premier plan sur iOS : ouvrir directement l'écran plein écran d'alarme Apothicare
      // avec les 2 boutons (Pris / +10 min) et la sonnerie complète de 8 secondes.
      DispatchQueue.main.async { [weak self] in
        self?.treatmentAlarmChannel?.invokeMethod("onAlarmFired", arguments: [
          "payload": payloadStr,
          "title": content.title,
          "body": content.body,
        ])
      }
      completionHandler([])
      return
    }
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .badge, .sound])
    } else {
      completionHandler([.alert, .badge, .sound])
    }
  }

  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    #if canImport(flutter_callkit_incoming)
    let rawType = (userInfo["type"] as? String) ?? ""
    if rawType == "call_cancel" {
      let rawCallId = (userInfo["callId"] as? String)
        ?? (userInfo["id"] as? String)
        ?? self.activeRingingCallId
        ?? ""
      if !rawCallId.isEmpty {
        let callUuid = toCallKitUuid(rawCallId)
        stopRingCancelWatcher()
        DispatchQueue.main.async {
          SwiftFlutterCallkitIncomingPlugin.ensureSharedInstance().saveEndCall(callUuid, 2)
        }
      }
    }
    #endif
    super.application(application, didReceiveRemoteNotification: userInfo, fetchCompletionHandler: completionHandler)
  }

  private func stopRingCancelWatcher() {
    ringCancelTimer?.invalidate()
    ringCancelTimer = nil
    activeRingingCallId = nil
    activeRingingCallUuid = nil
    ringCancelPollCount = 0
  }

  private func startRingCancelWatcher(rawCallId: String, callUuid: String, ringKey: String) {
    stopRingCancelWatcher()
    guard !rawCallId.isEmpty, !ringKey.isEmpty else { return }
    activeRingingCallId = rawCallId
    activeRingingCallUuid = callUuid
    ringCancelPollCount = 0

    let urlStr = "https://www.apothicare.tn/api/calls/\(rawCallId)/ring-status?k=\(ringKey)"
    guard let url = URL(string: urlStr) else { return }

    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.ringCancelTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
        guard let self = self else { return }
        self.ringCancelPollCount += 1
        if self.ringCancelPollCount > 40 {
          self.stopRingCancelWatcher()
          return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.0
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
          guard let self = self, let data = data else { return }
          guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
          let status = (json["status"] as? String) ?? ""
          if status == "accepted" || status == "active" || status == "connecting" {
            DispatchQueue.main.async { self.stopRingCancelWatcher() }
            return
          }
          if status == "cancelled" || status == "ended" || status == "rejected" || status == "missed" || status == "failed" {
            DispatchQueue.main.async {
              self.stopRingCancelWatcher()
              #if canImport(flutter_callkit_incoming)
              SwiftFlutterCallkitIncomingPlugin.ensureSharedInstance().saveEndCall(callUuid, 2)
              #endif
            }
          }
        }.resume()
      }
    }
  }

  // MARK: - PushKit VoIP (CallKit)
  private func toCallKitUuid(_ rawId: String) -> String {
    let trimmed = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
    if UUID(uuidString: trimmed) != nil {
      return trimmed.lowercased()
    }
    if let numeric = UInt64(trimmed) {
      return String(format: "00000000-0000-4000-8000-%012llu", numeric)
    }
    return UUID().uuidString.lowercased()
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didUpdate pushCredentials: PKPushCredentials,
    for type: PKPushType
  ) {
    let deviceToken = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
    #if canImport(flutter_callkit_incoming)
    SwiftFlutterCallkitIncomingPlugin.ensureSharedInstance().setDevicePushTokenVoIP(deviceToken)
    #endif
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didInvalidatePushTokenFor type: PKPushType
  ) {
    #if canImport(flutter_callkit_incoming)
    SwiftFlutterCallkitIncomingPlugin.ensureSharedInstance().setDevicePushTokenVoIP("")
    #endif
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    #if canImport(flutter_callkit_incoming)
    let raw = payload.dictionaryPayload
    let rawCallId = (raw["callId"] as? String) ?? (raw["id"] as? String) ?? UUID().uuidString
    let callUuid = toCallKitUuid(rawCallId)
    let nameCaller = (raw["nameCaller"] as? String) ?? (raw["callerName"] as? String) ?? "ApothiCare"
    let isVideo = (raw["isVideo"] as? Bool) ?? ((raw["callType"] as? String) == "video")
    let handle = (raw["handle"] as? String) ?? (isVideo ? "Appel vidéo Apothicare" : "Appel audio Apothicare")
    let callerAvatar = (raw["callerAvatar"] as? String) ?? ""

    var extraDict: [AnyHashable: Any] = raw
    extraDict["callId"] = rawCallId
    extraDict["callkitUuid"] = callUuid

    let args: [String: Any] = [
      "id": callUuid,
      "nameCaller": nameCaller,
      "appName": "ApothiCare",
      "handle": handle,
      "type": isVideo ? 1 : 0,
      "duration": 45000,
      "avatar": callerAvatar,
      "extra": extraDict,
      "ios": [
        "iconName": "CallKitLogo",
        "handleType": "generic",
        "supportsVideo": true,
        "maximumCallGroups": 1,
        "maximumCallsPerCallGroup": 1,
        "includesCallsInRecents": true,
        "configureAudioSession": true,
        "audioSessionMode": isVideo ? "videoChat" : "voiceChat",
        "audioSessionActive": true,
      ]
    ]
    let callData = flutter_callkit_incoming.Data(args: args)
    let plugin = SwiftFlutterCallkitIncomingPlugin.ensureSharedInstance()
    let ringKey = (raw["ringKey"] as? String) ?? ""
    plugin.showCallkitIncoming(callData, fromPushKit: true) { [weak self] in
      if !ringKey.isEmpty {
        self?.startRingCancelWatcher(rawCallId: rawCallId, callUuid: callUuid, ringKey: ringKey)
      }
      completion()
    }
    #else
    completion()
    #endif
  }
}
