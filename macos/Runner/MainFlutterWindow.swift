import AutomaticAssessmentConfiguration
import Cocoa
import FlutterMacOS
import IOKit.ps
import Sparkle

class MainFlutterWindow: NSWindow, NSWindowDelegate, AEAssessmentSessionDelegate {
  private var updaterController: SPUStandardUpdaterController?
  private var scopedUrls: [URL] = []
  private var menuChannel: FlutterMethodChannel?
  private var recentProjects: [(id: String, name: String)] = []
  private var recentSubmenu: NSMenu?

  private var classroomMenu: NSMenu?
  private var classroomSharingType: NSWindow.SharingType = .readOnly
  private var assessment: AEAssessmentSession?
  private var assessmentChannel: FlutterMethodChannel?
  private var assessmentStarting: FlutterResult?
  private var assessmentEnding: FlutterResult?

  override func awakeFromNib() {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
    let flutterViewController = FlutterViewController(project: project)
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    let maximizedFrame = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? windowFrame
    self.setFrame(maximizedFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let channel = FlutterMethodChannel(
      name: "nodeql/security_scope",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(FlutterError(code: "BAD_ARGS", message: "Missing path", details: nil))
          return
        }
        let url = URL(fileURLWithPath: path)
        let ok = url.startAccessingSecurityScopedResource()
        if ok { self.scopedUrls.append(url) }
        result(ok)
      case "bookmark":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(FlutterError(code: "BAD_ARGS", message: "Missing path", details: nil))
          return
        }
        do {
          let bookmark = try URL(fileURLWithPath: path).bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
          )
          result(bookmark.base64EncodedString())
        } catch {
          result(FlutterError(code: "BOOKMARK_FAILED", message: error.localizedDescription, details: nil))
        }
      case "startBookmark":
        guard let args = call.arguments as? [String: Any],
              let encodedBookmark = args["bookmark"] as? String,
              let bookmark = Data(base64Encoded: encodedBookmark) else {
          result(FlutterError(code: "BAD_ARGS", message: "Missing bookmark", details: nil))
          return
        }
        do {
          var isStale = false
          let url = try URL(
            resolvingBookmarkData: bookmark,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
          )
          guard url.startAccessingSecurityScopedResource() else {
            result(false)
            return
          }
          self.scopedUrls.append(url)
          result(url.path)
        } catch {
          result(FlutterError(code: "BOOKMARK_RESOLUTION_FAILED", message: error.localizedDescription, details: nil))
        }
      case "stop":
        self.scopedUrls.forEach { $0.stopAccessingSecurityScopedResource() }
        self.scopedUrls.removeAll()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let menuChannel = FlutterMethodChannel(
      name: "nodeql/menu",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    self.menuChannel = menuChannel
    menuChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "activateExam":
        self.classroomMenu = NSApp.mainMenu
        self.classroomSharingType = self.sharingType
        NSApp.mainMenu = NSMenu()
        self.sharingType = .none
        result(true)
      case "leaveExam":
        NSApp.mainMenu = self.classroomMenu
        self.classroomMenu = nil
        self.sharingType = self.classroomSharingType
        result(true)
      case "examBootId":
        var bootId = [CChar](repeating: 0, count: 64)
        var size = bootId.count
        let status = sysctlbyname("kern.bootsessionuuid", &bootId, &size, nil, 0)
        if status == 0 && size > 1 {
          result(String(cString: bootId))
        } else {
          result(FlutterError(code: "BOOT_ID_UNAVAILABLE", message: nil, details: nil))
        }
      case "examBatteryCritical":
        let remainingSeconds = IOPSGetTimeRemainingEstimate()
        result(remainingSeconds >= 0 && remainingSeconds <= 300)
      case "setRecentProjects":
        guard let args = call.arguments as? [String: Any],
              let items = args["items"] as? [[String: Any]] else {
          result(false)
          return
        }
        self.recentProjects = items.compactMap { item in
          guard let id = item["id"] as? String,
                let name = item["name"] as? String else { return nil }
          return (id: id, name: name)
        }
        self.rebuildRecentMenu()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    installProjectMenu()
    configureUpdater(messenger: flutterViewController.engine.binaryMessenger)
    configureAssessment(messenger: flutterViewController.engine.binaryMessenger)

    self.delegate = self
    super.awakeFromNib()
  }

