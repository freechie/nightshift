import AppKit
import CNightshift
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let menuFacade: MenuFacade?
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private var panel: MenuPanel?
  private var rampTimer: Timer?
  private var barTitleTimer: Timer?
  private var barTitleText = ""
  private var barTitleVisible = false
  private var menuOpen = false
  private var cachedBarImage: NSImage?
  private var cachedBarTint: BarTint?
  // True while Color temp is mid-drag (stageWarmth). Blocks hotkey holds.
  private var warmthDragging = false
  private let settings = SettingsController()
  private let commands = CommandListener()

  init(menu: MenuFacade?) {
    menuFacade = menu
    super.init()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    statusItem.autosaveName = "nightshift-swift"
    statusItem.button?.toolTip = "Nightshift"
    readHourCycle()
    startCommandListener()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(systemColorsChanged(_:)),
      name: NSColor.systemColorsDidChangeNotification,
      object: nil
    )
    let distributed = DistributedNotificationCenter.default()
    distributed.addObserver(
      self,
      selector: #selector(systemColorsChanged(_:)),
      name: Notification.Name("AppleColorPreferencesChangedNotification"),
      object: nil
    )
    distributed.addObserver(
      self,
      selector: #selector(systemColorsChanged(_:)),
      name: Notification.Name("AppleInterfaceThemeChangedNotification"),
      object: nil
    )

    let panel = MenuPanel()
    panel.onIntent = { [weak self] intent in
      self?.perform(intent)
    }
    self.panel = panel

    let menu = NSMenu()
    // Items with no action stay enabled, so the sliders get drags (d:4561).
    menu.autoenablesItems = false
    menu.delegate = self
    let content = NSMenuItem()
    content.view = panel
    menu.addItem(content)
    menu.addItem(.separator())
    let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings(_:)), keyEquivalent: "")
    settingsItem.target = self
    menu.addItem(settingsItem)
    menu.addItem(
      NSMenuItem(
        title: "Quit Nightshift",
        action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"
      )
    )
    settings.onRefresh = { [weak self] in
      guard let self else { return }
      self.show(self.menuFacade?.snapshot() ?? .unavailable)
    }
    statusItem.menu = menu
    if let menuFacade {
      menuFacade.showWarmthInBar = menuBarWarmthShown()
    }
    show(menuFacade?.snapshot() ?? .unavailable)
    wireHotKeys()
    WarmthHotKeys.shared.start()
    startRampTimer()
  }

  func applicationWillTerminate(_ notification: Notification) {
    barTitleTimer?.invalidate()
    commands.stop()
    WarmthHotKeys.shared.stop()
  }

  // After max/full are loaded into RampEngine, before the first tick owns the
  // evening. A held lock leaves the menu running; the CLI keeps the other process.
  private func startCommandListener() {
    _ = commands.start { [weak self] line in
      MainActor.assumeIsolated {
        self?.handleCommand(line) ?? "failed"
      }
    }
  }

  private func handleCommand(_ line: String) -> String {
    guard let menuFacade else { return "failed" }
    let reply = menuFacade.reply(
      to: line,
      loginOn: { SMAppService.mainApp.status == .enabled },
      setLogin: { on in
        let service = SMAppService.mainApp
        do {
          if on { try service.register() } else { try service.unregister() }
        } catch {}
        if service.status == .requiresApproval { return "approval" }
        if (service.status == .enabled) != on { return "failed" }
        return on ? "on" : "off"
      }
    )
    show(menuFacade.snapshot())
    return reply
  }

  // 60s wall clock, fires once at launch (matches ObjC dispatch_walltime(NULL,0)).
  // .default mode: does not tick while the menu is tracking (avoids mid-drag retarget).
  private func startRampTimer() {
    let timer = Timer(
      timeInterval: 60,
      target: self,
      selector: #selector(rampTickTimerFired(_:)),
      userInfo: nil,
      repeats: true
    )
    RunLoop.main.add(timer, forMode: .default)
    rampTimer = timer
    timer.fire()
  }

  @objc private func rampTickTimerFired(_ timer: Timer) {
    rampTick()
  }

  // The menu is closed: this timer does not fire while it is tracking.
  // Update the bar. menuWillOpen reads the menu.
  private func rampTick() {
    guard let menuFacade else { return }
    if menuOpen {
      show(menuFacade.snapshotAfterTick())
      return
    }
    let reading = menuFacade.warmthAfterTick()
    guard let button = statusItem.button else { return }
    let title = statusItemTitle(for: reading, showWarmthInBar: menuFacade.showWarmthInBar)
    applyBarTitle(title, to: button)
  }

  func menuWillOpen(_ menu: NSMenu) {
    menuOpen = true
    show(menuFacade?.snapshot() ?? .unavailable)
    WarmthHotKeys.shared.menuWillOpen()
  }

  func menuDidClose(_ menu: NSMenu) {
    menuOpen = false
    WarmthHotKeys.shared.menuDidClose()
  }

  @objc private func showSettings(_ sender: Any?) {
    settings.show(facade: menuFacade) { [weak self] intent in
      self?.perform(intent)
    }
  }

  private func wireHotKeys() {
    let keys = WarmthHotKeys.shared
    keys.currentPercent = { [weak self] in
      guard let reading = self?.menuFacade?.snapshot().warmth else { return nil }
      switch reading {
      case .on(let warmth): return warmth.percent
      case .off: return 0
      case .unreadable, .unavailable: return nil
      }
    }
    keys.isSliderTracking = { [weak self] in
      self?.warmthDragging == true
    }
    keys.onPreview = { [weak self] percent in
      guard let self, let warmth = Warmth(percent) else { return }
      self.menuFacade?.stageWarmth(warmth)
      if let button = self.statusItem.button {
        let shown = self.menuFacade?.snapshot().showWarmthInBar ?? true
        self.applyBarTitle(shown ? "\(percent)%" : "", to: button)
      }
    }
    keys.onCommit = { [weak self] percent in
      guard let self, let warmth = Warmth(percent) else { return }
      self.warmthDragging = false
      self.show(self.menuFacade?.apply(.setWarmth(warmth)) ?? .unavailable)
    }
  }

  private func perform(_ intent: MenuIntent) {
    guard let menuFacade else { return }
    // Live drag skips snapshot, render, and bar title; the bar updates on release.
    if case .stageWarmth(let warmth) = intent {
      warmthDragging = true
      menuFacade.stageWarmth(warmth)
      return
    }
    warmthDragging = false
    show(menuFacade.apply(intent))
  }

  private func show(_ snapshot: MenuSnapshot) {
    panel?.render(snapshot)
    guard let button = statusItem.button else { return }
    let title = statusItemTitle(for: snapshot.warmth, showWarmthInBar: snapshot.showWarmthInBar)
    applyBarTitle(title, to: button)
  }

  private func applyBarTitle(_ title: String, to button: NSStatusBarButton) {
    let tint = barTint()
    if cachedBarImage == nil || cachedBarTint != tint {
      cachedBarImage = menuBarImage(for: tint)
      cachedBarTint = tint
    }
    if let cachedBarImage {
      button.image = cachedBarImage
    }
    let previous = barTitleText
    let reveal = menuBarTitleReveal(current: title, previous: previous, visible: barTitleVisible)
    barTitleText = reveal.text
    if reveal.visible {
      let changed = reveal.text != previous || !barTitleVisible
      barTitleVisible = true
      paintBarTitle(reveal.text, on: button)
      if changed {
        armBarTitleTimer()
      }
      return
    }
    barTitleVisible = false
    barTitleTimer?.invalidate()
    barTitleTimer = nil
    clearBarTitle(on: button)
  }

  private func paintBarTitle(_ title: String, on button: NSStatusBarButton) {
    let size = NSFont.systemFontSize(for: NSControl.ControlSize.regular)
    button.attributedTitle = NSAttributedString(
      string: title,
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular),
      ]
    )
    button.imagePosition = .imageLeading
  }

  private func clearBarTitle(on button: NSStatusBarButton) {
    button.title = button.image == nil ? "NS" : ""
    button.imagePosition = button.image == nil ? .imageLeading : .imageOnly
  }

  private func armBarTitleTimer() {
    barTitleTimer?.invalidate()
    let timer = Timer(
      timeInterval: menuBarTitleSeconds,
      target: self,
      selector: #selector(hideBarTitle),
      userInfo: nil,
      repeats: false
    )
    RunLoop.main.add(timer, forMode: .common)
    barTitleTimer = timer
  }

  @objc private func hideBarTitle() {
    barTitleTimer = nil
    barTitleVisible = false
    guard let button = statusItem.button else { return }
    clearBarTitle(on: button)
  }

  @objc private func systemColorsChanged(_ notification: Notification) {
    cachedBarImage = nil
    show(menuFacade?.snapshot() ?? .unavailable)
  }
}
