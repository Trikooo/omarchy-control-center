import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "components"
import "pages"
import "ControlCenterModel.js" as Model
import "i18n.js" as I18n

Panel {
  id: root
  moduleName: "trikoo.control-center"
  ipcTarget: "trikoo.control-center"
  manageIpc: false

  // --- Localization ---
  readonly property string systemLocale: {
    var candidates = [Quickshell.env("LC_ALL"), Quickshell.env("LC_MESSAGES"), Quickshell.env("LANG")]
    for (var i = 0; i < candidates.length; i++) {
      if (candidates[i] && String(candidates[i]).trim() !== "") return String(candidates[i])
    }
    return String(Qt.locale().name || "")
  }
  readonly property string language: I18n.resolveLanguage(setting("language", "auto"), systemLocale)

  function tr(key, a, b, c, d) {
    var current = language
    return I18n.tr(current, key, a, b, c, d)
  }

  function powerLabel(name) {
    var key = Model.profileKey(name)
    if (key === "power-saver" || key === "balanced" || key === "performance") return tr("power." + key)
    var raw = String(name || "")
    return raw ? raw.charAt(0).toUpperCase() + raw.slice(1) : tr("power.balanced")
  }

  // --- Unified Design System Tokens ---
  QtObject {
    id: themeTokens
    readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.popups.text
    readonly property color bg: Commons.Color.popups.background
    readonly property color accent: Commons.Color.accent
    readonly property color secondaryAccent: Qt.hsla(
      ((accent.hslHue >= 0 ? accent.hslHue : 0.58) + 0.84) % 1.0,
      Math.max(0.55, Math.min(0.88, accent.hslSaturation > 0 ? accent.hslSaturation : 0.72)),
      Math.max(0.56, Math.min(0.74, accent.hslLightness > 0 ? accent.hslLightness : 0.64)),
      1.0
    )
    readonly property color urgent: Commons.Color.urgent
    readonly property color dimFg: Qt.rgba(fg.r, fg.g, fg.b, 0.58)
    readonly property color subtleFg: Qt.rgba(fg.r, fg.g, fg.b, 0.38)
    readonly property color cardFill: Qt.rgba(fg.r, fg.g, fg.b, 0.045)
    readonly property color cardHoverFill: Qt.rgba(fg.r, fg.g, fg.b, 0.09)
    readonly property color cardActiveFill: Qt.rgba(accent.r, accent.g, accent.b, 0.16)
    readonly property color cardBorder: Qt.rgba(fg.r, fg.g, fg.b, 0.14)
    readonly property color cardHoverBorder: Qt.rgba(accent.r, accent.g, accent.b, 0.42)
    readonly property color badgeOnFill: accent
    readonly property color badgeOnText: Commons.Color.popups.background
    readonly property color badgeOffFill: Qt.rgba(fg.r, fg.g, fg.b, 0.10)
    readonly property color badgeOffText: Qt.rgba(fg.r, fg.g, fg.b, 0.85)
    readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    readonly property string uiFontFamily: "Inter, Noto Sans, Liberation Sans, sans-serif"
    readonly property int radius: Math.max(0, Style.cornerRadius)
  }

  // --- Navigation state (Chrome-style Back/Forward history) ---
  // "main" | "wifi" | "wifi-detail" | "bluetooth" | "localsend" | "audio" | "display" | "display-hdr" | "system"
  property string currentPage: "main"
  property string _prevPage: "main"
  property int navDirection: 1
  property var navBackStack: []
  property var navForwardStack: []

  function currentNavEntry() {
    return {
      page: currentPage,
      wifiSsid: currentPage === "wifi-detail" ? wifiDetailSsid : ""
    }
  }

  function applyNavEntry(entry) {
    if (!entry || !entry.page) return
    var target = String(entry.page)
    if (target === "wifi-detail" && entry.wifiSsid) {
      wifiDetailSsid = String(entry.wifiSsid)
      if (!wifiDetail || wifiDetail.ssid !== wifiDetailSsid) {
        wifiDetail = ({ ssid: wifiDetailSsid })
      }
      currentPage = "wifi-detail"
      if (wifiDetailProc.running) wifiDetailProc.running = false
      wifiDetailProc.command = ["/usr/bin/python3", root.wifiInfoScript, "inspect", wifiDetailSsid]
      wifiDetailProc.running = true
    } else {
      currentPage = target
    }
  }

  function navigateTo(page, opts) {
    var target = String(page || "main")
    var ssid = opts && opts.wifiSsid ? String(opts.wifiSsid) : ""
    if (target === currentPage && (target !== "wifi-detail" || ssid === wifiDetailSsid)) return
    navDirection = 1
    var back = navBackStack.slice()
    back.push(currentNavEntry())
    if (back.length > 24) back.shift()
    navBackStack = back
    navForwardStack = []
    applyNavEntry({ page: target, wifiSsid: ssid })
  }

  function navigateBack() {
    navDirection = -1
    if (navBackStack.length > 0) {
      var back = navBackStack.slice()
      var prev = back.pop()
      var fwd = navForwardStack.slice()
      fwd.push(currentNavEntry())
      if (fwd.length > 24) fwd.shift()
      navBackStack = back
      navForwardStack = fwd
      applyNavEntry(prev)
      return true
    }
    if (currentPage === "wifi-detail") {
      var f1 = navForwardStack.slice()
      f1.push(currentNavEntry())
      navForwardStack = f1
      currentPage = "wifi"
      return true
    }
    if (currentPage === "display-hdr") {
      var f2 = navForwardStack.slice()
      f2.push(currentNavEntry())
      navForwardStack = f2
      currentPage = "display"
      return true
    }
    if (currentPage !== "main") {
      var f3 = navForwardStack.slice()
      f3.push(currentNavEntry())
      navForwardStack = f3
      currentPage = "main"
      return true
    }
    return false
  }

  function navigateForward() {
    if (navForwardStack.length === 0) return false
    navDirection = 1
    var fwd = navForwardStack.slice()
    var next = fwd.pop()
    var back = navBackStack.slice()
    back.push(currentNavEntry())
    if (back.length > 24) back.shift()
    navForwardStack = fwd
    navBackStack = back
    applyNavEntry(next)
    return true
  }

  function resetNavHistory() {
    navBackStack = []
    navForwardStack = []
  }

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string pluginDir: {
    var u = String(Qt.resolvedUrl(".") || "").replace(/^(?:file|qs):\/\//, "").replace(/\/$/, "")
    return u.indexOf("/") === 0 ? u : (homeDir + "/.config/omarchy/plugins/trikoo.control-center")
  }

  // =========================================================================
  // PERSISTENT CONTROL CENTER LAYOUT & PREFERENCES (~/.config/omarchy/control-center.json)
  // =========================================================================
  readonly property string layoutConfigPath: homeDir + "/.config/omarchy/control-center.json"
  readonly property var defaultSectionOrder: ["bento", "system", "display", "sound", "media", "actions"]

  function defaultLayoutConfig() {
    return {
      version: 1,
      order: ["bento", "system", "display", "sound", "media", "actions"],
      sections: {
        bento: true,
        system: true,
        display: true,
        sound: true,
        media: true,
        actions: true
      },
      tiles: {
        wifi: true,
        bluetooth: true,
        localsend: true,
        dnd: true,
        nightlight: true,
        stayawake: true,
        screenshot: true,
        record: true,
        style: true,
        lock: true
      },
      keyboardShortcuts: true
    }
  }

  function normalizeLayoutConfig(raw) {
    var def = defaultLayoutConfig()
    if (!raw || typeof raw !== "object") return def
    var orderIn = Array.isArray(raw.order) ? raw.order : []
    var orderOut = []
    var seen = ({})
    for (var i = 0; i < orderIn.length; i++) {
      var k = String(orderIn[i])
      if (def.sections.hasOwnProperty(k) && !seen[k]) {
        seen[k] = true
        orderOut.push(k)
      }
    }
    for (var j = 0; j < def.order.length; j++) {
      var dk = def.order[j]
      if (!seen[dk]) orderOut.push(dk)
    }
    var secs = Object.assign({}, def.sections)
    if (raw.sections && typeof raw.sections === "object") {
      for (var sk in def.sections) {
        if (raw.sections[sk] !== undefined) secs[sk] = !!raw.sections[sk]
      }
    }
    var tiles = Object.assign({}, def.tiles)
    if (raw.tiles && typeof raw.tiles === "object") {
      for (var tk in def.tiles) {
        if (raw.tiles[tk] !== undefined) tiles[tk] = !!raw.tiles[tk]
      }
    }
    return {
      version: 1,
      order: orderOut,
      sections: secs,
      tiles: tiles,
      keyboardShortcuts: raw.keyboardShortcuts !== undefined ? !!raw.keyboardShortcuts : true
    }
  }

  FileView {
    id: layoutConfigFile
    path: root.layoutConfigPath
    blockLoading: true
    watchChanges: false
    printErrors: false
  }

  property var layoutConfig: {
    try {
      var txt = layoutConfigFile.text()
      if (txt && String(txt).trim() !== "") return normalizeLayoutConfig(JSON.parse(txt))
    } catch (e) {}
    return defaultLayoutConfig()
  }

  readonly property var layoutOrder: layoutConfig && Array.isArray(layoutConfig.order) ? layoutConfig.order : defaultSectionOrder
  readonly property bool keyboardShortcutsEnabled: layoutConfig ? layoutConfig.keyboardShortcuts !== false : true
  property bool customizeResetArmed: false

  Timer {
    id: resetArmTimer
    interval: 3000
    repeat: false
    onTriggered: root.customizeResetArmed = false
  }

  function isSectionEnabled(key) {
    if (!layoutConfig || !layoutConfig.sections) return true
    return layoutConfig.sections[key] !== false
  }

  function tileVisible(key) {
    if (!layoutConfig || !layoutConfig.tiles) return true
    return layoutConfig.tiles[key] !== false
  }

  function persistLayoutConfig(cfg) {
    var clean = normalizeLayoutConfig(cfg)
    layoutConfig = clean
    var payload = JSON.stringify(clean, null, 2)
    Quickshell.execDetached([
      "/usr/bin/python3", "-c",
      "import os, sys, tempfile\np = sys.argv[1]; d = os.path.dirname(p); os.makedirs(d, exist_ok=True)\nfd, tmp = tempfile.mkstemp(dir=d, prefix='.cc-')\ntry:\n  with os.fdopen(fd, 'wb') as f:\n    f.write(sys.argv[2].encode('utf-8'))\n    f.flush(); os.fsync(f.fileno())\n  os.replace(tmp, p)\nexcept Exception:\n  try: os.unlink(tmp)\n  except OSError: pass\n  raise",
      root.layoutConfigPath,
      payload
    ])
  }

  function setSectionVisible(key, vis) {
    var next = normalizeLayoutConfig(layoutConfig)
    next.sections[String(key)] = !!vis
    persistLayoutConfig(next)
  }

  function moveSection(fromIdx, toIdx) {
    var next = normalizeLayoutConfig(layoutConfig)
    var arr = next.order.slice()
    if (fromIdx < 0 || fromIdx >= arr.length || toIdx < 0 || toIdx >= arr.length || fromIdx === toIdx) return
    var moved = arr.splice(fromIdx, 1)[0]
    arr.splice(toIdx, 0, moved)
    next.order = arr
    persistLayoutConfig(next)
  }

  function setSectionOrder(order) {
    if (!Array.isArray(order)) return
    var next = normalizeLayoutConfig(layoutConfig)
    next.order = order.slice()
    persistLayoutConfig(next)
  }

  function setTileVisible(key, vis) {
    var next = normalizeLayoutConfig(layoutConfig)
    next.tiles[String(key)] = !!vis
    persistLayoutConfig(next)
  }

  function setLayoutPref(key, val) {
    var next = normalizeLayoutConfig(layoutConfig)
    next[String(key)] = val
    persistLayoutConfig(next)
  }

  function handleCustomizeResetClick() {
    if (!customizeResetArmed) {
      customizeResetArmed = true
      resetArmTimer.restart()
      return
    }
    customizeResetArmed = false
    resetArmTimer.stop()
    persistLayoutConfig(defaultLayoutConfig())
  }

  readonly property var visibleQuickActions: {
    var all = [
      { key: "screenshot", icon: "󰄀", label: root.tr("action.screenshot"), cmd: ["bash", "-lc", "sleep 0.18 && omarchy-capture-screenshot"] },
      { key: "record", icon: "󰕧", label: root.tr("action.record"), cmd: ["bash", "-lc", "sleep 0.18 && omarchy-screenrecord"] },
      { key: "style", icon: "󰸌", label: root.tr("action.style"), cmd: ["omarchy-menu", "toggle", "style"] },
      { key: "lock", icon: "󰌾", label: root.tr("action.lock"), cmd: ["omarchy-system-lock"] }
    ]
    var out = []
    for (var i = 0; i < all.length; i++) {
      if (tileVisible(all[i].key)) out.push(all[i])
    }
    return out
  }

  // =========================================================================
  // LOCALSEND STATE
  // =========================================================================
  readonly property string lsCliScript: pluginDir + "/scripts/localsend_drop.py"
  property bool lsRunning: false
  property bool lsAutostart: false
  property bool lsWantRunning: false
  property bool lsUserStopped: false
  property string lsAlias: ""
  property string lsIp: ""
  property int lsPort: 53317
  property string lsSaveDir: ""
  property string lsShortFp: ""
  property bool lsAutoAcceptAll: false
  property string lsError: ""
  property var lsPeers: []
  property var lsRemembered: []
  property var lsRecent: []
  property var lsActiveTransfers: []
  property var lsHiddenTransferIds: ({})
  property int lsNotifOffsetPx: 0
  property int lsLiveToastCount: 0
  property int lsProbeToastCount: 0
  property bool lsEditingAlias: false
  property string lsAliasDraft: ""

  ListModel { id: lsTransfersModel }

  readonly property var lsVisibleToasts: {
    if (opened && currentPage === "localsend") return []
    var out = []
    for (var i = 0; i < lsActiveTransfers.length; i++) {
      var t = lsActiveTransfers[i]
      if (!t || !t.id) continue
      if (lsHiddenTransferIds[String(t.id)]) continue
      out.push(t)
    }
    return out
  }
  readonly property var lsPrimaryToast: lsVisibleToasts.length > 0 ? lsVisibleToasts[0] : null

  readonly property string lsSubtitle: {
    if (!lsRunning) return tr("common.off")
    if (lsActiveTransfers.length > 0) {
      var t0 = lsActiveTransfers[0]
      var verb = t0.direction === "send" ? "Sending" : "Receiving"
      return t0.status === "waiting" ? (verb + "…") : (verb + " " + Math.round(Number(t0.percent || 0)) + "%")
    }
    if (lsPeers.length > 0) return lsPeers.length + " nearby"
    return lsAlias || tr("common.on")
  }

  function hideLsToast(tid) {
    if (!tid) return
    var copy = Object.assign({}, root.lsHiddenTransferIds)
    copy[String(tid)] = true
    root.lsHiddenTransferIds = copy
  }

  function updateNotifOffsetFromLiveJson(raw) {
    try {
      var arr = JSON.parse(String(raw || "[]"))
      if (!Array.isArray(arr) || arr.length === 0) {
        root.lsLiveToastCount = 0
        root.lsNotifOffsetPx = root.lsProbeToastCount > 0 ? Math.min(480, root.lsProbeToastCount * Style.space(116)) : 0
        return
      }
      var decks = {}
      var deckCount = 0
      var totalH = 0
      for (var i = 0; i < arr.length; i++) {
        var r = arr[i]
        if (!r) continue
        var gk = String(r.groupKey || r.key || i)
        if (decks[gk]) continue
        decks[gk] = true
        deckCount++
        var hasDeeds = !!(r.execActions || r.code || r.link)
        totalH += Style.space(hasDeeds ? 124 : 92) + Style.space(11)
      }
      root.lsLiveToastCount = deckCount
      root.lsNotifOffsetPx = Math.min(480, totalH)
    } catch (e) {}
  }

  function applyLocalSendJson(raw) {
    try {
      var data = JSON.parse(String(raw || "{}"))
      if (!data || typeof data !== "object") return
      root.lsRunning = !!data.running
      if (data.autostart !== undefined) {
        root.lsAutostart = !!data.autostart
        if (root.lsAutostart && !root.lsRunning && !root.lsUserStopped && !root.lsWantRunning) {
          root.lsWantRunning = true
          lsStartSettleTimer.restart()
        }
      }
      root.lsAlias = String(data.alias || "")
      root.lsIp = String(data.ip || "")
      root.lsPort = Number(data.port || 53317)
      root.lsSaveDir = String(data.saveDir || "")
      root.lsShortFp = String(data.shortFingerprint || "")
      root.lsAutoAcceptAll = !!data.autoAcceptAll
      root.lsError = String(data.error || "")
      root.lsPeers = Array.isArray(data.peers) ? data.peers : []
      root.lsRemembered = Array.isArray(data.remembered) ? data.remembered : []
      root.lsRecent = Array.isArray(data.recent) ? data.recent : []
      var nextTx = Array.isArray(data.activeTransfers) ? data.activeTransfers : []
      root.lsActiveTransfers = nextTx
      for (var ti = lsTransfersModel.count - 1; ti >= 0; ti--) {
        var existingId = String(lsTransfersModel.get(ti).tid || "")
        var stillHere = false
        for (var tj = 0; tj < nextTx.length; tj++) {
          if (String(nextTx[tj].id || "") === existingId) { stillHere = true; break }
        }
        if (!stillHere) lsTransfersModel.remove(ti)
      }
      for (var tk = 0; tk < nextTx.length; tk++) {
        var tx = nextTx[tk]
        var tid = String(tx.id || "")
        var rowData = {
          tid: tid,
          direction: String(tx.direction || "receive"),
          peerAlias: String(tx.peerAlias || "Device"),
          fileName: String(tx.fileName || ""),
          filesDone: Number(tx.filesDone || 0),
          filesTotal: Number(tx.filesTotal || 1),
          bytesTransferred: Number(tx.bytesTransferred || 0),
          totalBytes: Number(tx.totalBytes || 0),
          percent: Number(tx.percent || 0),
          status: String(tx.status || "transferring")
        }
        var foundIdx = -1
        for (var tm = 0; tm < lsTransfersModel.count; tm++) {
          if (String(lsTransfersModel.get(tm).tid || "") === tid) { foundIdx = tm; break }
        }
        if (foundIdx >= 0) lsTransfersModel.set(foundIdx, rowData)
        else lsTransfersModel.append(rowData)
      }
      if (nextTx.length === 0 && Object.keys(root.lsHiddenTransferIds).length > 0) {
        root.lsHiddenTransferIds = ({})
      }
    } catch (e) {}
  }

  function refreshLocalSend() {
    if (lsStatusProc.running) return
    lsStatusProc.command = ["/usr/bin/python3", root.lsCliScript, "status"]
    lsStatusProc.running = true
  }

  function runLocalSendCli(args) {
    if (lsActionProc.running) return
    lsActionProc.command = ["/usr/bin/python3", root.lsCliScript].concat(args)
    lsActionProc.running = true
  }

  function toggleLocalSend() {
    if (root.lsRunning || lsDaemonProc.running || root.lsWantRunning) {
      root.lsUserStopped = true
      root.lsWantRunning = false
      root.lsRunning = false
      runLocalSendCli(["off"])
    } else {
      root.lsUserStopped = false
      root.lsWantRunning = true
      lsStartSettleTimer.restart()
    }
  }
  function scanLocalSend() { runLocalSendCli(["scan"]) }
  function toggleLsAutostart() { runLocalSendCli(["autostart", "toggle"]) }
  function toggleLsAutoAcceptAll() { runLocalSendCli(["set-auto-accept", "toggle"]) }

  function saveLsAlias(text) {
    var trimmed = String(text || "").trim()
    root.lsEditingAlias = false
    if (!trimmed || trimmed === root.lsAlias) return
    runLocalSendCli(["set-alias", trimmed])
  }

  function rememberLsPeer(peer) {
    if (!peer || !peer.fingerprint) return
    runLocalSendCli([
      "remember",
      String(peer.fingerprint),
      String(peer.alias || ""),
      String(peer.deviceModel || ""),
      String(peer.deviceType || "mobile")
    ])
  }

  function forgetLsDevice(fp) { if (fp) runLocalSendCli(["forget", String(fp)]) }

  function sendLsToPeer(peer) {
    if (!peer) return
    var target = String(peer.fingerprint || peer.ip || "")
    if (!target) return
    root.close()
    Quickshell.execDetached(["/usr/bin/python3", root.lsCliScript, "pick-and-send", target])
  }

  function pickLsSaveDir() {
    root.close()
    Quickshell.execDetached(["/usr/bin/python3", root.lsCliScript, "pick-dir"])
  }

  function openLsSaveDir() {
    root.close()
    Quickshell.execDetached(["/usr/bin/python3", root.lsCliScript, "open-dir"])
  }

  function openLsRecentItem(item) {
    if (!item) return
    if (item.path && String(item.path) !== "") {
      root.close()
      Quickshell.execDetached(["/usr/bin/python3", root.lsCliScript, "open", String(item.path)])
    } else if (item.text) {
      root.copyTextToClipboard(String(item.text))
    }
  }

  function lsDeviceGlyph(dtype) {
    var t = String(dtype || "").toLowerCase()
    if (t === "mobile") return "󰄜"
    if (t === "web") return "󰖟"
    if (t === "server" || t === "headless") return "󰒋"
    return "󰌢"
  }

  function lsFormatBytes(n) {
    var v = Number(n || 0)
    if (!isFinite(v) || v <= 0) return "0 B"
    var units = ["B", "KB", "MB", "GB"]
    var i = 0
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++ }
    return (i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
  }

  function lsShortPath(p) {
    var s = String(p || "")
    if (homeDir && s.indexOf(homeDir) === 0) return "~" + s.slice(homeDir.length)
    return s
  }

  // =========================================================================
  // AUDIO (PIPEWIRE + OMARCHY AVAILABILITY FILTER)
  // =========================================================================
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  property string volumeSinkName: ""
  property real wheelAccumulator: 0
  property var sinkAvailability: ({ map: ({}), loaded: false })
  property var sourceAvailability: ({ map: ({}), loaded: false })

  readonly property var allNodeNames: {
    var names = []
    for (var i = 0; i < pwNodes.length; i++) {
      if (pwNodes[i] && pwNodes[i].name) names.push(String(pwNodes[i].name))
    }
    return names
  }

  function platformHidesAudio(node) {
    return !!node && AudioNodes.platformHides(node.name, allNodeNames)
  }

  readonly property var rawSinks: {
    var list = []
    for (var i = 0; i < pwNodes.length; i++) {
      var n = pwNodes[i]
      if (n && n.isSink && !n.isStream && !platformHidesAudio(n)) list.push(n)
    }
    return list
  }

  readonly property var rawSources: {
    var list = []
    for (var i = 0; i < pwNodes.length; i++) {
      var n = pwNodes[i]
      if (!n || n.isSink || n.isStream || platformHidesAudio(n)) continue
      if (String(n.name || "") === "quickshell" || Model.isMonitorSource(n)) continue
      list.push(n)
    }
    return list
  }

  readonly property string audioHwScript: pluginDir + "/scripts/audio_hw.py"
  readonly property string micMeterScript: pluginDir + "/scripts/mic_meter.py"
  property var audioHw: ({ present: false, cardIndex: -1, cardId: "", name: "", controls: [] })

  readonly property var filteredSinks: Model.sortAudioNodes(
    Model.filterAvailableSinks(rawSinks, sinkAvailability, sink),
    false,
    audioHw
  )
  readonly property var filteredSources: Model.sortAudioNodes(
    Model.filterAvailableSources(rawSources, sourceAvailability, source),
    true,
    audioHw
  )

  readonly property var candidateStreams: {
    var list = []
    for (var i = 0; i < pwNodes.length; i++) {
      var n = pwNodes[i]
      if (n && n.isStream && Model.isPlaybackStream(n) && n.audio && !platformHidesAudio(n)) {
        if (String(n.name || "").indexOf("omarchy_speaker_tuning") === 0) continue
        list.push(n)
      }
    }
    return list
  }

  PwObjectTracker { objects: root.rawSinks }
  PwObjectTracker { objects: root.rawSources }
  PwObjectTracker { objects: root.candidateStreams }

  readonly property var volumeSink: {
    if (volumeSinkName === "" || !sink) return sink
    if (volumeSinkName === String(sink.name)) return sink
    for (var i = 0; i < pwNodes.length; i++) {
      var n = pwNodes[i]
      if (n && n.isSink && !n.isStream && String(n.name) === volumeSinkName && n.audio) return n
    }
    return sink
  }

  readonly property real outputVolume: volumeSink && volumeSink.audio ? volumeSink.audio.volume : 0
  readonly property bool outputMuted: volumeSink && volumeSink.audio ? volumeSink.audio.muted : false
  readonly property real inputVolume: source && source.audio ? source.audio.volume : 0
  readonly property bool inputMuted: source && source.audio ? source.audio.muted : false
  readonly property string activeSinkLabel: Model.friendlyDeviceLabel(volumeSink || sink, tr("sound.device"))

  onSinkChanged: resolveVolumeSink()

  function resolveVolumeSink() {
    if (!volumeSinkProc.running) volumeSinkProc.running = true
  }

  function refreshAudioAvailability() {
    if (!sinkAvailProc.running) sinkAvailProc.running = true
    if (!sourceAvailProc.running) sourceAvailProc.running = true
    refreshAudioHw()
  }

  function refreshAudioHw() {
    if (audioHwProc.running) return
    audioHwProc.command = ["/usr/bin/python3", root.audioHwScript]
    audioHwProc.running = true
  }

  function toggleAudioHwControl(ctrl) {
    if (!ctrl || !root.audioHw || root.audioHw.cardIndex < 0) return
    if (audioHwProc.running) return
    var nextVal = ""
    if (ctrl.kind === "bool") {
      nextVal = ctrl.value ? "off" : "on"
    } else if (ctrl.kind === "enum" && Array.isArray(ctrl.items) && ctrl.items.length > 0) {
      var curIdx = ctrl.items.indexOf(String(ctrl.value))
      var nextIdx = (curIdx + 1) % ctrl.items.length
      nextVal = String(nextIdx)
    } else {
      return
    }
    audioHwProc.command = [
      "/usr/bin/python3",
      root.audioHwScript,
      "set",
      String(root.audioHw.cardIndex),
      String(ctrl.numid),
      nextVal
    ]
    audioHwProc.running = true
  }

  function outputIcon(vol) {
    if (!sink || !sink.audio) return "󰖁"
    if (Model.isHeadphones(sink)) return "󰋋"
    if (outputMuted) return "󰖁"
    var v = vol === undefined ? outputVolume : vol
    if (v >= 0.67) return "󰕾"
    if (v >= 0.34) return "󰖀"
    if (v > 0) return "󰕿"
    return "󰖁"
  }

  function setOutputVolume(v) {
    if (!volumeSink || !volumeSink.audio) return outputVolume
    var clamped = Math.max(0, Math.min(1, v))
    volumeSink.audio.volume = clamped
    return clamped
  }

  function toggleOutputMute() {
    if (volumeSink && volumeSink.audio) volumeSink.audio.muted = !volumeSink.audio.muted
  }

  function setInputVolume(v) {
    if (!source || !source.audio) return
    source.audio.volume = Math.max(0, Math.min(1, v))
  }

  function toggleInputMute() {
    if (source && source.audio) source.audio.muted = !source.audio.muted
  }

  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name) {
      Quickshell.execDetached(["omarchy-audio-output-set-default", String(node.id), String(node.name)])
    }
  }

  function setDefaultSource(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSource = node
    if (node.id !== undefined && node.name) {
      Quickshell.execDetached(["omarchy-audio-input-set-default", String(node.id), String(node.name)])
    }
  }

  function showVolumeOsd(vol) {
    Quickshell.execDetached([
      "omarchy-shell", "shell", "summon", "omarchy.osd",
      JSON.stringify({ icon: outputIcon(vol), value: Math.round(vol * 100) })
    ])
  }

  // =========================================================================
  // DISPLAY / MONITORS (OFFICIAL OMARCHY COMMANDS)
  // =========================================================================
  property bool brightnessAvailable: true
  property int brightnessPercent: 100
  property int pendingBrightnessPercent: 100
  property string pendingBrightnessMonitor: ""
  property bool brightnessSetQueued: false
  property string focusedMonitor: ""
  property string selectedMonitorName: ""
  property string monitorScale: "1.6"
  property var displays: []
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3"]
  readonly property var textSizeStops: [9, 10, 11, 12, 14, 16, 20]

  readonly property var monitorSegments: Model.buildMonitorSegments(displays, scalePresets, tr("display.builtIn"))
  readonly property var selectedMonitorSegment: {
    var segs = monitorSegments
    if (!segs || segs.length === 0) return null
    var focused = null
    for (var i = 0; i < segs.length; i++) {
      if (selectedMonitorName !== "" && segs[i].name === selectedMonitorName) return segs[i]
      if (segs[i].focused && !focused) focused = segs[i]
    }
    return focused || segs[0]
  }
  readonly property int activeMonitorBrightness: {
    var m = selectedMonitorSegment
    if (m && m.brightnessAvailable) return m.brightness
    return brightnessPercent
  }
  readonly property string displayCardSummary: {
    var m = selectedMonitorSegment
    if (m) return m.shortRes + " · " + m.refreshWhole + " Hz · " + m.scale + "×"
    return (brightnessAvailable ? brightnessPercent + "% · " : "") + monitorScale + "×"
  }

  function setBrightness(val, monitorName) {
    var pct = Model.clampBrightness(val)
    var target = String(monitorName || (selectedMonitorSegment ? selectedMonitorSegment.name : focusedMonitor) || "")
    brightnessPercent = pct
    pendingBrightnessPercent = pct
    pendingBrightnessMonitor = target
    if (setBrightnessProc.running) {
      brightnessSetQueued = true
      return
    }
    brightnessSetQueued = false
    var cmd = ["omarchy-brightness-display", "--no-osd"]
    if (target) {
      cmd.push("--monitor")
      cmd.push(target)
    }
    cmd.push(pct + "%")
    setBrightnessProc.command = cmd
    setBrightnessProc.running = true
  }

  function runMonitorAction(cmd) {
    if (monitorActionProc.running) return
    monitorActionProc.command = cmd
    monitorActionProc.running = true
  }

  function setMonitorResolution(monitorName, modeSpec) {
    if (!modeSpec) return
    var cmd = ["omarchy-hyprland-monitor-resolution"]
    if (monitorName) {
      cmd.push("--monitor")
      cmd.push(String(monitorName))
    }
    cmd.push(String(modeSpec))
    runMonitorAction(cmd)
  }

  function setDisplayScale(scale, monitorName) {
    monitorScale = String(scale)
    var cmd = ["omarchy-hyprland-monitor-scaling"]
    if (monitorName) {
      cmd.push("--monitor")
      cmd.push(String(monitorName))
    }
    cmd.push(String(scale))
    runMonitorAction(cmd)
  }

  function setMonitorRotation(monitorName, degrees) {
    var cmd = ["omarchy-hyprland-monitor-rotate"]
    if (monitorName) {
      cmd.push("--monitor")
      cmd.push(String(monitorName))
    }
    cmd.push(String(degrees))
    runMonitorAction(cmd)
  }

  function setTextSizePx(px) {
    var clamped = Math.max(9, Math.min(20, Math.round(Number(px) || 12)))
    Quickshell.execDetached(["omarchy-display-text-size", String(clamped)])
  }

  property var monitorHdrMap: ({})
  property int hdrAutoMode: 0
  property double hdrUserEditUntil: 0
  property var hdrPrefs: ({
    cm: "hdredid",
    sdrMaxLuminance: 220,
    sdrMinLuminance: 0.005,
    sdrBrightness: 1.0,
    sdrSaturation: 1.0,
    sdrEotf: "gamma22"
  })

  function refreshHdr() {
    if (!hdrProbeProc.running) hdrProbeProc.running = true
    if (!hdrAutoProbeProc.running) hdrAutoProbeProc.running = true
  }

  function applyMonitorHdr(mon, opts) {
    if (!mon || !mon.name) return
    var monName = String(mon.name).trim()
    if (!/^[A-Za-z0-9._-]+$/.test(monName)) return
    var info = monitorHdrMap[monName] || ({})
    var prefs = Object.assign({}, hdrPrefs, opts || ({}))
    var wantOn = opts && opts.enabled !== undefined ? !!opts.enabled : true
    var mode = String(mon.currentRes || "") + "@" + String(mon.refreshWhole || "")
    if (!/^\d+x\d+@\d+(?:\.\d+)?$/.test(mode)) return
    var scaleNum = Number(mon.scale || 1)
    if (!isFinite(scaleNum) || scaleNum <= 0 || scaleNum > 8) scaleNum = 1
    var scale = String(scaleNum)
    var pos = (info.x !== undefined && info.y !== undefined) ? (String(Math.round(Number(info.x))) + "x" + String(Math.round(Number(info.y)))) : "auto"
    if (!/^(?:auto|-?\d+x-?\d+)$/.test(pos)) pos = "auto"
    var lua = ""
    hdrUserEditUntil = Date.now() + 1400
    var mapCopy = Object.assign({}, monitorHdrMap)
    if (wantOn) {
      var useEdid = (prefs.cm === "hdredid") && (info.chroma !== false)
      var cm = useEdid ? "hdredid" : "hdr"
      var maxLum = Math.max(80, Math.min(400, Math.round(Number(prefs.sdrMaxLuminance || 220))))
      var minLum = Math.max(0.0, Math.min(0.2, Number(prefs.sdrMinLuminance !== undefined ? prefs.sdrMinLuminance : 0.005)))
      var bright = Math.max(0.6, Math.min(2.0, Math.round(Number(prefs.sdrBrightness || 1.0) * 100) / 100))
      var sat = Math.max(0.7, Math.min(1.4, Math.round(Number(prefs.sdrSaturation || 1.0) * 100) / 100))
      var eotf = (prefs.sdrEotf === "srgb") ? "srgb" : "gamma22"
      hdrPrefs = {
        cm: cm,
        sdrMaxLuminance: maxLum,
        sdrMinLuminance: minLum,
        sdrBrightness: bright,
        sdrSaturation: sat,
        sdrEotf: eotf
      }
      mapCopy[monName] = Object.assign({}, info, {
        capable: true,
        cm: cm,
        enabled: true,
        sdrMaxLuminance: maxLum,
        sdrMinLuminance: minLum,
        sdrBrightness: bright,
        sdrSaturation: sat
      })
      monitorHdrMap = mapCopy
      if (hdrAutoMode !== 0) {
        hdrAutoMode = 0
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({ render = { cm_auto_hdr = 0 } })"])
      }
      lua = "hl.monitor({ output = \"" + monName + "\", mode = \"" + mode + "\", position = \"" + pos + "\", scale = " + scale
        + ", cm = \"" + cm + "\", bitdepth = 10"
        + ", sdr_max_luminance = " + maxLum
        + ", sdr_min_luminance = " + minLum
        + ", sdrbrightness = " + bright
        + ", sdrsaturation = " + sat
        + ", sdr_eotf = \"" + eotf + "\" })"
    } else {
      mapCopy[monName] = Object.assign({}, info, {
        cm: "srgb",
        enabled: false,
        sdrMaxLuminance: 80,
        sdrMinLuminance: 0.2,
        sdrBrightness: 1.0,
        sdrSaturation: 1.0
      })
      monitorHdrMap = mapCopy
      lua = "hl.monitor({ output = \"" + monName + "\", mode = \"" + mode + "\", position = \"" + pos + "\", scale = " + scale
        + ", cm = \"srgb\", bitdepth = 8, sdr_max_luminance = 80, sdr_min_luminance = 0.2, sdrbrightness = 1, sdrsaturation = 1, sdr_eotf = \"default\" })"
    }
    runMonitorAction(["hyprctl", "eval", lua])
    hdrSettleTimer.restart()
  }

  function setHdrAutoMode(mon, modeVal) {
    var v = Math.max(0, Math.min(2, Math.round(Number(modeVal) || 0)))
    hdrAutoMode = v
    Quickshell.execDetached(["hyprctl", "eval", "hl.config({ render = { cm_auto_hdr = " + String(v) + " } })"])
    if (mon && mon.name) {
      var info = monitorHdrMap[mon.name] || ({})
      if (info.enabled) applyMonitorHdr(mon, { enabled: false })
      else hdrSettleTimer.restart()
    } else {
      hdrSettleTimer.restart()
    }
  }

  function toggleMonitorHdr(mon, enable) {
    if (!mon || !mon.name) return
    if (!enable && hdrAutoMode !== 0) {
      hdrAutoMode = 0
      Quickshell.execDetached(["hyprctl", "eval", "hl.config({ render = { cm_auto_hdr = 0 } })"])
    }
    applyMonitorHdr(mon, { enabled: !!enable })
  }

  function resetMonitorHdrPrefs(mon) {
    var defaults = {
      cm: "hdredid",
      sdrMaxLuminance: 220,
      sdrMinLuminance: 0.005,
      sdrBrightness: 1.0,
      sdrSaturation: 1.0,
      sdrEotf: "gamma22"
    }
    hdrPrefs = defaults
    if (mon && mon.name) applyMonitorHdr(mon, Object.assign({ enabled: true }, defaults))
  }

  // =========================================================================
  // NETWORK & WI-FI STATE
  // =========================================================================
  readonly property bool nmAvailable: Networking.backend === NetworkBackendType.NetworkManager
  readonly property var netDevices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: {
    for (var i = 0; i < netDevices.length; i++) {
      if (netDevices[i] && netDevices[i].type === DeviceType.Wifi) return netDevices[i]
    }
    return null
  }
  readonly property bool wifiEnabled: nmAvailable ? !!Networking.wifiEnabled : false
  readonly property var wifiRawNetworks: wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
  readonly property var wifiRows: Model.wifiNetworkRows(wifiRawNetworks)
  readonly property var connectedWifiRow: {
    for (var i = 0; i < wifiRows.length; i++) {
      if (wifiRows[i].connected) return wifiRows[i]
    }
    return null
  }
  readonly property string connectedWifiSsid: connectedWifiRow ? connectedWifiRow.ssid : ""
  property var netInfo: ({})
  property string dnsProvider: "DHCP"
  property string netBandCurrent: ""
  property string netBandSelected: "auto"
  property var netBandAvailable: []
  property bool netBandBusy: false
  property string wifiPasswordSsid: ""
  property string wifiPasswordText: ""
  readonly property bool vpnActive: {
    var iface = String(netInfo.iface || "")
    return iface.indexOf("amn") === 0 || iface.indexOf("tun") === 0 || iface.indexOf("wg") === 0 || iface.indexOf("tailscale") === 0
  }
  readonly property bool isEthernetActive: String(netInfo.type || "").toLowerCase() === "ethernet"
  readonly property string wifiCardTitle: {
    if (vpnActive) return "VPN · " + String(netInfo.iface || "tun")
    if (isEthernetActive) return "Ethernet"
    return "Wi-Fi"
  }
  readonly property string wifiCardGlyph: {
    if (vpnActive) return "󰖂"
    if (isEthernetActive) return "󰈀"
    return wifiEnabled ? (connectedWifiRow ? connectedWifiRow.glyph : "󰤨") : "󰤭"
  }
  readonly property string wifiSubtitle: {
    if (vpnActive) {
      var vip = String(netInfo.ip || "")
      var vping = Number(netInfo.internet_ping_ms || -1)
      return (vip || tr("net.active")) + (vping > 0 ? " · " + tr("common.ms", Math.round(vping)) : "")
    }
    if (isEthernetActive) {
      var eip = String(netInfo.ip || "")
      var eping = Number(netInfo.internet_ping_ms || -1)
      return (eip || tr("common.connected")) + (eping > 0 ? " · " + tr("common.ms", Math.round(eping)) : "")
    }
    if (!wifiEnabled) return tr("common.off")
    if (connectedWifiSsid) return connectedWifiSsid
    return tr("common.on")
  }
  readonly property bool netBandPinned: netBandSelected !== "auto" && netBandSelected !== ""
  readonly property bool canSelectNetBand: String(netInfo.type || "") === "wifi" && (netBandAvailable.length > 1 || netBandPinned)

  function toggleWifi() {
    if (!nmAvailable) return
    Networking.wifiEnabled = !Networking.wifiEnabled
    Qt.callLater(refreshNetwork)
  }

  function connectWifiRow(row) {
    if (!row || !row.netObj) return
    if (row.connected) {
      if (typeof row.netObj.disconnect === "function") row.netObj.disconnect()
      else Quickshell.execDetached(["omarchy-network-wifi", "disconnect"])
      return
    }
    if (row.secure && !row.known) {
      if (wifiPasswordSsid === row.ssid) {
        wifiPasswordSsid = ""
        wifiPasswordText = ""
      } else {
        wifiPasswordSsid = row.ssid
        wifiPasswordText = ""
      }
      return
    }
    if (typeof row.netObj.connect === "function") row.netObj.connect()
    else Quickshell.execDetached(["nmcli", "device", "wifi", "connect", "--", String(row.ssid)])
  }

  function forgetWifiRow(row) {
    if (!row || !row.ssid) return
    Quickshell.execDetached(["omarchy-network-wifi", "forget", "--ssid", "--", String(row.ssid)])
    Qt.callLater(refreshNetwork)
  }

  function submitWifiPassword(row, password) {
    if (!row || !row.ssid || !password) return
    wifiPasswordSsid = ""
    wifiPasswordText = ""
    if (row.netObj && typeof row.netObj.connectWithPsk === "function") {
      row.netObj.connectWithPsk(password)
      return
    }
    if (row.netObj && typeof row.netObj.connect === "function") row.netObj.connect()
  }

  function setDnsProvider(provider) {
    if (!provider) return
    if (provider === "Custom") {
      root.close()
      Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-dns Custom"])
      return
    }
    dnsProvider = provider
    Quickshell.execDetached(["omarchy-dns", provider])
  }

  function setNetBand(band) {
    if (!band || netBandActionProc.running) return
    netBandBusy = true
    netBandSelected = String(band)
    netBandActionProc.command = ["omarchy-network-wifi", "band", String(band)]
    netBandActionProc.running = true
  }

  function toggleNetBandAuto() {
    if (netBandSelected !== "auto") {
      setNetBand("auto")
    } else {
      var target = netBandCurrent || (netBandAvailable.length > 0 ? String(netBandAvailable[0]) : "5")
      setNetBand(target)
    }
  }

  function openSpeedTest() {
    var conn = String(netInfo.ssid || (isEthernetActive ? "Ethernet" : "Wi-Fi"))
    root.close()
    Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.speedtest", JSON.stringify({ connection: conn })])
  }

  function openWifiQr() {
    var payload = ({})
    if (String(netInfo.type || "") === "wifi" && netInfo.iface) {
      payload.iface = String(netInfo.iface)
      if (netInfo.ssid) payload.ssid = String(netInfo.ssid)
    } else if (connectedWifiSsid) {
      payload.ssid = String(connectedWifiSsid)
    }
    root.close()
    Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.wifiqr", JSON.stringify(payload)])
  }

  function copyTextToClipboard(val) {
    var s = String(val || "")
    if (!s) return
    if (clipboardCopyProc.running) {
      clipboardCopyProc.queuedPayload = s
      return
    }
    clipboardCopyProc.payload = s
    clipboardCopyProc.stdinEnabled = true
    clipboardCopyProc.running = true
  }

  function copyNetText(val) {
    var s = String(val || "").trim()
    if (!s) return
    copyTextToClipboard(s)
  }

  readonly property string wifiInfoScript: pluginDir + "/scripts/wifi_info.py"
  property string wifiDetailSsid: ""
  property var wifiDetail: ({})
  property string wifiDetailPsk: ""
  property bool wifiDetailPskPendingCopy: false

  function openWifiDetail(ssid) {
    var s = String(ssid || "").trim()
    if (!s) return
    wifiDetailPsk = ""
    wifiDetailPskPendingCopy = false
    navigateTo("wifi-detail", { wifiSsid: s })
  }

  function fetchWifiDetailPsk(copyAfter) {
    var uuid = String(wifiDetail && wifiDetail.uuid ? wifiDetail.uuid : "").trim()
    if (!/^[0-9a-fA-F-]{8,64}$/.test(uuid)) return
    if (wifiDetailPsk !== "") {
      if (copyAfter) copyNetText(wifiDetailPsk)
      return
    }
    wifiDetailPskPendingCopy = !!copyAfter
    if (wifiPskProc.running) wifiPskProc.running = false
    wifiPskProc.command = ["/usr/bin/python3", root.wifiInfoScript, "get-psk", uuid]
    wifiPskProc.running = true
  }

  function clearWifiDetailSecrets() {
    wifiDetailPsk = ""
    wifiDetailPskPendingCopy = false
    wifiDetail = ({})
    wifiDetailSsid = ""
  }

  function setWifiDetailAutoConnect(enabled) {
    var uuid = String(wifiDetail && wifiDetail.uuid ? wifiDetail.uuid : "")
    if (!uuid || wifiDetailProc.running) return
    wifiDetailProc.command = ["/usr/bin/python3", root.wifiInfoScript, "set-autoconnect", uuid, enabled ? "yes" : "no", wifiDetailSsid]
    wifiDetailProc.running = true
  }

  function setWifiDetailMetered(enabled) {
    var uuid = String(wifiDetail && wifiDetail.uuid ? wifiDetail.uuid : "")
    if (!uuid || wifiDetailProc.running) return
    wifiDetailProc.command = ["/usr/bin/python3", root.wifiInfoScript, "set-metered", uuid, enabled ? "yes" : "no", wifiDetailSsid]
    wifiDetailProc.running = true
  }

  function toggleWifiDetailConnection() {
    var s = wifiDetailSsid
    if (!s) return
    for (var i = 0; i < wifiRows.length; i++) {
      if (wifiRows[i].ssid === s) {
        connectWifiRow(wifiRows[i])
        Qt.callLater(function() { if (root.currentPage === "wifi-detail") root.openWifiDetail(s) })
        return
      }
    }
    if (wifiDetail && wifiDetail.connected) {
      Quickshell.execDetached(["omarchy-network-wifi", "disconnect"])
    } else {
      var uuid = String(wifiDetail && wifiDetail.uuid ? wifiDetail.uuid : "").trim()
      if (/^[0-9a-fA-F-]{8,64}$/.test(uuid)) {
        Quickshell.execDetached(["nmcli", "connection", "up", "uuid", "--", uuid])
      } else {
        Quickshell.execDetached(["nmcli", "connection", "up", "id", "--", s])
      }
    }
    root.currentPage = "wifi"
  }

  function forgetWifiDetail() {
    var s = wifiDetailSsid
    if (!s) return
    Quickshell.execDetached(["omarchy-network-wifi", "forget", "--ssid", "--", s])
    wifiDetail = ({})
    wifiDetailSsid = ""
    currentPage = "wifi"
    Qt.callLater(refreshNetwork)
  }

  // =========================================================================
  // BLUETOOTH STATE
  // =========================================================================
  readonly property var btAdapter: Bluetooth.defaultAdapter
  readonly property bool btEnabled: btAdapter ? !!btAdapter.enabled : false
  readonly property bool btDiscovering: btAdapter ? !!btAdapter.discovering : false
  readonly property var btDevicesRaw: Bluetooth.devices ? Bluetooth.devices.values : []
  readonly property var btGroups: Model.bluetoothDeviceLists(btDevicesRaw, tr("bt.device"))
  readonly property var btConnected: btGroups.connected || []
  readonly property var btPaired: btGroups.paired || []
  readonly property var btDiscovered: btGroups.discovered || []
  property var btPending: ({})
  readonly property string btInfoScript: pluginDir + "/scripts/bt_info.py"
  property var btDetails: ({})

  onBtConnectedChanged: {
    if (opened && currentPage === "bluetooth") refreshBtInfo()
  }

  function refreshBtInfo() {
    if (!btEnabled) {
      btDetails = ({})
      return
    }
    var args = ["/usr/bin/python3", root.btInfoScript]
    for (var i = 0; i < btConnected.length; i++) {
      if (btConnected[i] && btConnected[i].address) args.push(String(btConnected[i].address))
    }
    if (btInfoProc.running) btInfoProc.running = false
    btInfoProc.command = args
    btInfoProc.running = true
  }

  function setBtTrusted(address, trusted) {
    var mac = String(address || "").trim()
    if (!mac) return
    Quickshell.execDetached(["bluetoothctl", trusted ? "trust" : "untrust", mac])
    btTrustRefreshTimer.restart()
  }

  Timer {
    id: btTrustRefreshTimer
    interval: 450
    repeat: false
    onTriggered: root.refreshBtInfo()
  }

  Process {
    id: btInfoProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "{}"))
          if (parsed && typeof parsed === "object") root.btDetails = parsed
        } catch (e) {}
      }
    }
  }

  readonly property string btSubtitle: {
    if (!btAdapter) return tr("bt.noAdapter")
    if (!btEnabled) return tr("common.off")
    if (btConnected.length === 1) return btConnected[0].name
    if (btConnected.length > 1) return tr("bt.deviceCount", btConnected.length)
    return tr("common.on")
  }

  function toggleBluetooth() { if (btAdapter) btAdapter.enabled = !btAdapter.enabled }

  function toggleBtScan() {
    if (!btAdapter || !btAdapter.enabled) return
    Quickshell.execDetached(["bluetoothctl", btDiscovering ? "--timeout=1" : "--timeout=15", "scan", btDiscovering ? "off" : "on"])
  }

  function toggleBtDevice(row) {
    if (!row || !row.address) return
    var action = row.connected ? "disconnect" : (row.paired ? "connect" : "pair")
    var copy = Object.assign({}, btPending)
    copy[row.address] = row.connected ? tr("bt.disconnecting") : tr("bt.connecting")
    btPending = copy
    btPendingClearTimer.restart()
    Quickshell.execDetached(["omarchy-bluetooth-device", action, row.address])
  }

  function forgetBtDevice(row) {
    if (!row || !row.address) return
    var copy = Object.assign({}, btPending)
    copy[row.address] = tr("bt.disconnecting")
    btPending = copy
    btPendingClearTimer.restart()
    Quickshell.execDetached(["omarchy-bluetooth-device", "forget", row.address])
  }

  Timer {
    id: btPendingClearTimer
    interval: 4500
    repeat: false
    onTriggered: root.btPending = ({})
  }

  // =========================================================================
  // FOCUS (DND), NIGHT LIGHT, STAY AWAKE, POWER & MEDIA
  // =========================================================================
  property bool dndEnabled: false
  property bool nightlightEnabled: false
  property int nightlightTemp: 6500
  property double nightlightUserEditUntil: 0
  property int nightlightPendingTemp: -1
  property bool stayAwake: false

  function toggleDnd() {
    dndEnabled = !dndEnabled
    Quickshell.execDetached(["omarchy-shell", "notifications", "setDnd", dndEnabled ? "true" : "false"])
  }

  function applyNightlightCommand(tempK) {
    var t = Math.round(Number(tempK) || 6500)
    nightlightUserEditUntil = Date.now() + 2600
    if (nightlightApplyProc.running) {
      nightlightPendingTemp = t
      return
    }
    var script = ""
    if (t >= 6000) {
      script =
        "hyprctl hyprsunset temperature 6500 >/dev/null 2>&1 || true; " +
        "hyprctl hyprsunset identity >/dev/null 2>&1 || true; " +
        "omarchy-shell -q nightlight refresh >/dev/null 2>&1 || true"
    } else {
      // Self-heal if hyprsunset is missing OR has a stale/dead socket, without spawning duplicates.
      script =
        "if ! hyprctl hyprsunset temperature >/dev/null 2>&1; then " +
        "  pkill -u \"$USER\" -x hyprsunset >/dev/null 2>&1 || true; " +
        "  sleep 0.15; " +
        "  setsid uwsm-app -- hyprsunset >/dev/null 2>&1 & " +
        "  for _ in 1 2 3 4 5 6 7 8 9 10; do " +
        "    sleep 0.2; " +
        "    hyprctl hyprsunset temperature >/dev/null 2>&1 && break; " +
        "  done; " +
        "fi; " +
        "hyprctl hyprsunset temperature " + t + " >/dev/null 2>&1 || true; " +
        "omarchy-shell -q nightlight refresh >/dev/null 2>&1 || true"
    }
    nightlightApplyProc.command = ["bash", "-lc", script]
    nightlightApplyProc.running = true
  }

  function toggleNightlight() {
    var enable = !nightlightEnabled
    var target = enable ? (nightlightTemp < 6000 && nightlightTemp >= 2500 ? nightlightTemp : 4000) : 6500
    nightlightEnabled = enable
    nightlightTemp = target
    applyNightlightCommand(target)
  }

  function setNightlightTemp(tempK) {
    var t = Math.max(2500, Math.min(5500, Math.round(Number(tempK) || 4000)))
    nightlightEnabled = true
    nightlightTemp = t
    applyNightlightCommand(t)
  }

  readonly property string killProcScript: pluginDir + "/scripts/kill_proc.py"

  function killProcess(pid, startTime, name) {
    var p = Math.round(Number(pid) || 0)
    var st = String(startTime || "").trim()
    var nm = String(name || "")
    if (p <= 1 || !/^\d+$/.test(st) || nm === "") return
    Quickshell.execDetached(["/usr/bin/python3", root.killProcScript, String(p), st, nm])
  }

  function toggleStayAwake() {
    stayAwake = !stayAwake
    Quickshell.execDetached(["omarchy-shell", "idle", stayAwake ? "disable" : "enable"])
  }

  readonly property bool batteryPresent: !!(UPower.displayDevice && UPower.displayDevice.isPresent)
  readonly property int batteryPercent: {
    var d = UPower.displayDevice
    if (!d || !d.isPresent) return 0
    var p = Number(d.percentage || 0)
    return Math.round(p <= 1 && p > 0 ? p * 100 : p)
  }
  readonly property bool batteryCharging: !!(UPower.displayDevice && UPower.displayDevice.isPresent && !UPower.onBattery)
  property var powerProfiles: ["power-saver", "balanced", "performance"]
  property string activePowerProfile: "performance"
  readonly property string sysMetricsScript: pluginDir + "/scripts/sys_metrics.py"
  property var sysMetrics: ({
    cpu: { percent: 0, temp: -1, freqGhz: 0, load1: 0, cores: [] },
    gpu: { available: false, name: "", percent: 0, temp: -1, vramUsedGb: 0, vramTotalGb: 0, vramPercent: 0, powerW: 0, powerLimitW: 0, clockMhz: 0 },
    ram: { usedGb: 0, cachedGb: 0, totalGb: 0, percent: 0, cachedPercent: 0 },
    disk: {
      usedGb: 0, availGb: 0, totalGb: 0, percent: 0, fsType: "", model: "", temp: -1,
      readKbps: 0, writeKbps: 0, readMbps: 0, writeMbps: 0,
      readIops: 0, writeIops: 0, iops: 0,
      readLatencyMs: 0, writeLatencyMs: 0, latencyMs: 0,
      busyPercent: 0, queueDepth: 0, mounts: []
    },
    net: { rxKbps: 0, txKbps: 0 },
    uptime: "",
    cpuModel: "",
    topProcesses: []
  })
  readonly property int sysHistoryCapacity: 48
  property var sysCpuHistory: []
  property var sysGpuHistory: []
  property var sysNetRxHistory: []
  property var sysNetTxHistory: []
  property var sysDiskReadHistory: []
  property var sysDiskWriteHistory: []
  property int sysHistoryVersion: 0
  readonly property string sysStreamDesiredMode: !opened ? "idle" : (currentPage === "system" ? "full" : "open")

  function pushRingSample(arr, value, cap) {
    var v = Number(value)
    if (!isFinite(v)) v = 0
    var next = Array.isArray(arr) ? arr.slice() : []
    if (next.length === 0) {
      for (var i = 0; i < cap - 1; i++) next.push(0)
      next.push(v)
      return next
    }
    next.push(v)
    if (next.length > cap) next = next.slice(next.length - cap)
    return next
  }

  function ingestSysMetricsLine(raw) {
    try {
      var parsed = JSON.parse(String(raw || "{}"))
      if (!parsed || typeof parsed !== "object" || !parsed.cpu) return
      var prev = root.sysMetrics || ({})
      if (parsed.topProcesses === undefined && Array.isArray(prev.topProcesses)) {
        parsed.topProcesses = prev.topProcesses
      }
      if (parsed.topProcessesMem === undefined && Array.isArray(prev.topProcessesMem)) {
        parsed.topProcessesMem = prev.topProcessesMem
      }
      if (!parsed.cpuModel && prev.cpuModel) {
        parsed.cpuModel = prev.cpuModel
      }
      root.sysMetrics = parsed
      var cap = root.sysHistoryCapacity
      root.sysCpuHistory = pushRingSample(root.sysCpuHistory, parsed.cpu ? parsed.cpu.percent : 0, cap)
      root.sysGpuHistory = pushRingSample(root.sysGpuHistory, parsed.gpu && parsed.gpu.available ? parsed.gpu.percent : 0, cap)
      root.sysNetRxHistory = pushRingSample(root.sysNetRxHistory, parsed.net ? parsed.net.rxKbps : 0, cap)
      root.sysNetTxHistory = pushRingSample(root.sysNetTxHistory, parsed.net ? parsed.net.txKbps : 0, cap)
      root.sysDiskReadHistory = pushRingSample(root.sysDiskReadHistory, parsed.disk ? parsed.disk.readKbps : 0, cap)
      root.sysDiskWriteHistory = pushRingSample(root.sysDiskWriteHistory, parsed.disk ? parsed.disk.writeKbps : 0, cap)
      root.sysHistoryVersion = root.sysHistoryVersion + 1
    } catch (e) {}
  }

  function syncSysStreamMode() {
    if (!sysStreamProc.running) return
    sysStreamProc.write(root.sysStreamDesiredMode + "\n")
  }

  onSysStreamDesiredModeChanged: syncSysStreamMode()

  readonly property string sysCardSummary: {
    var parts = []
    if (batteryPresent) {
      parts.push((batteryCharging ? "󰂄 " : "󰁹 ") + batteryPercent + "%")
    } else if (sysMetrics && sysMetrics.gpu && sysMetrics.gpu.available && Number(sysMetrics.gpu.powerW || 0) > 0) {
      parts.push(Math.round(Number(sysMetrics.gpu.powerW)) + "W")
    }
    if (sysMetrics && sysMetrics.gpu && sysMetrics.gpu.available && sysMetrics.disk && Number(sysMetrics.disk.totalGb || 0) > 0) {
      parts.push(tr("sys.disk", Math.round(Number(sysMetrics.disk.percent || 0))))
    }
    if (sysMetrics && sysMetrics.uptime) {
      parts.push(tr("sys.uptime", String(sysMetrics.uptime)))
    }
    return parts.join(" · ")
  }
  readonly property var powerProfileItems: {
    var out = []
    for (var i = 0; i < powerProfiles.length; i++) {
      var p = String(powerProfiles[i])
      out.push({ label: powerLabel(p), value: p, icon: Model.profileIcon(p) })
    }
    return out
  }

  function formatMetricPctTemp(pct, temp) {
    var p = Math.round(Number(pct || 0))
    var t = Number(temp)
    return t > 0 ? (p + "% " + Math.round(t) + "°C") : (p + "%")
  }

  function openBtop() {
    root.close()
    Quickshell.execDetached(["omarchy-launch-tui", "btop"])
  }

  function setPowerProfile(profile) {
    if (!profile) return
    activePowerProfile = profile
    var mode = (batteryPresent && UPower.onBattery) ? "battery" : "ac"
    Quickshell.execDetached(["omarchy-powerprofiles-set", mode, profile])
  }

  readonly property var mprisPlayers: {
    var raw = Mpris.players ? Mpris.players.values : []
    var list = []
    for (var i = 0; i < raw.length; i++) {
      var p = raw[i]
      if (p && (p.trackTitle || p.trackArtist || p.isPlaying || p.canPlay)) list.push(p)
    }
    return list
  }
  property int selectedPlayerIndex: 0
  readonly property var activePlayer: {
    if (mprisPlayers.length === 0) return null
    for (var i = 0; i < mprisPlayers.length; i++) {
      if (mprisPlayers[i].isPlaying) return mprisPlayers[i]
    }
    var idx = Math.max(0, Math.min(selectedPlayerIndex, mprisPlayers.length - 1))
    return mprisPlayers[idx]
  }
  readonly property bool hasMedia: activePlayer !== null
  function singleLineText(s) {
    return String(s || "").replace(/\s+/g, " ").trim()
  }

  readonly property string mediaTitle: {
    var title = activePlayer && activePlayer.trackTitle ? singleLineText(activePlayer.trackTitle) : ""
    return title || tr("media.nothingPlaying")
  }
  readonly property string mediaArtist: {
    if (!activePlayer) return tr("media.player")
    var artist = singleLineText(activePlayer.trackArtist)
    var app = singleLineText(activePlayer.identity || activePlayer.desktopEntry)
    if (artist && app) return artist + " · " + app
    return artist || app || tr("media.label")
  }
  readonly property string mediaArtUrl: activePlayer && activePlayer.trackArtUrl ? String(activePlayer.trackArtUrl) : ""
  readonly property bool mediaPlaying: !!(activePlayer && activePlayer.isPlaying)
  property real mediaPosition: 0
  readonly property real mediaLength: activePlayer && activePlayer.length > 0 ? Number(activePlayer.length) : 0
  readonly property bool mediaSeekable: !!(activePlayer && activePlayer.canSeek && mediaLength > 0)
  readonly property real mediaProgress: mediaLength > 0 ? Math.max(0, Math.min(1, mediaPosition / mediaLength)) : 0

  onActivePlayerChanged: {
    mediaPosition = activePlayer && activePlayer.positionSupported ? Number(activePlayer.position || 0) : 0
  }

  function seekMediaToRatio(ratio) {
    if (!activePlayer || !mediaSeekable) return
    var clamped = Math.max(0, Math.min(1, Number(ratio) || 0))
    var targetSec = clamped * mediaLength
    activePlayer.position = targetSec
    mediaPosition = targetSec
  }

  Timer {
    interval: 1000
    running: root.opened && root.hasMedia && root.mediaLength > 0
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (root.activePlayer && root.activePlayer.positionSupported) {
        root.mediaPosition = Number(root.activePlayer.position || 0)
      }
    }
  }

  function cycleMediaPlayer() {
    if (mprisPlayers.length <= 1) return
    selectedPlayerIndex = (selectedPlayerIndex + 1) % mprisPlayers.length
  }

  // =========================================================================
  // REFRESH, WATCHERS & BACKGROUND PROCESSES (ZERO-BLOCKING OPEN)
  // =========================================================================
  function refreshMonitor() { if (!monitorStateProc.running) monitorStateProc.running = true }
  function refreshPower() { if (!profilesProc.running) profilesProc.running = true }
  function refreshToggles() { if (!togglesProbeProc.running) togglesProbeProc.running = true }
  function refreshNetStatusOnly() { if (!netStatusProc.running) netStatusProc.running = true }
  function refreshNetwork() {
    if (!netStatusProc.running) netStatusProc.running = true
    if (!dnsStatusProc.running) dnsStatusProc.running = true
    if (!netBandProc.running) netBandProc.running = true
    if (opened && currentPage === "wifi" && wifiDevice) wifiDevice.scannerEnabled = true
  }
  function refreshMainVisible() {
    refreshToggles()
    refreshNetStatusOnly()
  }
  function warmInitialCache() {
    refreshMonitor()
    refreshToggles()
    refreshNetStatusOnly()
    refreshLocalSend()
    resolveVolumeSink()
  }

  Timer {
    id: closeResetTimer
    interval: 150
    repeat: false
    onTriggered: {
      if (root.opened) return
      root.resetNavHistory()
      root._prevPage = "main"
      root.currentPage = "main"
    }
  }

  onOpenedChanged: {
    if (opened) {
      closeResetTimer.stop()
      resetNavHistory()
      if (currentPage !== "main") {
        _prevPage = "main"
        currentPage = "main"
      }
      pageSlideAnim.stop()
      mainColumn.x = 0
      mainColumn.opacity = 1
      subPageColumn.x = 0
      subPageColumn.opacity = 1
      subPageBody.x = 0
      subPageBody.opacity = 1
      selectedMonitorName = ""
      wifiPasswordSsid = ""
      wifiPasswordText = ""
      lsEditingAlias = false
      // Paint immediately from live streaming cache with zero frame-1 subprocesses.
      openRefreshTimer.restart()
    } else {
      openRefreshTimer.stop()
      clearWifiDetailSecrets()
      wifiPasswordSsid = ""
      wifiPasswordText = ""
      if (wifiDevice) wifiDevice.scannerEnabled = false
      closeResetTimer.restart()
    }
  }

  onCurrentPageChanged: {
    var prev = _prevPage
    _prevPage = currentPage
    if (currentPage !== "wifi-detail") {
      wifiDetailPsk = ""
      wifiDetailPskPendingCopy = false
      wifiDetail = ({})
    }
    if (!opened) return
    if (prev !== currentPage) {
      var target = currentPage === "main"
        ? mainColumn
        : (prev === "main" ? subPageColumn : subPageBody)
      activePageContainer.runPageTransition(target, navDirection)
    }
    if (currentPage !== "wifi" && wifiDevice) wifiDevice.scannerEnabled = false
    if (currentPage === "system") {
      if (batteryPresent) refreshPower()
    } else if (currentPage === "display" || currentPage === "display-hdr") {
      refreshMonitor()
      refreshHdr()
    } else if (currentPage === "audio") {
      refreshAudioAvailability()
    } else if (currentPage === "wifi") {
      refreshNetwork()
    } else if (currentPage === "bluetooth") {
      refreshBtInfo()
    } else if (currentPage === "localsend") {
      refreshLocalSend()
      if (lsRunning) scanLocalSend()
    }
  }

  // Warm cached state once shortly after shell startup so even the first click is instant.
  Timer {
    id: startupWarmTimer
    interval: 900
    running: true
    repeat: false
    onTriggered: root.warmInitialCache()
  }

  // Deferred refresh after opening so click-to-paint has zero fork/D-Bus overhead.
  Timer {
    id: openRefreshTimer
    interval: 140
    repeat: false
    onTriggered: if (root.opened && root.currentPage === "main") root.refreshMainVisible()
  }

  // Safety backoff restart if the telemetry stream process ever exits unexpectedly.
  Timer {
    id: sysStreamRestartTimer
    interval: 5000
    repeat: false
    onTriggered: if (!sysStreamProc.running) sysStreamProc.running = true
  }

  // Live network telemetry tick while Wi-Fi sub-page is open.
  Timer {
    interval: 2000
    running: root.opened && root.currentPage === "wifi"
    repeat: true
    onTriggered: root.refreshNetStatusOnly()
  }

  // Light periodic sync for active page state while open.
  Timer {
    interval: 5000
    running: root.opened
    repeat: true
    onTriggered: {
      root.refreshToggles()
      if (root.currentPage === "main" || root.currentPage === "wifi") root.refreshNetStatusOnly()
      if (root.currentPage === "display") root.refreshMonitor()
    }
  }

  Timer {
    interval: 600
    running: root.opened && (root.currentPage === "localsend" || root.lsActiveTransfers.length > 0)
    repeat: true
    onTriggered: root.refreshLocalSend()
  }

  Timer {
    id: monitorSettleTimer
    interval: 350
    repeat: false
    onTriggered: root.refreshMonitor()
  }

  Timer {
    id: hdrSettleTimer
    interval: 1500
    repeat: false
    onTriggered: root.refreshHdr()
  }

  Timer {
    interval: 15000
    running: true
    repeat: true
    onTriggered: root.resolveVolumeSink()
  }

  Timer {
    interval: 400
    running: root.lsPrimaryToast !== null
    repeat: true
    triggeredOnStart: true
    onTriggered: { if (!notifProbeProc.running) notifProbeProc.running = true }
  }

  FileView {
    id: lsStateWatcher
    path: Quickshell.env("XDG_RUNTIME_DIR")
      ? (Quickshell.env("XDG_RUNTIME_DIR") + "/localsend-drop/state.json")
      : (root.homeDir + "/.local/state/localsend-drop/runtime/state.json")
    watchChanges: true
    printErrors: false
    onLoaded: {
      var raw = text()
      if (raw && raw.trim() !== "") root.applyLocalSendJson(raw)
    }
    onFileChanged: reload()
  }

  FileView {
    id: notifLiveWatcher
    path: root.homeDir + "/.local/state/omarchy/notifications/live.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.updateNotifOffsetFromLiveJson(text())
    onFileChanged: reload()
  }

  FileView {
    id: dndFileWatcher
    path: root.homeDir + "/.local/state/omarchy/notifications/quiet.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text() || "{}")
        if (parsed.doNotDisturb !== undefined) root.dndEnabled = parsed.doNotDisturb === true
        else if (parsed.dnd !== undefined) root.dndEnabled = parsed.dnd === true
      } catch (e) {}
    }
    onFileChanged: reload()
  }

  FileView {
    id: stayAwakeDirWatcher
    path: root.homeDir + "/.local/state/omarchy/indicators"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshToggles()
  }

  Process {
    id: notifProbeProc
    command: ["omarchy-shell", "notifications", "probe"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var p = JSON.parse(String(text || "{}"))
          var cnt = Number(p.toasts || 0)
          root.lsProbeToastCount = isFinite(cnt) ? cnt : 0
          if (root.lsProbeToastCount === 0) {
            root.lsLiveToastCount = 0
            root.lsNotifOffsetPx = 0
          } else if (root.lsLiveToastCount === 0) {
            root.lsNotifOffsetPx = Math.min(480, root.lsProbeToastCount * Style.space(116))
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: volumeSinkProc
    command: ["omarchy-audio-output-sink"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.volumeSinkName = String(text || "").trim()
    }
  }

  Process {
    id: sinkAvailProc
    command: ["omarchy-audio-sink-availability"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.sinkAvailability = Model.parseAvailability(text)
    }
  }

  Process {
    id: sourceAvailProc
    command: ["omarchy-audio-sink-availability", "sources"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.sourceAvailability = Model.parseAvailability(text)
    }
  }

  Process {
    id: audioHwProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "{}"))
          if (parsed && typeof parsed === "object" && parsed.present !== undefined) {
            root.audioHw = parsed
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: clipboardCopyProc
    property string payload: ""
    property string queuedPayload: ""
    command: ["wl-copy", "--type", "text/plain;charset=utf-8"]
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    onExited: {
      if (queuedPayload !== "") {
        var next = queuedPayload
        queuedPayload = ""
        root.copyTextToClipboard(next)
      }
    }
  }

  Process {
    id: monitorStateProc
    command: ["omarchy-monitor-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseMonitorState(text)
        root.brightnessAvailable = parsed.brightnessAvailable
        if (!setBrightnessProc.running) root.brightnessPercent = parsed.brightnessPercent
        root.focusedMonitor = parsed.focusedMonitor
        root.monitorScale = parsed.monitorScale
        root.displays = parsed.displays
      }
    }
  }

  Process {
    id: monitorActionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: {
      if (!running) {
        root.refreshMonitor()
        monitorSettleTimer.restart()
      }
    }
  }

  Process {
    id: setBrightnessProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: {
      if (!running) {
        if (root.brightnessSetQueued) {
          root.setBrightness(root.pendingBrightnessPercent, root.pendingBrightnessMonitor)
        } else {
          root.refreshMonitor()
        }
      }
    }
  }

  Process {
    id: netStatusProc
    command: ["omarchy-network-status", "--verbose"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.netInfo = Model.parseKeyValue(text)
    }
  }

  Process {
    id: dnsStatusProc
    command: ["omarchy-dns"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var d = String(text || "").trim()
        if (d) root.dnsProvider = d
      }
    }
  }

  Process {
    id: hdrProbeProc
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (Date.now() < root.hdrUserEditUntil) return
        try {
          var arr = JSON.parse(String(text || "[]"))
          var map = ({})
          if (Array.isArray(arr)) {
            for (var i = 0; i < arr.length; i++) {
              var m = arr[i]
              if (!m || !m.name) continue
              var hw = m.hardwareDetails || ({})
              var cm = String(m.colorManagementPreset || "srgb").toLowerCase()
              var isHdr = (cm === "hdr" || cm === "hdredid")
              map[String(m.name)] = {
                capable: !!hw.hdr,
                bt2020: !!hw.bt2020,
                chroma: !!hw.chroma,
                cm: cm,
                enabled: isHdr,
                sdrBrightness: Number(m.sdrBrightness || 1.0),
                sdrSaturation: Number(m.sdrSaturation || 1.0),
                sdrMinLuminance: Number(m.sdrMinLuminance !== undefined ? m.sdrMinLuminance : 0.2),
                sdrMaxLuminance: Number(m.sdrMaxLuminance || 80),
                x: Number(m.x || 0),
                y: Number(m.y || 0)
              }
            }
          }
          root.monitorHdrMap = map
        } catch (e) {}
      }
    }
  }

  Process {
    id: hdrAutoProbeProc
    command: ["hyprctl", "getoption", "render:cm_auto_hdr", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var obj = JSON.parse(String(text || "{}"))
          if (obj && obj.int !== undefined) root.hdrAutoMode = Number(obj.int) || 0
        } catch (e) {}
      }
    }
  }

  Process {
    id: wifiDetailProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "{}"))
          if (parsed && typeof parsed === "object" && parsed.ssid) {
            root.wifiDetail = parsed
          }
        } catch (e) {}
      }
    }
  }

  Process {
    id: wifiPskProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "{}"))
          var psk = parsed && parsed.psk ? String(parsed.psk) : ""
          var curUuid = String(root.wifiDetail && root.wifiDetail.uuid ? root.wifiDetail.uuid : "")
          if (psk && parsed.uuid === curUuid && root.opened && root.currentPage === "wifi-detail") {
            if (root.wifiDetailPskPendingCopy) {
              root.wifiDetailPskPendingCopy = false
              root.copyNetText(psk)
            } else {
              root.wifiDetailPsk = psk
            }
          } else {
            root.wifiDetailPskPendingCopy = false
          }
        } catch (e) {
          root.wifiDetailPskPendingCopy = false
        }
      }
    }
  }

  Process {
    id: netBandProc
    command: ["omarchy-network-band"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var kv = Model.parseKeyValue(text)
        var avail = String(kv.available || "").trim()
        var list = avail ? avail.split(/\s+/).filter(function(x) { return x !== "" }) : []
        if (root.netBandBusy && list.length === 0) return
        root.netBandCurrent = String(kv.band || "")
        root.netBandSelected = String(kv.selected || "auto")
        root.netBandAvailable = list
      }
    }
  }

  Process {
    id: netBandActionProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: {
      if (!running) {
        root.netBandBusy = false
        root.refreshNetwork()
      }
    }
  }

  Process {
    id: profilesProc
    command: ["omarchy-powerprofiles-list", "--active-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parsed = Model.parseProfiles(text)
        if (parsed.profiles.length > 0) {
          root.powerProfiles = parsed.profiles
          root.activePowerProfile = parsed.activeProfile
        }
      }
    }
  }

  Process {
    id: sysStreamProc
    command: ["/usr/bin/python3", root.sysMetricsScript, "--stream"]
    running: true
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(line) { root.ingestSysMetricsLine(line) }
    }
    onRunningChanged: {
      if (running) Qt.callLater(root.syncSysStreamMode)
      else sysStreamRestartTimer.restart()
    }
  }

  Process {
    id: nightlightApplyProc
    onExited: function() {
      if (root.nightlightPendingTemp >= 0) {
        var next = root.nightlightPendingTemp
        root.nightlightPendingTemp = -1
        root.applyNightlightCommand(next)
      }
    }
  }

  Process {
    id: togglesProbeProc
    command: [
      "bash", "-c",
      "dnd=$(omarchy-shell notifications isDnd 2>/dev/null || echo off); " +
      "nl=$(omarchy-shell nightlight status 2>/dev/null || echo '{}'); " +
      "sa=$([[ -f \"$HOME/.local/state/omarchy/indicators/stay-awake\" ]] && echo yes || echo no); " +
      "printf '%s\\n%s\\n%s\\n' \"$dnd\" \"$nl\" \"$sa\""
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var dndRaw = String(lines[0] || "").trim()
        if (dndRaw === "on" || dndRaw === "off") root.dndEnabled = (dndRaw === "on")
        if (!nightlightApplyProc.running && Date.now() >= root.nightlightUserEditUntil) {
          try {
            var nlJson = JSON.parse(String(lines[1] || "{}"))
            if (nlJson.enabled !== undefined) root.nightlightEnabled = !!nlJson.enabled
            if (nlJson.temperature) root.nightlightTemp = Number(nlJson.temperature)
          } catch (e) {}
        }
        var saRaw = String(lines[2] || "").trim()
        if (saRaw === "yes" || saRaw === "no") root.stayAwake = (saRaw === "yes")
      }
    }
  }

  Process {
    id: lsDaemonProc
    command: ["/usr/bin/python3", root.lsCliScript, "daemon"]
    running: root.lsWantRunning
    onRunningChanged: {
      if (!running && root.lsRunning) root.refreshLocalSend()
    }
  }

  Timer {
    id: lsStartSettleTimer
    interval: 450
    repeat: false
    onTriggered: root.refreshLocalSend()
  }

  Process {
    id: lsStatusProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyLocalSendJson(text)
    }
  }

  Process {
    id: lsActionProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (String(text || "").trim() !== "") root.applyLocalSendJson(text)
        else root.refreshLocalSend()
      }
    }
  }

  // --- IPC Handler ---
  IpcHandler {
    target: "trikoo.control-center"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function openPage(page: string) {
      root.open()
      root.currentPage = page || "main"
    }
    function openWifiDetail(ssid: string) {
      root.open()
      root.openWifiDetail(ssid)
    }
  }

  implicitWidth: barButton.implicitWidth
  implicitHeight: barButton.implicitHeight

  // --- Top Bar Button ---
  BarIconButton {
    id: barButton
    anchors.fill: parent
    bar: root.bar
    tooltipText: ""

    iconComponent: Component {
      Shape {
        id: switchGlyph
        width: 16
        height: 12
        antialiasing: true
        layer.enabled: true
        layer.samples: 4

        ShapePath {
          fillColor: barButton.foreground
          strokeWidth: 0
          fillRule: ShapePath.OddEvenFill
          PathSvg {
            path: "M0 0h16v12H0V0ZM1 1v4h9V1H1Zm5 6v4h9V7H6Z"
          }
        }
      }
    }

    onPressed: function(b) {
      if (b === Qt.RightButton) {
        root.open()
        root.navigateTo("customize")
      } else if (b === Qt.MiddleButton) {
        root.toggleOutputMute()
      } else {
        root.toggle()
      }
    }
  }

  // =========================================================================
  // MAIN FLOATING CONTROL CENTER PANEL
  // =========================================================================
  KeyboardPanel {
    id: panel
    anchorItem: barButton
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    padding: Style.space(14)
    contentWidth: panel.fittedContentWidth(Style.space(384))
    contentHeight: panel.fittedContentHeight(activePageContainer.implicitHeight, Style.space(780))

    // Subtract the bar strip from the overlay input mask so clicks on sibling
    // bar widgets (Wi-Fi, Power, Clock, etc.) reach the real bar directly in
    // one click instead of being swallowed by PluginBarApi's scoped clickTargets.
    mask: Region {
      x: panel.barPos === "left" ? panel.barThickness : 0
      y: panel.barPos === "top" ? panel.barThickness : 0
      width: (panel.barPos === "left" || panel.barPos === "right")
        ? Math.max(0, panel.screenW - panel.barThickness)
        : panel.screenW
      height: (panel.barPos === "top" || panel.barPos === "bottom")
        ? Math.max(0, panel.screenH - panel.barThickness)
        : panel.screenH
    }

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.currentPage !== "main") root.navigateBack()
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Back || ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Left)) {
          if (root.navigateBack()) event.accepted = true
          return
        }
        if (event.key === Qt.Key_Forward || ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Right)) {
          if (root.navigateForward()) event.accepted = true
          return
        }
        if (root.keyboardShortcutsEnabled && root.currentPage === "main" && event.modifiers === Qt.NoModifier) {
          var t = String(event.text || "").toLowerCase()
          if (t === "w") { root.navigateTo("wifi"); event.accepted = true }
          else if (t === "b") { root.navigateTo("bluetooth"); event.accepted = true }
          else if (t === "l") { root.navigateTo("localsend"); event.accepted = true }
          else if (t === "s") { root.navigateTo("system"); event.accepted = true }
          else if (t === "d") { root.navigateTo("display"); event.accepted = true }
          else if (t === "a") { root.navigateTo("audio"); event.accepted = true }
          else if (t === "n") { root.toggleNightlight(); event.accepted = true }
          else if (t === "m") { root.toggleOutputMute(); event.accepted = true }
          else if (t === ",") { root.navigateTo("customize"); event.accepted = true }
        }
      }

      // Mouse side buttons (Back / Forward) work anywhere in the panel like Chrome.
      // Placed at z: -1 (behind activePageContainer) so Back/Forward bubble here
      // cleanly without ever sitting above child cursor/hover areas.
      MouseArea {
        id: sideNavMouse
        anchors.fill: parent
        anchors.margins: -panel.padding
        z: -1
        enabled: true
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        hoverEnabled: false
        onPressed: function(mouse) {
          if (mouse.button === Qt.BackButton) {
            root.navigateBack()
            mouse.accepted = true
          } else if (mouse.button === Qt.ForwardButton) {
            root.navigateForward()
            mouse.accepted = true
          }
        }
      }

      Item {
        id: activePageContainer
        width: parent.width
        implicitHeight: root.currentPage === "main" ? mainColumn.implicitHeight : subPageColumn.implicitHeight
        height: implicitHeight
        clip: true

        property Item _slideTarget: null
        property real _slideFromX: 0

        function runPageTransition(target, dir) {
          if (!target) return
          pageSlideAnim.stop()
          mainColumn.x = 0
          mainColumn.opacity = 1
          subPageColumn.x = 0
          subPageColumn.opacity = 1
          subPageBody.x = 0
          subPageBody.opacity = 1
          var dur = Style.duration(180)
          if (dur <= 0) return
          _slideTarget = target
          _slideFromX = (dir >= 0 ? 1 : -1) * Style.space(18)
          target.x = _slideFromX
          target.opacity = 0
          pageSlideAnim.restart()
        }

        ParallelAnimation {
          id: pageSlideAnim
          NumberAnimation {
            target: activePageContainer._slideTarget
            property: "x"
            from: activePageContainer._slideFromX
            to: 0
            duration: Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
          NumberAnimation {
            target: activePageContainer._slideTarget
            property: "opacity"
            from: 0
            to: 1
            duration: Style.duration(150)
            easing.type: Easing.OutCubic
          }
        }

        // =====================================================================
        // MAIN BENTO GRID VIEW (Dynamic macOS-style customizable order & visibility)
        // =====================================================================
        Item {
          id: mainColumn
          visible: root.currentPage === "main"
          width: parent.width
          readonly property int spacing: Style.space(10)
          // Only animate section y-shifts while actively viewing main (e.g. media
          // appearing/disappearing); never while opening or navigating back.
          readonly property bool layoutAnimReady: root.opened && root.currentPage === "main" && !pageSlideAnim.running

          function sectionItem(key) {
            if (key === "bento") return topBentoRow
            if (key === "system") return systemBentoCard
            if (key === "display") return displayBentoCard
            if (key === "sound") return soundBentoCard
            if (key === "media") return mediaBentoCard
            if (key === "actions") return footerActionsRow
            return null
          }

          // Pure data visibility check (independent of mainColumn/panel .visible)
          // so cards keep their true y positions while closed or on a sub-page.
          function sectionShown(key) {
            if (!root.isSectionEnabled(key)) return false
            if (key === "bento") {
              return root.tileVisible("wifi") || root.tileVisible("bluetooth") || root.tileVisible("localsend")
                  || root.tileVisible("dnd") || root.tileVisible("nightlight") || root.tileVisible("stayawake")
            }
            if (key === "media") {
              return root.hasMedia
            }
            if (key === "actions") {
              return root.visibleQuickActions.length > 0
            }
            return true
          }

          function sectionHeight(key) {
            var it = sectionItem(key)
            if (!it) return 0
            return it.height > 0 ? it.height : it.implicitHeight
          }

          function sectionY(key) {
            var order = root.layoutOrder
            var pos = 0
            for (var i = 0; i < order.length; i++) {
              var k = order[i]
              if (k === key) return pos
              if (sectionShown(k)) pos += sectionHeight(k) + spacing
            }
            return pos
          }

          readonly property real sectionsTotalHeight: {
            var order = root.layoutOrder
            var h = 0
            var shown = 0
            for (var i = 0; i < order.length; i++) {
              var k = order[i]
              if (sectionShown(k)) {
                if (shown > 0) h += spacing
                h += sectionHeight(k)
                shown++
              }
            }
            return h
          }

          implicitHeight: sectionsTotalHeight + (sectionsTotalHeight > 0 ? Style.space(6) : 0) + editControlsStrip.implicitHeight

          // --- ROW 1: Connectivity Left | Focus + NightLight/StayAwake Right ---
          Row {
            id: topBentoRow
            readonly property bool hasConn: root.tileVisible("wifi") || root.tileVisible("bluetooth") || root.tileVisible("localsend")
            readonly property bool hasFocus: root.tileVisible("dnd") || root.tileVisible("nightlight") || root.tileVisible("stayawake")
            visible: root.isSectionEnabled("bento") && (hasConn || hasFocus)
            y: mainColumn.sectionY("bento")
            width: parent.width
            height: bentoHeight
            spacing: Style.space(10)
            readonly property real colWidth: (hasConn && hasFocus) ? Math.floor((width - spacing) / 2) : width
            readonly property int bentoHeight: Style.space(184)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            BentoCard {
              visible: topBentoRow.hasConn
              theme: themeTokens
              width: topBentoRow.colWidth
              height: topBentoRow.bentoHeight
              padding: Style.space(10)

              Column {
                anchors.fill: parent
                spacing: Style.space(6)
                readonly property int visCount: (root.tileVisible("wifi") ? 1 : 0) + (root.tileVisible("bluetooth") ? 1 : 0) + (root.tileVisible("localsend") ? 1 : 0)
                readonly property real rowH: Math.floor((height - spacing * Math.max(0, visCount - 1)) / Math.max(1, visCount))

                ConnectivityRow {
                  visible: root.tileVisible("wifi")
                  theme: themeTokens
                  width: parent.width
                  height: parent.rowH
                  iconText: root.wifiCardGlyph
                  title: root.wifiCardTitle
                  subtitle: root.wifiSubtitle
                  active: root.wifiEnabled || root.isEthernetActive || root.vpnActive
                  onIconClicked: root.toggleWifi()
                  onRowClicked: root.navigateTo("wifi")
                }

                ConnectivityRow {
                  visible: root.tileVisible("bluetooth")
                  theme: themeTokens
                  width: parent.width
                  height: parent.rowH
                  iconText: !root.btEnabled ? "󰂲" : (root.btConnected.length > 0 ? "󰂱" : "󰂯")
                  title: "Bluetooth"
                  subtitle: root.btSubtitle
                  active: root.btEnabled
                  onIconClicked: root.toggleBluetooth()
                  onRowClicked: root.navigateTo("bluetooth")
                }

                ConnectivityRow {
                  visible: root.tileVisible("localsend")
                  theme: themeTokens
                  width: parent.width
                  height: parent.rowH
                  iconSource: Qt.resolvedUrl("localsend-symbolic.svg")
                  title: root.tr("ls.title")
                  subtitle: root.lsSubtitle
                  active: root.lsRunning
                  onIconClicked: root.toggleLocalSend()
                  onRowClicked: root.navigateTo("localsend")
                }
              }
            }

            Column {
              visible: topBentoRow.hasFocus
              width: topBentoRow.colWidth
              height: topBentoRow.bentoHeight
              spacing: Style.space(10)
              readonly property bool hasDnd: root.tileVisible("dnd")
              readonly property bool hasBottomModes: root.tileVisible("nightlight") || root.tileVisible("stayawake")
              readonly property int halfHeight: Math.floor((height - spacing) / 2)

              BentoCard {
                visible: parent.hasDnd
                theme: themeTokens
                width: parent.width
                height: parent.hasBottomModes ? parent.halfHeight : parent.height
                active: root.dndEnabled
                clickable: true
                onClicked: root.toggleDnd()

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(10)

                  IconBadge {
                    theme: themeTokens
                    anchors.verticalCenter: parent.verticalCenter
                    size: Style.space(34)
                    iconText: root.dndEnabled ? "󰂛" : "󰂚"
                    active: root.dndEnabled
                    interactive: false
                  }

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Style.space(44)
                    spacing: Style.space(1)

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: root.tr("dnd.title")
                      color: themeTokens.fg
                      font.family: themeTokens.uiFontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.weight: Font.DemiBold
                      elide: Text.ElideRight
                    }

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: root.dndEnabled ? root.tr("dnd.enabled") : root.tr("common.off")
                      color: root.dndEnabled ? themeTokens.accent : themeTokens.dimFg
                      font.family: themeTokens.uiFontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }
                }
              }

              Row {
                visible: parent.hasBottomModes
                width: parent.width
                height: parent.hasDnd ? parent.halfHeight : parent.height
                spacing: Style.space(10)
                readonly property bool bothModes: root.tileVisible("nightlight") && root.tileVisible("stayawake")
                readonly property real miniWidth: bothModes ? Math.floor((width - spacing) / 2) : width

                BentoCard {
                  visible: root.tileVisible("nightlight")
                  theme: themeTokens
                  width: parent.miniWidth
                  height: parent.height
                  active: root.nightlightEnabled
                  clickable: true
                  onClicked: root.toggleNightlight()

                  Column {
                    anchors.centerIn: parent
                    width: parent.width - Style.space(10)
                    spacing: Style.space(6)

                    IconBadge {
                      theme: themeTokens
                      anchors.horizontalCenter: parent.horizontalCenter
                      size: Style.space(30)
                      iconText: "󰔎"
                      active: root.nightlightEnabled
                      interactive: false
                    }

                    Text {
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText
                      text: root.tr("nightlight.title")
                      color: themeTokens.fg
                      font.family: themeTokens.uiFontFamily
                      font.pixelSize: Style.font.caption
                      font.weight: Font.Medium
                      elide: Text.ElideRight
                    }
                  }
                }

                BentoCard {
                  visible: root.tileVisible("stayawake")
                  theme: themeTokens
                  width: parent.miniWidth
                  height: parent.height
                  active: root.stayAwake
                  clickable: true
                  onClicked: root.toggleStayAwake()

                  Column {
                    anchors.centerIn: parent
                    width: parent.width - Style.space(10)
                    spacing: Style.space(6)

                    IconBadge {
                      theme: themeTokens
                      anchors.horizontalCenter: parent.horizontalCenter
                      size: Style.space(30)
                      iconText: "󰅶"
                      active: root.stayAwake
                      interactive: false
                    }

                    Text {
                      width: parent.width
                      horizontalAlignment: Text.AlignHCenter
                      textFormat: Text.PlainText
                      text: root.tr("stayAwake.title")
                      color: themeTokens.fg
                      font.family: themeTokens.uiFontFamily
                      font.pixelSize: Style.font.caption
                      font.weight: Font.Medium
                      elide: Text.ElideRight
                    }
                  }
                }
              }
            }
          }

          // --- ROW 2: Live Dual-Trace Oscilloscope & Hardware Telemetry Card ---
          BentoCard {
            id: systemBentoCard
            visible: root.isSectionEnabled("system")
            y: mainColumn.sectionY("system")
            theme: themeTokens
            width: parent.width
            implicitHeight: sysCardCol.implicitHeight + Style.space(16)
            padding: Style.space(8)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            Column {
              id: sysCardCol
              width: parent.width
              spacing: Style.space(6)
              readonly property var cpuObj: root.sysMetrics && root.sysMetrics.cpu ? root.sysMetrics.cpu : ({ percent: 0, temp: -1, freqGhz: 0 })
              readonly property var gpuObj: root.sysMetrics && root.sysMetrics.gpu ? root.sysMetrics.gpu : ({ available: false, percent: 0, temp: -1, powerW: 0 })
              readonly property var ramObj: root.sysMetrics && root.sysMetrics.ram ? root.sysMetrics.ram : ({ usedGb: 0, totalGb: 0, percent: 0, cachedPercent: 0 })
              readonly property var diskObj: root.sysMetrics && root.sysMetrics.disk ? root.sysMetrics.disk : ({ percent: 0, availGb: 0, totalGb: 0, latencyMs: 0 })
              readonly property bool cpuHot: Number(cpuObj.percent || 0) >= 85 || Number(cpuObj.temp || 0) >= 80
              readonly property bool gpuHot: Number(gpuObj.percent || 0) >= 90 || Number(gpuObj.temp || 0) >= 82
              readonly property bool ramHot: Number(ramObj.percent || 0) >= 88
              readonly property bool diskHot: Number(diskObj.percent || 0) >= 90 || Number(diskObj.latencyMs || 0) >= 20

              CardHeader {
                theme: themeTokens
                title: root.tr("sys.header")
                summary: root.sysCardSummary
                onClicked: root.navigateTo("system")
              }

              TelemetryGraph {
                theme: themeTokens
                width: parent.width - Style.space(4)
                anchors.horizontalCenter: parent.horizontalCenter
                height: Style.space(66)
                primaryHistory: root.sysCpuHistory
                secondaryHistory: root.sysGpuHistory
                secondaryVisible: !!sysCardCol.gpuObj.available
                historyVersion: root.sysHistoryVersion
                primaryLabel: "CPU"
                secondaryLabel: "GPU"
                primaryColor: sysCardCol.cpuHot ? themeTokens.urgent : themeTokens.accent
                secondaryColor: sysCardCol.gpuHot ? themeTokens.urgent : themeTokens.secondaryAccent
                sampleIntervalSec: 1.0
              }

              Row {
                width: parent.width - Style.space(4)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(6)
                readonly property int cols: 3
                readonly property real tileW: Math.floor((width - spacing * (cols - 1)) / cols)

                // CPU micro-tile
                Rectangle {
                  width: parent.tileW
                  height: Style.space(34)
                  radius: Math.min(themeTokens.radius, Style.space(4))
                  color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.04)
                  border.width: 1
                  border.color: themeTokens.cardBorder

                  Column {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(7)
                    anchors.rightMargin: Style.space(7)
                    anchors.topMargin: Style.space(4)
                    anchors.bottomMargin: Style.space(5)
                    spacing: Style.space(2)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(3)
                      Text {
                        textFormat: Text.PlainText
                        text: "CPU"
                        color: themeTokens.dimFg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                      }
                      Text {
                        textFormat: Text.PlainText
                        text: Number(sysCardCol.cpuObj.temp || 0) > 0
                          ? (Math.round(Number(sysCardCol.cpuObj.temp)) + "°C")
                          : (Number(sysCardCol.cpuObj.freqGhz || 0) > 0
                              ? (Number(sysCardCol.cpuObj.freqGhz).toFixed(2) + " GHz")
                              : (Math.round(Number(sysCardCol.cpuObj.percent || 0)) + "%"))
                        color: sysCardCol.cpuHot ? themeTokens.urgent : themeTokens.fg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }
                    }

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: Number(sysCardCol.cpuObj.temp || 0) > 0 && Number(sysCardCol.cpuObj.freqGhz || 0) > 0
                        ? (Number(sysCardCol.cpuObj.freqGhz).toFixed(2) + " GHz")
                        : (Number(sysCardCol.cpuObj.load1 || 0) > 0
                            ? ("Load " + Number(sysCardCol.cpuObj.load1).toFixed(2))
                            : (Math.round(Number(sysCardCol.cpuObj.percent || 0)) + "% load"))
                      color: themeTokens.subtleFg
                      font.family: themeTokens.fontFamily
                      font.pixelSize: Style.font.caption - 2
                      elide: Text.ElideRight
                    }
                  }
                }

                // GPU micro-tile
                Rectangle {
                  visible: !!sysCardCol.gpuObj.available
                  width: parent.tileW
                  height: Style.space(34)
                  radius: Math.min(themeTokens.radius, Style.space(4))
                  color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.04)
                  border.width: 1
                  border.color: themeTokens.cardBorder

                  Column {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(7)
                    anchors.rightMargin: Style.space(7)
                    anchors.topMargin: Style.space(4)
                    anchors.bottomMargin: Style.space(5)
                    spacing: Style.space(2)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(3)
                      Text {
                        textFormat: Text.PlainText
                        text: "GPU"
                        color: themeTokens.dimFg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                      }
                      Text {
                        textFormat: Text.PlainText
                        text: Number(sysCardCol.gpuObj.temp || 0) > 0 ? (Math.round(Number(sysCardCol.gpuObj.temp)) + "°C") : "—"
                        color: sysCardCol.gpuHot ? themeTokens.urgent : themeTokens.fg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }
                    }

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: Number(sysCardCol.gpuObj.vramTotalGb || 0) > 0
                        ? (Number(sysCardCol.gpuObj.vramUsedGb || 0).toFixed(1) + "/" + Math.round(Number(sysCardCol.gpuObj.vramTotalGb)) + "G")
                        : (Math.round(Number(sysCardCol.gpuObj.percent || 0)) + "%")
                      color: themeTokens.subtleFg
                      font.family: themeTokens.fontFamily
                      font.pixelSize: Style.font.caption - 2
                      elide: Text.ElideRight
                    }
                  }
                }

                // RAM micro-tile with Active + Cached stacked bar
                Rectangle {
                  width: parent.tileW
                  height: Style.space(34)
                  radius: Math.min(themeTokens.radius, Style.space(4))
                  color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.04)
                  border.width: 1
                  border.color: themeTokens.cardBorder

                  Column {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(7)
                    anchors.rightMargin: Style.space(7)
                    anchors.topMargin: Style.space(4)
                    anchors.bottomMargin: Style.space(5)
                    spacing: Style.space(4)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(3)
                      Text {
                        textFormat: Text.PlainText
                        text: "RAM"
                        color: themeTokens.dimFg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                      }
                      Text {
                        textFormat: Text.PlainText
                        text: Number(sysCardCol.ramObj.totalGb || 0) > 0
                          ? (Number(sysCardCol.ramObj.usedGb || 0).toFixed(1) + "/" + Math.round(Number(sysCardCol.ramObj.totalGb)) + "G")
                          : "—"
                        color: sysCardCol.ramHot ? themeTokens.urgent : themeTokens.fg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }
                    }

                    Rectangle {
                      width: parent.width
                      height: Style.space(4)
                      radius: Math.min(themeTokens.radius, 2)
                      color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.12)
                      clip: true

                      Rectangle {
                        id: ramMiniActive
                        height: parent.height
                        width: Math.max(0, Math.min(parent.width, parent.width * (Number(sysCardCol.ramObj.percent || 0) / 100.0)))
                        color: sysCardCol.ramHot ? themeTokens.urgent : themeTokens.accent
                        Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                      }

                      Rectangle {
                        anchors.left: ramMiniActive.right
                        anchors.leftMargin: ramMiniActive.width > 0 ? 1 : 0
                        height: parent.height
                        width: Math.max(0, Math.min(parent.width - ramMiniActive.width - 1, parent.width * (Number(sysCardCol.ramObj.cachedPercent || 0) / 100.0)))
                        color: Qt.rgba(themeTokens.secondaryAccent.r, themeTokens.secondaryAccent.g, themeTokens.secondaryAccent.b, 0.5)
                        Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                      }
                    }
                  }
                }

                // DISK micro-tile (matching RAM bar layout, shown when GPU tile is absent)
                Rectangle {
                  visible: !sysCardCol.gpuObj.available
                  width: parent.tileW
                  height: Style.space(34)
                  radius: Math.min(themeTokens.radius, Style.space(4))
                  color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.04)
                  border.width: 1
                  border.color: themeTokens.cardBorder

                  Column {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(7)
                    anchors.rightMargin: Style.space(7)
                    anchors.topMargin: Style.space(4)
                    anchors.bottomMargin: Style.space(5)
                    spacing: Style.space(4)

                    RowLayout {
                      width: parent.width
                      spacing: Style.space(3)
                      Text {
                        textFormat: Text.PlainText
                        text: "DISK"
                        color: themeTokens.dimFg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.Bold
                        Layout.fillWidth: true
                      }
                      Text {
                        textFormat: Text.PlainText
                        text: Number(sysCardCol.diskObj.totalGb || 0) > 0
                          ? (Math.round(Number(sysCardCol.diskObj.usedGb || 0)) + "/" + Math.round(Number(sysCardCol.diskObj.totalGb)) + "G")
                          : "—"
                        color: sysCardCol.diskHot ? themeTokens.urgent : themeTokens.fg
                        font.family: themeTokens.fontFamily
                        font.pixelSize: Style.font.caption - 1
                        font.weight: Font.DemiBold
                      }
                    }

                    Rectangle {
                      width: parent.width
                      height: Style.space(4)
                      radius: Math.min(themeTokens.radius, 2)
                      color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.12)
                      clip: true

                      Rectangle {
                        height: parent.height
                        width: Math.max(0, Math.min(parent.width, parent.width * (Number(sysCardCol.diskObj.percent || 0) / 100.0)))
                        color: sysCardCol.diskHot ? themeTokens.urgent : themeTokens.secondaryAccent
                        Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                      }
                    }
                  }
                }
              }
            }
          }

          // --- ROW 3: Display Card (Full-width clickable header!) ---
          BentoCard {
            id: displayBentoCard
            visible: root.isSectionEnabled("display")
            y: mainColumn.sectionY("display")
            theme: themeTokens
            width: parent.width
            implicitHeight: displayCardCol.implicitHeight + Style.space(16)
            padding: Style.space(8)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            Column {
              id: displayCardCol
              width: parent.width
              spacing: Style.space(6)

              CardHeader {
                theme: themeTokens
                title: root.tr("display.header")
                summary: root.displayCardSummary
                onClicked: root.navigateTo("display")
              }

              Row {
                width: parent.width - Style.space(4)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(10)

                IconBadge {
                  id: sunBadge
                  theme: themeTokens
                  anchors.verticalCenter: parent.verticalCenter
                  size: Style.space(28)
                  iconText: "󰃟"
                  active: root.brightnessPercent >= 50
                  onClicked: root.setBrightness(root.brightnessPercent >= 75 ? 35 : 100)
                }

                ControlSlider {
                  id: brightnessSlider
                  bar: root.bar
                  width: parent.width - sunBadge.width - parent.spacing
                  anchors.verticalCenter: parent.verticalCenter
                  minimum: 1
                  maximum: 100
                  step: 5
                  integer: true
                  value: root.brightnessPercent
                  onMoved: function(v) { root.setBrightness(v) }
                }
              }
            }
          }

          // --- ROW 4: Sound Card (Full-width clickable header!) ---
          BentoCard {
            id: soundBentoCard
            visible: root.isSectionEnabled("sound")
            y: mainColumn.sectionY("sound")
            theme: themeTokens
            width: parent.width
            implicitHeight: soundCardCol.implicitHeight + Style.space(16)
            padding: Style.space(8)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            Column {
              id: soundCardCol
              width: parent.width
              spacing: Style.space(6)

              CardHeader {
                theme: themeTokens
                title: root.tr("sound.header")
                summary: root.activeSinkLabel + " · "
                  + (root.outputMuted ? root.tr("common.off") : Math.round((volumeSlider.dragging ? volumeSlider.liveValue : root.outputVolume) * 100) + "%")
                onClicked: root.navigateTo("audio")
              }

              Row {
                width: parent.width - Style.space(4)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Style.space(10)
                readonly property bool showMicBtn: !!root.source

                IconBadge {
                  id: volBadge
                  theme: themeTokens
                  anchors.verticalCenter: parent.verticalCenter
                  size: Style.space(28)
                  iconText: root.outputIcon(volumeSlider.dragging ? volumeSlider.liveValue : root.outputVolume)
                  active: !root.outputMuted && root.outputVolume > 0
                  onClicked: root.toggleOutputMute()
                }

                ControlSlider {
                  id: volumeSlider
                  bar: root.bar
                  width: parent.width - volBadge.width - parent.spacing - (parent.showMicBtn ? (micMuteBadge.width + parent.spacing) : 0)
                  anchors.verticalCenter: parent.verticalCenter
                  minimum: 0
                  maximum: 1
                  step: 0.05
                  value: root.outputVolume
                  onMoved: function(v) { root.setOutputVolume(v) }
                  onRightClicked: root.toggleOutputMute()
                }

                IconBadge {
                  id: micMuteBadge
                  visible: parent.showMicBtn
                  theme: themeTokens
                  anchors.verticalCenter: parent.verticalCenter
                  size: Style.space(28)
                  iconText: root.inputMuted ? "󰍭" : "󰍬"
                  active: !root.inputMuted
                  urgent: root.inputMuted
                  onClicked: root.toggleInputMute()
                }
              }
            }
          }

          // --- ROW 5: Now Playing (Auto-collapses when idle, live seek bar when playing) ---
          BentoCard {
            id: mediaBentoCard
            visible: root.isSectionEnabled("media") && root.hasMedia
            y: mainColumn.sectionY("media")
            theme: themeTokens
            width: parent.width
            implicitHeight: Style.space(root.mediaLength > 0 ? 72 : 66)
            height: implicitHeight
            padding: Style.space(10)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            Item {
              anchors.fill: parent
              clip: true

              Row {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: parent.height - (root.mediaLength > 0 ? Style.space(8) : 0)
                spacing: Style.space(10)

                Rectangle {
                  id: artBox
                  width: Math.min(Style.space(42), parent.height)
                  height: width
                  anchors.verticalCenter: parent.verticalCenter
                  radius: Math.min(themeTokens.radius, height / 2)
                  color: root.mediaPlaying ? themeTokens.cardActiveFill : themeTokens.badgeOffFill
                  border.width: 1
                  border.color: themeTokens.cardBorder
                  clip: true

                  Image {
                    id: albumArtImg
                    anchors.fill: parent
                    visible: root.mediaArtUrl !== "" && status === Image.Ready
                    source: root.mediaArtUrl
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: !albumArtImg.visible
                    textFormat: Text.PlainText
                    text: root.mediaPlaying ? "󰎈" : "󰎆"
                    color: root.mediaPlaying ? themeTokens.accent : themeTokens.dimFg
                    font.family: themeTokens.fontFamily
                    font.pixelSize: Style.font.heading
                  }

                  MouseArea {
                    anchors.fill: parent
                    cursorShape: root.mprisPlayers.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.cycleMediaPlayer()
                  }
                }

                Column {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(0, parent.width - artBox.width - mediaControlsRow.width - parent.spacing * 2)
                  spacing: Style.space(2)
                  clip: true

                  Text {
                    width: parent.width
                    text: root.mediaTitle
                    textFormat: Text.PlainText
                    color: themeTokens.fg
                    font.family: themeTokens.uiFontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }

                  Text {
                    width: parent.width
                    text: root.mediaArtist + (root.mprisPlayers.length > 1 ? " (" + (root.selectedPlayerIndex + 1) + "/" + root.mprisPlayers.length + ")" : "")
                    textFormat: Text.PlainText
                    color: themeTokens.dimFg
                    font.family: themeTokens.uiFontFamily
                    font.pixelSize: Style.font.caption
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }
                }

                Row {
                  id: mediaControlsRow
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(4)

                  IconBadge {
                    theme: themeTokens
                    anchors.verticalCenter: parent.verticalCenter
                    size: Style.space(30)
                    iconText: "󰒮"
                    active: false
                    opacity: root.activePlayer && root.activePlayer.canGoPrevious ? 1.0 : 0.35
                    interactive: !!(root.activePlayer && root.activePlayer.canGoPrevious)
                    onClicked: if (root.activePlayer) root.activePlayer.previous()
                  }

                  IconBadge {
                    theme: themeTokens
                    anchors.verticalCenter: parent.verticalCenter
                    size: Style.space(30)
                    iconText: root.mediaPlaying ? "󰏤" : "󰐊"
                    active: root.hasMedia
                    opacity: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause) ? 1.0 : 0.35
                    interactive: !!(root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause))
                    onClicked: if (root.activePlayer) root.activePlayer.togglePlaying()
                  }

                  IconBadge {
                    theme: themeTokens
                    anchors.verticalCenter: parent.verticalCenter
                    size: Style.space(30)
                    iconText: "󰒭"
                    active: false
                    opacity: root.activePlayer && root.activePlayer.canGoNext ? 1.0 : 0.35
                    interactive: !!(root.activePlayer && root.activePlayer.canGoNext)
                    onClicked: if (root.activePlayer) root.activePlayer.next()
                  }
                }
              }

              // Live seekable progress hairline along the bottom edge
              Rectangle {
                visible: root.mediaLength > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: mediaSeekMouse.containsMouse && root.mediaSeekable ? Style.space(5) : Style.space(3)
                radius: Math.min(themeTokens.radius, height / 2)
                color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.14)
                clip: true

                Behavior on height { NumberAnimation { duration: Style.duration(100) } }

                Rectangle {
                  height: parent.height
                  width: parent.width * root.mediaProgress
                  color: themeTokens.accent
                  Behavior on width { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                }

                MouseArea {
                  id: mediaSeekMouse
                  anchors.fill: parent
                  anchors.topMargin: -Style.space(4)
                  anchors.bottomMargin: -Style.space(4)
                  enabled: root.mediaSeekable
                  hoverEnabled: enabled
                  cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: function(mouse) {
                    root.seekMediaToRatio(mouse.x / Math.max(1, width))
                  }
                }
              }
            }
          }

          // --- ROW 6: Quick Actions Footer Strip ---
          Row {
            id: footerActionsRow
            visible: root.isSectionEnabled("actions") && root.visibleQuickActions.length > 0
            y: mainColumn.sectionY("actions")
            width: parent.width
            height: Style.space(48)
            spacing: Style.space(8)
            readonly property int actionCount: Math.max(1, root.visibleQuickActions.length)
            readonly property real actionW: Math.floor((width - spacing * (actionCount - 1)) / actionCount)
            Behavior on y { enabled: mainColumn.layoutAnimReady; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

            Repeater {
              model: root.visibleQuickActions
              delegate: BentoCard {
                required property var modelData
                theme: themeTokens
                width: footerActionsRow.actionW
                height: Style.space(48)
                clickable: true
                onClicked: {
                  root.close()
                  Quickshell.execDetached(modelData.cmd)
                }

                Column {
                  anchors.centerIn: parent
                  width: parent.width - Style.space(8)
                  spacing: Style.space(3)

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.PlainText
                    text: modelData.icon
                    color: themeTokens.fg
                    font.family: themeTokens.fontFamily
                    font.pixelSize: Style.font.title
                  }

                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: modelData.label
                    color: themeTokens.dimFg
                    font.family: themeTokens.uiFontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }
            }
          }

          // --- Subtle macOS-style "Edit Controls" Footer Trigger ---
          Item {
            id: editControlsStrip
            y: mainColumn.sectionsTotalHeight + (mainColumn.sectionsTotalHeight > 0 ? Style.space(6) : 0)
            width: parent.width
            implicitHeight: Style.space(22)
            height: implicitHeight

            Rectangle {
              anchors.centerIn: parent
              width: editRow.implicitWidth + Style.space(16)
              height: parent.height
              radius: Math.min(themeTokens.radius, height / 2)
              color: editCtrlMouse.containsMouse ? themeTokens.cardHoverFill : "transparent"
              border.width: editCtrlMouse.containsMouse ? 1 : 0
              border.color: themeTokens.cardBorder
              Behavior on color { ColorAnimation { duration: Style.duration(110) } }

              Row {
                id: editRow
                anchors.centerIn: parent
                spacing: Style.space(5)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "󰒓"
                  color: editCtrlMouse.containsMouse ? themeTokens.fg : themeTokens.subtleFg
                  font.family: themeTokens.fontFamily
                  font.pixelSize: Style.font.caption
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.tr("custom.editControls")
                  color: editCtrlMouse.containsMouse ? themeTokens.fg : themeTokens.subtleFg
                  font.family: themeTokens.uiFontFamily
                  font.pixelSize: Style.font.caption
                  font.weight: Font.Medium
                }
              }

              MouseArea {
                id: editCtrlMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.navigateTo("customize")
              }
            }
          }
        }

        // =====================================================================
        // SUB-PAGE DRILL-DOWN VIEWS
        // =====================================================================
        Column {
          id: subPageColumn
          readonly property var host: root
          visible: root.currentPage !== "main"
          width: parent.width
          spacing: Style.space(10)

          SubPageHeader {
            theme: themeTokens
            backLabel: root.tr("common.back")
            title: root.currentPage === "wifi" ? root.tr("net.wifiNetwork") :
                   (root.currentPage === "wifi-detail" ? (root.wifiDetailSsid || root.tr("net.wifiNetwork")) :
                   (root.currentPage === "bluetooth" ? root.tr("bt.title") :
                   (root.currentPage === "localsend" ? root.tr("ls.title") :
                   (root.currentPage === "audio" ? root.tr("sound.title") :
                   (root.currentPage === "display-hdr" ? root.tr("display.hdrTitle") :
                   (root.currentPage === "customize" ? root.tr("custom.title") :
                   (root.currentPage === "system" ? root.tr("sys.title") : root.tr("display.title"))))))))
            toggleState: root.currentPage === "wifi"
              ? ({ key: "wifi", checked: root.wifiEnabled })
              : (root.currentPage === "bluetooth"
                ? ({ key: "bluetooth", checked: root.btEnabled })
                : (root.currentPage === "localsend"
                  ? ({ key: "localsend", checked: root.lsRunning })
                  : null))
            actionText: root.currentPage === "system" ? root.tr("sys.openBtop")
              : (root.currentPage === "customize" ? (root.customizeResetArmed ? root.tr("custom.confirmReset") : root.tr("custom.reset")) : "")
            actionActive: root.currentPage === "customize" && root.customizeResetArmed
            onBackClicked: root.navigateBack()
            onToggled: {
              if (root.currentPage === "wifi") root.toggleWifi()
              else if (root.currentPage === "bluetooth") root.toggleBluetooth()
              else if (root.currentPage === "localsend") root.toggleLocalSend()
            }
            onActionClicked: {
              if (root.currentPage === "system") root.openBtop()
              else if (root.currentPage === "customize") root.handleCustomizeResetClick()
            }
          }

          PanelSeparator { foreground: themeTokens.fg }

          // Lazy-loaded sub-pages keep main open instant and memory lean.
          // Wrapping them in subPageBody preserves height during subpage switches
          // and lets subpage-to-subpage transitions slide smoothly below the header.
          Item {
            id: subPageBody
            width: parent.width
            property real lastMeasuredHeight: Style.space(320)
            readonly property real activeLoaderHeight: {
              if (wifiPageLoader.active && wifiPageLoader.item) return wifiPageLoader.item.implicitHeight
              if (wifiDetailPageLoader.active && wifiDetailPageLoader.item) return wifiDetailPageLoader.item.implicitHeight
              if (bluetoothPageLoader.active && bluetoothPageLoader.item) return bluetoothPageLoader.item.implicitHeight
              if (audioPageLoader.active && audioPageLoader.item) return audioPageLoader.item.implicitHeight
              if (displayPageLoader.active && displayPageLoader.item) return displayPageLoader.item.implicitHeight
              if (displayHdrPageLoader.active && displayHdrPageLoader.item) return displayHdrPageLoader.item.implicitHeight
              if (localSendPageLoader.active && localSendPageLoader.item) return localSendPageLoader.item.implicitHeight
              if (systemPageLoader.active && systemPageLoader.item) return systemPageLoader.item.implicitHeight
              if (customizePageLoader.active && customizePageLoader.item) return customizePageLoader.item.implicitHeight
              return 0
            }
            onActiveLoaderHeightChanged: {
              if (activeLoaderHeight > 0) lastMeasuredHeight = activeLoaderHeight
            }
            implicitHeight: activeLoaderHeight > 0 ? activeLoaderHeight : lastMeasuredHeight
            height: implicitHeight

            Loader {
              id: wifiPageLoader
              active: root.currentPage === "wifi"
              visible: active
              width: parent.width
              sourceComponent: Component {
                NetworkPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: wifiDetailPageLoader
              active: root.currentPage === "wifi-detail"
              visible: active
              width: parent.width
              sourceComponent: Component {
                WifiDetailPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: bluetoothPageLoader
              active: root.currentPage === "bluetooth"
              visible: active
              width: parent.width
              sourceComponent: Component {
                BluetoothPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: audioPageLoader
              active: root.currentPage === "audio"
              visible: active
              width: parent.width
              sourceComponent: Component {
                AudioPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: displayPageLoader
              active: root.currentPage === "display"
              visible: active
              width: parent.width
              sourceComponent: Component {
                DisplayPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: displayHdrPageLoader
              active: root.currentPage === "display-hdr"
              visible: active
              width: parent.width
              sourceComponent: Component {
                DisplayHdrPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: localSendPageLoader
              active: root.currentPage === "localsend"
              visible: active
              width: parent.width
              sourceComponent: Component {
                LocalSendPage {
                  root: subPageColumn.host
                  theme: themeTokens
                  transfersModel: lsTransfersModel
                }
              }
            }

            Loader {
              id: systemPageLoader
              active: root.currentPage === "system"
              visible: active
              width: parent.width
              sourceComponent: Component {
                SystemPage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }

            Loader {
              id: customizePageLoader
              active: root.currentPage === "customize"
              visible: active
              width: parent.width
              sourceComponent: Component {
                CustomizePage {
                  root: subPageColumn.host
                  theme: themeTokens
                }
              }
            }
          }
        }
      }
    }
  }

  // =========================================================================
  // FLOATING LIVE TRANSFER PROGRESS TOAST (zero-flicker native PanelWindow)
  // =========================================================================
  PanelWindow {
    id: lsProgressOverlay
    visible: root.lsPrimaryToast !== null
    color: "transparent"
    anchors {
      top: true
      right: true
    }
    margins {
      top: Style.space(10) + root.lsNotifOffsetPx
      right: Style.space(12)
      Behavior on top {
        NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
    }
    implicitWidth: Style.space(380)
    implicitHeight: lsToastCard.implicitHeight
    WlrLayershell.namespace: "omarchy-localsend-progress"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Normal

    Rectangle {
      id: lsToastCard
      readonly property var tx: root.lsPrimaryToast || ({})
      readonly property string txId: String(tx.id || "")
      readonly property string txDir: String(tx.direction || "receive")
      readonly property string txPeer: String(tx.peerAlias || "Device")
      readonly property string txFile: String(tx.fileName || "")
      readonly property int txFilesTotal: Number(tx.filesTotal || 1)
      readonly property real txBytes: Number(tx.bytesTransferred || 0)
      readonly property real txTotal: Number(tx.totalBytes || 0)
      readonly property real txPct: Number(tx.percent || 0)
      readonly property string txStatus: String(tx.status || "transferring")

      width: lsProgressOverlay.implicitWidth
      implicitHeight: lsToastInner.implicitHeight + Style.space(28) + lsToastFooter.height
      radius: themeTokens.radius
      color: Commons.Color.notifications ? Commons.Color.notifications.background : themeTokens.bg
      border.width: 2
      border.color: themeTokens.accent
      clip: true

      Column {
        id: lsToastInner
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Style.space(14)
        spacing: Style.space(10)

        Row {
          width: parent.width
          spacing: Style.space(12)

          Item {
            width: Style.space(28)
            height: Style.space(28)
            anchors.verticalCenter: parent.verticalCenter

            Image {
              id: toastLogoImg
              anchors.fill: parent
              source: Qt.resolvedUrl("localsend-symbolic.svg")
              sourceSize: Qt.size(56, 56)
              smooth: true
              visible: false
              layer.enabled: true
            }

            Rectangle {
              anchors.fill: parent
              color: themeTokens.fg
              layer.enabled: true
              layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: toastLogoImg
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
              }
            }
          }

          Column {
            width: parent.width - Style.space(40)
            spacing: Style.space(7)

            Item {
              width: parent.width
              height: Style.space(20)

              Text {
                anchors.left: parent.left
                anchors.right: toastRightMeta.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.tr(lsToastCard.txDir === "send" ? "ls.sending" : "ls.receiving", lsToastCard.txPeer)
                color: themeTokens.fg
                font.family: themeTokens.uiFontFamily
                font.pixelSize: Style.font.body
                font.weight: Font.DemiBold
                elide: Text.ElideRight
              }

              Row {
                id: toastRightMeta
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: lsToastCard.txStatus === "waiting" ? "…" : (Math.round(lsToastCard.txPct) + "%")
                  color: themeTokens.accent
                  font.family: themeTokens.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.weight: Font.Bold
                }

                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: "×"
                  color: toastCloseMouse.containsMouse ? themeTokens.fg : themeTokens.dimFg
                  font.family: themeTokens.uiFontFamily
                  font.pixelSize: Style.font.heading

                  MouseArea {
                    id: toastCloseMouse
                    anchors.fill: parent
                    anchors.margins: -Style.space(4)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.hideLsToast(lsToastCard.txId)
                  }
                }
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(6)
              radius: Math.min(themeTokens.radius, height / 2)
              color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.15)
              clip: true

              Rectangle {
                height: parent.height
                width: lsToastCard.txStatus === "waiting"
                  ? parent.width * 0.25
                  : Math.max(height, parent.width * Math.max(0, Math.min(1, lsToastCard.txPct / 100.0)))
                radius: Math.min(themeTokens.radius, height / 2)
                color: themeTokens.accent

                Behavior on width {
                  NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                }
              }
            }

            Item {
              width: parent.width
              height: Style.space(16)

              Text {
                anchors.left: parent.left
                anchors.right: toastBytesLbl.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: lsToastCard.txFilesTotal > 1 ? (lsToastCard.txFilesTotal + " files") : lsToastCard.txFile
                color: themeTokens.dimFg
                font.family: themeTokens.uiFontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideMiddle
              }

              Text {
                id: toastBytesLbl
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: lsToastCard.txStatus === "waiting"
                  ? root.tr("ls.waiting")
                  : (root.lsFormatBytes(lsToastCard.txBytes) + " / " + root.lsFormatBytes(lsToastCard.txTotal))
                color: themeTokens.dimFg
                font.family: themeTokens.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }

      Rectangle {
        id: lsToastFooter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 2
        anchors.rightMargin: 2
        anchors.bottomMargin: 2
        height: Style.space(34)
        color: toastHideMouse.containsMouse ? themeTokens.cardHoverFill : "transparent"

        Rectangle {
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: 1
          color: Qt.rgba(themeTokens.fg.r, themeTokens.fg.g, themeTokens.fg.b, 0.14)
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Hide"
          color: themeTokens.fg
          font.family: themeTokens.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        MouseArea {
          id: toastHideMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.hideLsToast(lsToastCard.txId)
        }
      }
    }
  }
}