  // The close button quits the app, so route it through the same request as
  // Cmd+Q. Flutter can then ask about unsaved projects while the window exists.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(sender)
    return false
  }

  private func configureAssessment(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "nodeql/exam_assessment", binaryMessenger: messenger)
    assessmentChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "begin":
        guard self.assessment == nil else {
          result(FlutterError(code: "ASSESSMENT_BUSY", message: nil, details: nil))
          return
        }
        let session = AEAssessmentSession(configuration: AEAssessmentConfiguration())
        session.delegate = self
        self.assessment = session
        self.assessmentStarting = result
        session.begin()
      case "end":
        guard let session = self.assessment, session.isActive else {
          result(nil)
          return
        }
        self.assessmentEnding = result
        session.end()
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func assessmentSessionDidBegin(_ session: AEAssessmentSession) {
    assessmentStarting?(nil)
    assessmentStarting = nil
  }

  func assessmentSession(_ session: AEAssessmentSession, failedToBeginWithError error: Error) {
    assessment = nil
    assessmentStarting?(FlutterError(code: "ASSESSMENT_UNAVAILABLE", message: nil, details: nil))
    assessmentStarting = nil
  }

  func assessmentSession(_ session: AEAssessmentSession, wasInterruptedWithError error: Error) {
    assessmentChannel?.invokeMethod("interrupted", arguments: nil)
    session.end()
  }

  func assessmentSessionDidEnd(_ session: AEAssessmentSession) {
    assessment = nil
    assessmentEnding?(nil)
    assessmentEnding = nil
  }

  private func configureUpdater(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "nodeql/macos_updater", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "startIfConfigured" {
        self?.startUpdaterIfConfigured()
        result(self?.updaterController != nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func startUpdaterIfConfigured() {
    guard updaterController == nil else { return }
    if let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
       let decodedKey = Data(base64Encoded: key), decodedKey.count == 32,
       let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
       URL(string: feed)?.scheme == "https" {
      let controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
      )
      updaterController = controller
      if let appMenu = NSApp.mainMenu?.items.first?.submenu {
        let item = NSMenuItem(
          title: "Check for Updates…",
          action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
          keyEquivalent: ""
        )
        item.target = controller
        let index = min(1, appMenu.items.count)
        appMenu.insertItem(item, at: index)

        let automaticItem = NSMenuItem(
          title: "Automatically Install Updates",
          action: #selector(toggleAutomaticUpdates(_:)),
          keyEquivalent: ""
        )
        automaticItem.target = self
        automaticItem.state = controller.updater.automaticallyDownloadsUpdates ? .on : .off
        appMenu.insertItem(automaticItem, at: index + 1)
      }
    }
  }

  @objc private func toggleAutomaticUpdates(_ item: NSMenuItem) {
    guard let updater = updaterController?.updater else { return }
    updater.automaticallyDownloadsUpdates.toggle()
    item.state = updater.automaticallyDownloadsUpdates ? .on : .off
  }

  private func installProjectMenu() {
    guard let mainMenu = NSApp.mainMenu else { return }
    let topItem = NSMenuItem(title: "Project", action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: "Project")

    let newItem = NSMenuItem(title: "New Project", action: #selector(handleNewProject), keyEquivalent: "n")
    newItem.keyEquivalentModifierMask = [.command, .shift]
    newItem.target = self
    submenu.addItem(newItem)

    let openItem = NSMenuItem(title: "Open Project…", action: #selector(handleOpenProject), keyEquivalent: "o")
    openItem.keyEquivalentModifierMask = [.command, .shift]
    openItem.target = self
    submenu.addItem(openItem)

    let saveItem = NSMenuItem(title: "Save Project", action: #selector(handleSaveProject), keyEquivalent: "s")
    saveItem.keyEquivalentModifierMask = [.command]
    saveItem.target = self
    submenu.addItem(saveItem)

    let saveAsItem = NSMenuItem(title: "Save Project As…", action: #selector(handleSaveAsProject), keyEquivalent: "s")
    saveAsItem.keyEquivalentModifierMask = [.command, .shift]
    saveAsItem.target = self
    submenu.addItem(saveAsItem)

    submenu.addItem(NSMenuItem.separator())
    let recentParent = NSMenuItem(title: "Recent Projects", action: nil, keyEquivalent: "")
    let recentSubmenu = NSMenu(title: "Recent Projects")
    recentParent.submenu = recentSubmenu
    self.recentSubmenu = recentSubmenu
    submenu.addItem(recentParent)

    topItem.submenu = submenu
    let insertionIndex = min(1, mainMenu.items.count)
    mainMenu.insertItem(topItem, at: insertionIndex)
  }

  private func rebuildRecentMenu() {
    guard let recentSubmenu = self.recentSubmenu else { return }
    recentSubmenu.removeAllItems()
    if recentProjects.isEmpty {
      let empty = NSMenuItem(title: "No recent projects", action: nil, keyEquivalent: "")
      empty.isEnabled = false
      recentSubmenu.addItem(empty)
      return
    }

    for (index, project) in recentProjects.prefix(12).enumerated() {
      let item = NSMenuItem(title: project.name, action: #selector(handleRecentProject(_:)), keyEquivalent: "")
      item.target = self
      item.tag = index
      recentSubmenu.addItem(item)
    }
  }

  @objc private func handleNewProject() {
    menuChannel?.invokeMethod("newProject", arguments: nil)
  }

  @objc private func handleOpenProject() {
    menuChannel?.invokeMethod("openProject", arguments: nil)
  }

  @objc private func handleSaveProject() {
    menuChannel?.invokeMethod("saveProject", arguments: nil)
  }

  @objc private func handleSaveAsProject() {
    menuChannel?.invokeMethod("saveProjectAs", arguments: nil)
  }

  @objc private func handleRecentProject(_ sender: NSMenuItem) {
    guard sender.tag >= 0, sender.tag < recentProjects.count else { return }
    let project = recentProjects[sender.tag]
    menuChannel?.invokeMethod("recentProject", arguments: ["id": project.id])
  }
}
