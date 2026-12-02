import AVFoundation
import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers
import SwiftUI
import ServiceManagement

class MainFlutterWindow: NSWindow {
  static weak var primary: MainFlutterWindow?
  private var widgetHost: MacWidgetHost?
  private var channels: [FlutterMethodChannel] = []
  private var players: [AVAudioPlayer] = []

  override func close() {
    // Keep the engine, repository and timer alive for floating panels.
    orderOut(nil)
  }

  override func awakeFromNib() {
    Self.primary = self
    let controller = FlutterViewController()
    contentViewController = controller
    title = "TodoNavi"
    isReleasedWhenClosed = false
    minSize = NSSize(width: 900, height: 600)
    setContentSize(NSSize(width: 1280, height: 800))
    center()
    isRestorable = true
    RegisterGeneratedPlugins(registry: controller)

    let files = FlutterMethodChannel(
      name: "life_manager/file_dialog", binaryMessenger: controller.engine.binaryMessenger)
    files.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      self.handleFileCall(call, result: result)
    }
    let sound = FlutterMethodChannel(
      name: "life_manager/sound", binaryMessenger: controller.engine.binaryMessenger)
    sound.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "stopAll":
        self.players.forEach { $0.stop() }
        self.players.removeAll()
        result(true)
      case "play":
        guard let args = call.arguments as? [String: Any],
              let name = args["name"] as? String,
              name.range(of: "^[a-z0-9_]+$", options: .regularExpression) != nil,
              let volume = args["volume"] as? Double,
              let frameworks = Bundle.main.privateFrameworksURL else {
          result(FlutterError(code: "invalid_sound", message: "Invalid sound arguments", details: nil))
          return
        }
        let url = frameworks.appendingPathComponent(
          "App.framework/Resources/flutter_assets/assets/sounds/\(name).wav")
        do {
          self.players.removeAll { !$0.isPlaying }
          let player = try AVAudioPlayer(contentsOf: url)
          player.volume = Float(max(0, min(1, volume)))
          self.players.append(player)
          result(player.play())
        } catch {
          result(FlutterError(code: "sound_failed", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let version = FlutterMethodChannel(
      name: "life_manager/window_theme", binaryMessenger: controller.engine.binaryMessenger)
    version.setMethodCallHandler { call, result in
      if call.method == "getVersion" {
        result(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    widgetHost = MacWidgetHost(window: self, messenger: controller.engine.binaryMessenger)
    channels = [files, sound, version]
    super.awakeFromNib()
  }

  private func handleFileCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "openResource" {
      guard let target = call.arguments as? String, !target.isEmpty else {
        result(FlutterError(code: "invalid_path", message: "A resource path is required", details: nil))
        return
      }
      let url: URL
      if let remote = URL(string: target),
         let scheme = remote.scheme?.lowercased(),
         ["https", "http", "mailto"].contains(scheme) {
        url = remote
      } else if target.hasPrefix("/") {
        url = URL(fileURLWithPath: target)
      } else {
        result(FlutterError(code: "invalid_path", message: "An absolute path or supported URL is required", details: nil))
        return
      }
      if NSWorkspace.shared.open(url) {
        result(nil)
      } else {
        result(FlutterError(code: "open_failed", message: "macOS could not open the resource", details: nil))
      }
      return
    }
    let saving = ["saveDatabase", "saveSettings"].contains(call.method)
    let settings = ["openSettings", "saveSettings"].contains(call.method)
    let database = ["openDatabase", "saveDatabase"].contains(call.method)
    guard saving || settings || database || ["openFile", "openFolder"].contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    let panel: NSSavePanel
    if saving {
      panel = NSSavePanel()
      panel.nameFieldStringValue = settings ? "todonavi-settings.json" : "life_manager.sqlite"
      panel.canCreateDirectories = true
    } else {
      let open = NSOpenPanel()
      open.canChooseDirectories = call.method == "openFolder"
      open.canChooseFiles = !open.canChooseDirectories
      open.allowsMultipleSelection = false
      panel = open
    }
    if settings {
      panel.allowedContentTypes = [.json]
    } else if database {
      panel.allowedContentTypes = ["sqlite", "sqlite3", "db"].compactMap {
        UTType(filenameExtension: $0)
      }
    }
    panel.beginSheetModal(for: self) { response in
      result(response == .OK ? panel.url?.path : nil)
    }
  }
}

// Native panels never open SQLite. All actions cross the main engine's channel.
private final class FloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

private struct PanelTask: Identifiable {
  let id: String
  let title: String
  let scheduled: String?
  let deadline: String?
  let inbox: Bool
  let updatedAt: String
  init?(_ value: [String: Any]) {
    guard let id = value["id"] as? String,
          let title = value["title"] as? String,
          let version = value["updatedAt"] as? String else { return nil }
    self.id = id; self.title = title; updatedAt = version
    scheduled = value["scheduled"] as? String
    deadline = value["deadline"] as? String
    inbox = value["inbox"] as? Bool ?? false
  }
  var arguments: [String: Any] { ["id": id, "updatedAt": updatedAt] }
}

private final class PanelModel: ObservableObject {
  @Published var snapshot: [String: Any] = [:]
  @Published var busy = false
  @Published var error: String?
  var action: (([String: Any], @escaping (Bool) -> Void) -> Void)?
  var openMain: ((String?) -> Void)?
  var chinese: Bool { snapshot["chinese"] as? Bool ?? true }
  var locked: Bool { snapshot["locked"] as? Bool ?? true }
  var today: String { snapshot["today"] as? String ?? Self.day(Date()) }
  var tasks: [PanelTask] {
    (snapshot["tasks"] as? [[String: Any]] ?? []).compactMap(PanelTask.init)
  }
  func text(_ en: String, _ zh: String) -> String { chinese ? zh : en }
  static func day(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
  func send(_ name: String, _ values: [String: Any] = [:], completion: ((Bool) -> Void)? = nil) {
    guard !busy else { completion?(false); return }
    busy = true; error = nil
    action?(["action": name].merging(values) { _, new in new }) { [weak self] success in
      self?.busy = false
      completion?(success)
    }
  }
}

private final class MacWidgetHost: NSObject, NSWindowDelegate {
  private weak var main: NSWindow?
  private let channel: FlutterMethodChannel
  private let preview: FlutterMethodChannel
  private let model = PanelModel()
  private var panels: [String: FloatingPanel] = [:]
  private var status: NSStatusItem?
  private var profile = "initial"
  private var ready = false
  private var suspended = false
  private var tasksMenu: NSMenuItem?
  private var calendarMenu: NSMenuItem?
  private var pinMenu: NSMenuItem?
  private var lockMenu: NSMenuItem?
  private let defaults = UserDefaults.standard
  private var activityMonitor: Any?
  private var lastActivity = Date.distantPast

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    main = window
    channel = FlutterMethodChannel(name: "life_manager/macos_widgets", binaryMessenger: messenger)
    preview = FlutterMethodChannel(name: "life_manager/widget_preview", binaryMessenger: messenger)
    super.init()
    NSLog("TodoNavi macOS floating-window host initialized")
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      do {
        switch call.method {
        case "snapshot":
          guard let snapshot = call.arguments as? [String: Any] else {
            throw NSError(domain: "TodoNavi", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid snapshot"])
          }
          let oldLanguage = self.model.chinese
          self.profile = snapshot["profile"] as? String ?? "default"
          self.model.snapshot = snapshot
          if !self.ready || oldLanguage != self.model.chinese { self.ready = true; self.installMenu() }
          if !self.suspended {
            for kind in ["tasks", "calendar"] {
              self.setVisible(kind, self.configuration(kind)["enabled"] as? Bool ?? false, persist: false)
            }
          }
          self.applyAppearance()
          result(nil)
        case "lock":
          self.model.snapshot["locked"] = true
          self.model.snapshot["tasks"] = []
          self.model.snapshot["events"] = []
          self.model.snapshot["sessions"] = []
          self.model.snapshot["timer"] = NSNull()
          result(nil)
        case "command":
          try self.command(call.arguments as? String ?? "")
          result(nil)
        case "readSettings":
          var startup = false
          if #available(macOS 13.0, *) { startup = SMAppService.mainApp.status == .enabled }
          result(["layoutLocked": self.flag("locked"), "launchAtSignIn": startup,
                  "backgroundOpacity": self.opacity])
        default: result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "widget_command_failed", message: error.localizedDescription, details: nil))
      }
    }
    preview.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "send",
            let args = call.arguments as? [String], args.count == 2,
            let data = args[1].dropFirst("preview-configuration ".count).data(using: .utf8),
            let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let kind = value["kind"] as? String else { result(false); return }
      if value["end"] as? Bool == true {
        self.model.send("refresh")
      } else if let config = value["configuration"] as? [String: Any] {
        var configs = self.model.snapshot["configs"] as? [String: Any] ?? [:]
        configs[kind] = config
        self.model.snapshot["configs"] = configs
        self.applyAppearance()
      }
      result(true)
    }
    model.action = { [weak self] values, completion in
      self?.channel.invokeMethod("action", arguments: values) { response in
        if let error = response as? FlutterError {
          self?.model.error = error.message ?? "Widget action failed"
          completion(false)
        } else { completion(true) }
      }
    }
    activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
      if let self = self, Date().timeIntervalSince(self.lastActivity) > 15 {
        self.lastActivity = Date()
        self.channel.invokeMethod("action", arguments: ["action": "activity"])
      }
      return event
    }
    model.openMain = { [weak self] id in
      self?.showMain()
      if let id = id { self?.model.send("openTask", ["id": id]) }
    }
  }

  deinit {
    if let monitor = activityMonitor { NSEvent.removeMonitor(monitor) }
    if let item = status { NSStatusBar.system.removeStatusItem(item) }
  }

  private func key(_ value: String) -> String { "widgets.\(profile).\(value)" }
  private func flag(_ value: String) -> Bool { defaults.bool(forKey: key(value)) }
  private var opacity: Int {
    defaults.object(forKey: key("opacity")) == nil ? 100 : defaults.integer(forKey: key("opacity"))
  }
  private var pinned: Bool {
    defaults.object(forKey: key("pinned")) == nil || flag("pinned")
  }
  private func configuration(_ kind: String) -> [String: Any] {
    (model.snapshot["configs"] as? [String: [String: Any]])?[kind] ?? [:]
  }
  private func installMenu() {
    if let old = status { NSStatusBar.system.removeStatusItem(old) }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "TodoNavi")
    let menu = NSMenu()
    func entry(_ en: String, _ zh: String, _ action: Selector) -> NSMenuItem {
      let value = NSMenuItem(title: model.text(en, zh), action: action, keyEquivalent: "")
      value.target = self; menu.addItem(value); return value
    }
    _ = entry("Open TodoNavi", "打开 TodoNavi", #selector(openMain))
    menu.addItem(.separator())
    tasksMenu = entry("Tasks window", "任务悬浮窗", #selector(toggleTasks))
    calendarMenu = entry("Calendar window", "日历悬浮窗", #selector(toggleCalendar))
    pinMenu = entry("Always on top", "始终置顶", #selector(togglePin))
    lockMenu = entry("Lock position and size", "锁定位置和尺寸", #selector(toggleLock))
    _ = entry("Reset window positions", "重置窗口位置", #selector(resetPositions))
    let opacityItem = NSMenuItem(title: model.text("Opacity", "透明度"), action: nil, keyEquivalent: "")
    let opacityMenu = NSMenu()
    for amount in [30, 50, 75, 100] {
      let option = NSMenuItem(title: "\(amount)%", action: #selector(changeOpacity(_:)), keyEquivalent: "")
      option.tag = amount; option.target = self; opacityMenu.addItem(option)
    }
    opacityItem.submenu = opacityMenu; menu.addItem(opacityItem)
    menu.addItem(.separator())
    _ = entry("Quit TodoNavi", "退出 TodoNavi", #selector(quit))
    item.menu = menu
    status = item
    if let windows = NSApp.windowsMenu {
      for tag in [74801, 74802] {
        if let old = windows.item(withTag: tag) { windows.removeItem(old) }
      }
      let tasks = NSMenuItem(title: model.text("Show Tasks Window", "显示任务悬浮窗"), action: #selector(revealTasks), keyEquivalent: "")
      tasks.target = self; tasks.tag = 74801; windows.addItem(tasks)
      let calendar = NSMenuItem(title: model.text("Show Calendar Window", "显示日历悬浮窗"), action: #selector(revealCalendar), keyEquivalent: "")
      calendar.target = self; calendar.tag = 74802; windows.addItem(calendar)
    }
    updateMenu()
  }
  private func updateMenu() {
    tasksMenu?.state = panels["tasks"]?.isVisible == true ? .on : .off
    calendarMenu?.state = panels["calendar"]?.isVisible == true ? .on : .off
    pinMenu?.state = pinned ? .on : .off
    lockMenu?.state = flag("locked") ? .on : .off
  }
  @objc private func openMain() { showMain() }
  private func showMain() {
    main?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc private func quit() { NSApp.terminate(nil) }
  @objc private func toggleTasks() { setVisible("tasks", panels["tasks"]?.isVisible != true, persist: true) }
  @objc private func toggleCalendar() { setVisible("calendar", panels["calendar"]?.isVisible != true, persist: true) }
  @objc private func revealTasks() { setVisible("tasks", true, persist: true) }
  @objc private func revealCalendar() { setVisible("calendar", true, persist: true) }
  @objc private func togglePin() {
    defaults.set(!pinned, forKey: key("pinned")); applyAppearance()
  }
  @objc private func toggleLock() {
    defaults.set(!flag("locked"), forKey: key("locked")); applyAppearance()
  }
  @objc private func changeOpacity(_ sender: NSMenuItem) {
    defaults.set(sender.tag, forKey: key("opacity")); applyAppearance()
  }
  @objc private func resetPositions() {
    for panel in panels.values { panel.center(); panel.makeKeyAndOrderFront(nil) }
  }
  private func setVisible(_ kind: String, _ visible: Bool, persist: Bool) {
    if persist {
      model.send("visibility", ["kind": kind, "enabled": visible]) { [weak self] ok in
        if ok {
          self?.setVisible(kind, visible, persist: false)
          if visible { self?.panels[kind]?.makeKeyAndOrderFront(nil) }
        }
      }
      return
    }
    if visible {
      let panel = panels[kind] ?? makePanel(kind)
      if !panel.isVisible { panel.orderFrontRegardless() }
      applyAppearance()
    } else { panels[kind]?.orderOut(nil) }
    updateMenu()
  }
  private func makePanel(_ kind: String) -> FloatingPanel {
    let panel = FloatingPanel(
      contentRect: NSRect(x: 120, y: 120, width: 390, height: 620),
      styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.title = kind == "tasks" ? model.text("TodoNavi · Tasks", "TodoNavi · 任务") : model.text("TodoNavi · Calendar", "TodoNavi · 日历")
    panel.minSize = NSSize(width: 330, height: kind == "calendar" ? 560 : 360)
    panel.hidesOnDeactivate = false
    panel.isFloatingPanel = true
    panel.becomesKeyOnlyIfNeeded = false
    panel.isReleasedWhenClosed = false
    panel.isExcludedFromWindowsMenu = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.delegate = self
    panel.identifier = NSUserInterfaceItemIdentifier(kind)
    panel.setFrameAutosaveName("TodoNavi-\(profile)-\(kind)")
    if let screen = NSScreen.main,
       !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
      panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 195, y: screen.visibleFrame.midY - 310))
    }
    panel.contentView = NSHostingView(rootView: FloatingWidgetView(model: model, kind: kind))
    panels[kind] = panel
    return panel
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if let kind = sender.identifier?.rawValue { setVisible(kind, false, persist: true) }
    return false
  }
  private func applyAppearance() {
    for (kind, panel) in panels {
      panel.title = kind == "tasks" ? model.text("TodoNavi · Tasks", "TodoNavi · 任务") : model.text("TodoNavi · Calendar", "TodoNavi · 日历")
      panel.level = pinned ? .floating : .normal
      let config = configuration(kind)
      let locked = flag("locked") || config["layoutLocked"] as? Bool == true
      panel.isMovable = !locked
      if locked { panel.styleMask.remove(.resizable) } else { panel.styleMask.insert(.resizable) }
      // Keep a nearly-transparent panel recoverable through the menu bar.
      panel.alphaValue = max(0.15, Double(opacity) / 100)
      switch defaults.string(forKey: key("theme")) ?? model.snapshot["theme"] as? String {
      case "dark": panel.appearance = NSAppearance(named: .darkAqua)
      case "light": panel.appearance = NSAppearance(named: .aqua)
      default: panel.appearance = nil
      }
    }
    updateMenu()
  }
  private func command(_ value: String) throws {
    switch value {
    case "show":
      setVisible("tasks", true, persist: true)
    case "calendar-show":
      setVisible("calendar", true, persist: true)
    case "hide": setVisible("tasks", false, persist: true)
    case "calendar-hide": setVisible("calendar", false, persist: true)
    case "toggle": toggleTasks()
    case "quick-add": setVisible("tasks", true, persist: true)
    case "restore", "reload-configuration":
      suspended = false
      for kind in ["tasks", "calendar"] {
        setVisible(kind, configuration(kind)["enabled"] as? Bool ?? false, persist: false)
      }
      model.send("refresh")
    case "exit": suspended = true; for panel in panels.values { panel.orderOut(nil) }; updateMenu()
    case "layout-lock", "layout-unlock":
      defaults.set(value == "layout-lock", forKey: key("locked")); applyAppearance()
    case "startup-on", "startup-off":
      if #available(macOS 13.0, *) {
        if value == "startup-on" { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
      } else {
        throw NSError(domain: "TodoNavi", code: 13, userInfo: [NSLocalizedDescriptionKey: "Launch at sign-in requires macOS 13 or newer."])
      }
    default:
      if value.hasPrefix("opacity-"), let amount = Int(value.dropFirst(8)), (0...100).contains(amount) {
        defaults.set(amount, forKey: key("opacity")); applyAppearance()
      } else if value.hasPrefix("theme-") {
        defaults.set(String(value.dropFirst(6)), forKey: key("theme")); applyAppearance()
      } else if value.hasPrefix("view-") {
        model.snapshot["view"] = String(value.dropFirst(5))
        setVisible("tasks", true, persist: true)
      } else { throw NSError(domain: "TodoNavi", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported widget command: \(value)"]) }
    }
  }
}

private struct FloatingWidgetView: View {
  @ObservedObject var model: PanelModel
  let kind: String
  @State private var input = ""
  @State private var view = "today"
  @State private var date = Date()
  @State private var editing: PanelTask?
  @State private var editedTitle = ""

  private var isCalendar: Bool { kind == "calendar" }
  private var tasks: [PanelTask] {
    model.tasks.filter { task in
      if isCalendar { return task.scheduled == PanelModel.day(date) || task.deadline == PanelModel.day(date) }
      switch view {
      case "inbox": return task.inbox
      case "upcoming": return (task.scheduled ?? "") > model.today || (task.deadline ?? "") > model.today
      case "all": return true
      default: return task.scheduled == model.today || (task.deadline.map { $0 <= model.today } ?? false)
      }
    }
  }
  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Text("TodoNavi").font(.headline)
        Spacer()
        Button { model.send("refresh") } label: { Image(systemName: "arrow.clockwise") }
          .help(model.text("Refresh", "刷新"))
        Button { model.openMain?(nil) } label: { Image(systemName: "arrow.up.forward.app") }
          .help(model.text("Open main app", "打开主应用"))
      }
      if model.locked {
        Spacer()
        Image(systemName: "lock.shield").font(.largeTitle)
        Text(model.text("Unlock TodoNavi to show your tasks", "请在主应用解锁以显示任务"))
        Button(model.text("Open TodoNavi", "打开 TodoNavi")) { model.openMain?(nil) }
        Spacer()
      } else {
        if isCalendar {
          DatePicker("", selection: $date, displayedComponents: .date)
            .datePickerStyle(.graphical).labelsHidden()
            .onChange(of: date) { newDate in model.send("month", ["date": PanelModel.day(newDate)]) }
          agenda
        } else {
          Picker("", selection: $view) {
            Text(model.text("Today", "今天")).tag("today")
            Text(model.text("Inbox", "收件箱")).tag("inbox")
            Text(model.text("All", "全部")).tag("all")
            Text(model.text("Upcoming", "即将到来")).tag("upcoming")
          }.pickerStyle(.segmented).labelsHidden()
        }
        if !isCalendar { focusTimer }
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 8) {
            if tasks.isEmpty {
              Text(model.text("No tasks", "暂无任务")).foregroundColor(.secondary).padding()
            }
            ForEach(tasks) { task in
              HStack(alignment: .top, spacing: 8) {
                Button { model.send("complete", task.arguments) } label: { Image(systemName: "circle") }
                  .help(model.text("Complete task", "完成任务"))
                Button { editedTitle = task.title; editing = task } label: {
                  VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                    if let deadline = task.deadline {
                      Text(model.text("Due ", "截止 ") + deadline).font(.caption).foregroundColor(.secondary)
                    }
                  }
                }.buttonStyle(.plain)
                Button { model.send("focus", task.arguments) } label: { Image(systemName: "play.circle") }
                  .help(model.text("Start focus", "开始专注"))
              }.padding(8).background(Color.primary.opacity(0.04)).cornerRadius(8)
            }
          }
        }
        HStack {
          TextField(model.text("Add a task", "快速添加任务"), text: $input)
            .textFieldStyle(.roundedBorder).onSubmit(add)
          Button(action: add) { Image(systemName: "plus") }.help(model.text("Add", "添加"))
        }
      }
      if let error = model.error {
        Text(error).font(.caption).foregroundColor(.red).lineLimit(3)
      }
    }
    .padding(12)
    .disabled(model.busy)
    .onChange(of: model.snapshot["view"] as? String) { value in
      if let value = value { view = value }
    }
    .onChange(of: model.locked) { locked in
      if locked { editing = nil; editedTitle = ""; input = "" }
    }
    .sheet(item: $editing) { task in
      VStack(alignment: .leading, spacing: 16) {
        Text(model.text("Edit task", "编辑任务")).font(.headline)
        TextField(model.text("Title", "标题"), text: $editedTitle).textFieldStyle(.roundedBorder)
        HStack {
          Button(model.text("Full editor", "完整编辑器")) { editing = nil; model.openMain?(task.id) }
          Spacer()
          Button(model.text("Cancel", "取消")) { editing = nil }
          Button(model.text("Save", "保存")) {
            model.send("rename", task.arguments.merging(["title": editedTitle]) { _, new in new }) { ok in
              if ok { editing = nil }
            }
          }.keyboardShortcut(.defaultAction).disabled(editedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        if let error = model.error { Text(error).foregroundColor(.red).font(.caption) }
      }.padding(20).frame(minWidth: 350).disabled(model.busy)
    }
  }
  private func add() {
    let title = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return }
    var args: [String: Any] = ["title": title]
    if isCalendar { args["date"] = PanelModel.day(date) }
    else if view != "inbox" { args["date"] = model.today }
    model.send("add", args) { ok in if ok { input = "" } }
  }
  @ViewBuilder private var focusTimer: some View {
    if let timer = model.snapshot["timer"] as? [String: Any], let id = timer["id"] as? String {
      let running = timer["state"] as? String == "running"
      VStack(alignment: .leading, spacing: 6) {
        Text(timer["title"] as? String ?? "Focus").font(.subheadline).lineLimit(1)
        HStack {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            let base = timer["elapsed"] as? Int ?? 0
            let sampled = timer["sampledAt"] as? Double ?? context.date.timeIntervalSince1970
            let seconds = base + (running ? max(0, Int(context.date.timeIntervalSince1970 - sampled)) : 0)
            Text(String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
              .font(.system(.title2, design: .monospaced))
          }
          Spacer()
          Button { model.send(running ? "pause" : "resume", ["runId": id]) } label: {
            Image(systemName: running ? "pause.fill" : "play.fill")
          }.help(model.text(running ? "Pause" : "Resume", running ? "暂停" : "继续"))
          Button { model.send("stop", ["runId": id]) } label: { Image(systemName: "stop.fill") }
            .help(model.text("Stop focus", "停止专注"))
        }
      }.padding(10).background(Color.accentColor.opacity(0.1)).cornerRadius(10)
    }
  }
  private var agendaItems: [[String: Any]] {
    let start = Calendar.current.startOfDay(for: date)
    let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
    let all = (model.snapshot["events"] as? [[String: Any]] ?? []) + (model.snapshot["sessions"] as? [[String: Any]] ?? [])
    return all.filter {
      ($0["start"] as? Double ?? 0) < end.timeIntervalSince1970 &&
      ($0["end"] as? Double ?? 0) > start.timeIntervalSince1970
    }.sorted { ($0["start"] as? Double ?? 0) < ($1["start"] as? Double ?? 0) }
  }
  private var agenda: some View {
    ScrollView { VStack(alignment: .leading, spacing: 6) {
      Text(model.text("Agenda", "日程概览")).font(.headline)
      if agendaItems.isEmpty { Text(model.text("No events", "暂无日程")).foregroundColor(.secondary) }
      ForEach(Array(agendaItems.enumerated()), id: \.offset) { _, item in
        HStack {
          if item["allDay"] as? Bool == true { Text(model.text("All day", "全天")) }
          else { Text(Date(timeIntervalSince1970: item["start"] as? Double ?? 0), style: .time) }
          Text(item["title"] as? String ?? "").lineLimit(1)
          Spacer()
        }.font(.caption)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
      .background(Color.primary.opacity(0.04)).cornerRadius(8)
    }.frame(maxHeight: 150)
  }
}
