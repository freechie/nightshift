import CNightshift
import os

private let log = Logger(subsystem: "io.github.freechie.nightshift.swift", category: "warmth")

@MainActor
final class NightShiftClient: WarmthSource {
  private let client: CBBlueLightClient
  // Last known enabled state. Lets stage skip getStatus (~1ms with setStrength) while on.
  private var liveOn = false

  init?() {
    guard let client = makeClient() else { return nil }
    self.client = client
  }

  func read() -> WarmthReading {
    var stored = 0
    var status = BLStatus()
    let strength = readStrength(client, &stored) ? stored : nil
    let enabled = readStatus(client, &status) ? status.enabled.boolValue : nil
    if let enabled { liveOn = enabled }
    return reading(strength: strength, enabled: enabled)
  }

  // Live drag: an uncommitted strength paints while the mouse button is down;
  // a committed one, or setEnabled, waits for release. Release does the full
  // write. Off needs one full write to turn on.
  func stage(_ warmth: Warmth) {
    var status = BLStatus()
    if warmth.percent >= 1, !liveOn, readStatus(client, &status), !status.enabled.boolValue {
      _ = write(warmth)
      return
    }
    if !previewStrength(client, warmth.percent) {
      log.error("previewStrength failed for \(warmth.percent, privacy: .public)%")
    }
  }

  // Live menu: drag stages on this client. Warmth, max, and full commit through
  // RampEngine. Max, full, and collapse live in the Swift support folder (MenuFiles.live()).
  func menuFacade(files: MenuFiles = .live()) -> MenuFacade {
    MenuFacade(
      warmth: self,
      ramp: RampEngine(hardware: self, files: files),
      files: files,
      schedule: { self.readScheduleMode() },
      changeSchedule: { self.writeScheduleMode($0) },
      darkMode: { nsSwiftDarkMode() },
      changeDarkMode: { nsSwiftSetDarkMode($0) },
      trueTone: { self.readTrueTone() },
      changeTrueTone: { nsSwiftSetTrueTone($0) },
      customWindow: { self.readCustomWindow() },
      changeCustomWindow: { self.writeCustomWindow(from: $0, to: $1) },
      screen: { self.readScreen() }
    )
  }

  // The saved custom window, including while another schedule mode is active,
  // so the Custom row can show Turn On and Turn Off before the mode switches.
  private func readCustomWindow() -> CustomHours? {
    var status = BLStatus()
    guard readStatus(client, &status) else { return nil }
    return hours(in: status)
  }

  // Snapshot path. One status read covers warmth, schedule, custom hours, and Full at.
  private func readScreen() -> NightShiftScreen {
    var status = BLStatus()
    let read = readStatus(client, &status)
    var stored = 0
    let strength = readStrength(client, &stored) ? stored : nil
    guard read else {
      return NightShiftScreen(
        warmth: reading(strength: strength, enabled: nil),
        schedule: .off,
        customHours: nil,
        status: nil
      )
    }
    liveOn = status.enabled.boolValue
    let enabled = status.enabled.boolValue
    let customHours = hours(in: status)
    guard let mode = ScheduleMode(rawValue: Int(status.mode)) else {
      return NightShiftScreen(
        warmth: reading(strength: strength, enabled: enabled),
        schedule: .off,
        customHours: customHours,
        status: nil
      )
    }
    return NightShiftScreen(
      warmth: reading(strength: strength, enabled: enabled),
      schedule: mode,
      customHours: customHours,
      status: nightShiftStatus(mode: mode, enabled: enabled, hours: customHours)
    )
  }

  private func hours(in status: BLStatus) -> CustomHours? {
    CustomHours(
      from: Int(status.schedule.from.hour) * 60 + Int(status.schedule.from.minute),
      to: Int(status.schedule.to.hour) * 60 + Int(status.schedule.to.minute)
    )
  }

  private func nightShiftStatus(mode: ScheduleMode, enabled: Bool, hours: CustomHours?) -> NightShiftStatus {
    var window: ScheduleWindow?
    if mode == .custom, let hours, let start = Minute(hours.from), let end = Minute(hours.to) {
      window = ScheduleWindow(start: start, end: end)
    }
    return NightShiftStatus(mode: mode, window: window, enabled: enabled)
  }

  private func writeCustomWindow(from: Int, to: Int) -> Bool {
    guard CustomHours(from: from, to: to) != nil else { return false }
    return nsSwiftSetSchedule(client, Int32(from), Int32(to))
  }

  private func readScheduleMode() -> ScheduleMode {
    var status = BLStatus()
    guard readStatus(client, &status), let mode = ScheduleMode(rawValue: Int(status.mode)) else {
      return .off
    }
    return mode
  }

  private func writeScheduleMode(_ mode: ScheduleMode) -> Bool {
    nsSwiftSetMode(client, Int32(mode.rawValue))
  }

  private func readTrueTone() -> Bool? {
    var enabled = ObjCBool(false)
    guard nsSwiftReadTrueTone(&enabled) else { return nil }
    return enabled.boolValue
  }
}

// Thin C wrappers. The ramp reads schedule and license fresh on every call.
extension NightShiftClient: RampHardware {
  func nightShift() -> NightShiftStatus? {
    var status = BLStatus()
    guard readStatus(client, &status), let mode = ScheduleMode(rawValue: Int(status.mode)) else {
      return nil
    }
    let enabled = status.enabled.boolValue
    liveOn = enabled
    return nightShiftStatus(mode: mode, enabled: enabled, hours: hours(in: status))
  }

  func strength() -> Int? {
    var stored = 0
    return readStrength(client, &stored) ? stored : nil
  }

  // applyStrength turns Night Shift on for >0.
  func write(_ warmth: Warmth) -> Int? {
    var stored = 0
    guard applyStrength(client, warmth.percent, &stored) else {
      log.error("applyStrength failed for \(warmth.percent, privacy: .public)%")
      return nil
    }
    liveOn = warmth.percent >= 1
    return stored
  }

  // Strength only. stage() would flush setEnabled(true) and turn Night Shift
  // on before the schedule does.
  func arm() -> Bool {
    stageStrength(client, 1)
  }

  func licensed() -> Bool { rampLicensed() }

  func minuteNow() -> Minute? { Minute(minute(of: Date())) }
}
