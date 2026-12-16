.pragma library

function parseKeyValue(raw) {
  var out = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var tab = line.indexOf("\t")
    if (tab <= 0) continue
    var key = line.slice(0, tab).trim()
    var val = line.slice(tab + 1).trim()
    if (key) out[key] = val
  }
  return out
}

// =============================================================================
// DISPLAY / MONITOR HELPERS (aligned with Omarchy's official monitor panel)
// =============================================================================

function clampBrightness(v) {
  var n = Math.round(Number(v))
  if (!isFinite(n)) return 1
  return Math.max(1, Math.min(100, n))
}

function normalizeScale(scale) {
  var n = parseFloat(String(scale || ""))
  if (!isFinite(n) || n <= 0) return String(scale || "1")
  return String(Math.round(n * 100) / 100)
}

function gcd(a, b) {
  while (b) {
    var r = a % b
    a = b
    b = r
  }
  return a
}

function cleanScale(scale, width, height) {
  var requested = Number(scale)
  var w = Number(width)
  var h = Number(height)
  if (!isFinite(requested) || !isFinite(w) || !isFinite(h) || requested <= 0 || w <= 0 || h <= 0) return ""
  var divisor = gcd(Math.round(w * 120), Math.round(h * 120))
  var units = Math.round(requested * 120)
  if (units > divisor) units = divisor
  while (divisor % units !== 0) units++
  return normalizeScale(units / 120)
}

// Enumerate every exact Hyprland clean scale (k/120 where k divides gcd(w*120, h*120))
// in [1.0, 3.0] so stepping or picking presets always lands on exact whole logical pixels.
function enumerateCleanScales(width, height, minScale, maxScale) {
  var w = Number(width)
  var h = Number(height)
  var lo = Number(minScale || 1.0)
  var hi = Number(maxScale || 3.0)
  if (!(w > 0 && h > 0)) return ["1", "1.25", "1.5", "1.6", "2"]
  var divisor = gcd(Math.round(w * 120), Math.round(h * 120))
  var minK = Math.max(120, Math.ceil(lo * 120))
  var maxK = Math.min(divisor, Math.floor(hi * 120))
  var out = []
  var seen = {}
  for (var k = minK; k <= maxK; k++) {
    if (divisor % k !== 0) continue
    var s = k / 120.0
    // Skip bizarre ultra-fine fractions (e.g. 1.0417) unless clean decimal or 1/8, 1/6, 1/5, 1/4, 1/3
    var r2 = Math.round(s * 1000) / 1000
    var norm = normalizeScale(s)
    var err = Math.abs(s - Number(norm))
    if (err > 0.006 && Math.abs(s - 1.875) > 0.001) continue
    var label = Math.abs(s - 1.875) < 0.001 ? "1.875" : norm
    if (!seen[label]) {
      seen[label] = true
      out.push(label)
    }
  }
  if (out.indexOf("1") < 0) out.unshift("1")
  return out
}

function pixelDensity(width, height, physicalWidth, physicalHeight) {
  var w = Number(width)
  var h = Number(height)
  var pw = Number(physicalWidth)
  var ph = Number(physicalHeight)
  if (!(w > 0 && h > 0 && pw > 0 && ph > 0)) return 0
  var across = w / (pw / 25.4)
  var down = h / (ph / 25.4)
  if (Math.abs(across - down) / Math.max(across, down) > 0.1) return 0
  var ppi = Math.round((across + down) / 2)
  return (ppi >= 50 && ppi <= 600) ? ppi : 0
}

function diagonalInches(physicalWidth, physicalHeight) {
  var pw = Number(physicalWidth)
  var ph = Number(physicalHeight)
  if (!(pw > 0 && ph > 0)) return 0
  var diag = Math.sqrt(pw * pw + ph * ph) / 25.4
  if (diag < 8 || diag > 90) return 0
  return Math.round(diag * 10) / 10
}

function logicalResolution(width, height, scale, transform) {
  var s = Number(scale) || 1
  var w = Math.round(Number(width) / s)
  var h = Math.round(Number(height) / s)
  if (Number(transform || 0) % 2 === 1) {
    var tmp = w; w = h; h = tmp
  }
  return { w: w, h: h, label: w + "×" + h }
}

function recommendDisplaySettings(width, height, physicalWidth, physicalHeight, builtIn, cleanList) {
  var ppi = pixelDensity(width, height, physicalWidth, physicalHeight)
  var diag = diagonalInches(physicalWidth, physicalHeight)
  var candidates = (cleanList && cleanList.length > 0) ? cleanList : enumerateCleanScales(width, height, 1.0, 3.0)

  // Ergonomic target effective PPI: ~108 PPI for desktop monitors (~60-70cm),
  // ~128 PPI for built-in laptop panels (~45-55cm).
  var targetEffPpi = builtIn ? 128 : 108
  var recScale = "1"
  var hasEdid = ppi > 0

  if (hasEdid) {
    var bestScore = Infinity
    var niceScales = { "1": 1, "1.25": 1, "1.5": 1, "1.6": 1, "2": 1, "2.5": 1, "3": 1 }
    for (var i = 0; i < candidates.length; i++) {
      var s = Number(candidates[i])
      if (!(s >= 1)) continue
      var eff = ppi / s
      var dist = Math.abs(eff - targetEffPpi)
      // Gentle tie-breaker favoring clean ergonomic UI ratios (1, 1.25, 1.5, 2)
      var bonus = niceScales[candidates[i]] ? -4.0 : 0
      if (candidates[i] === "1.5" || candidates[i] === "2" || candidates[i] === "1") bonus -= 2.5
      var score = dist + bonus
      if (score < bestScore) {
        bestScore = score
        recScale = candidates[i]
      }
    }
  } else {
    // Fallback without EDID physical dimensions: infer from native resolution
    var h = Number(height)
    if (h >= 2880) recScale = cleanScale(2.0, width, height) || "2"
    else if (h >= 2160) recScale = cleanScale(1.5, width, height) || "1.5"
    else if (h >= 1600 && builtIn) recScale = cleanScale(1.5, width, height) || "1.5"
    else recScale = "1"
  }

  var recEffPpi = hasEdid ? Math.round(ppi / (Number(recScale) || 1)) : (builtIn ? 120 : 108)
  // Recommended Omarchy base text size (9-20px; 12px=9pt term/1.0x GTK, 13px=10pt/1.09x GTK, 14px=11pt/1.18x GTK)
  var recTextPx = 12
  if (recEffPpi >= 126) recTextPx = 14
  else if (recEffPpi >= 104) recTextPx = 13
  else recTextPx = 12

  var recLogical = logicalResolution(width, height, recScale, 0)
  return {
    hasEdid: hasEdid,
    nativePpi: ppi,
    diagonal: diag,
    recommendedScale: recScale,
    recommendedEffPpi: recEffPpi,
    recommendedTextPx: recTextPx,
    recommendedLogical: recLogical.label
  }
}

// Choose up to 5 crisp, monitor-appropriate scale presets (always including 1x,
// the recommended scale, and clean ergonomic steps like 1.25x, 1.5x, 1.6x, 2x).
function smartScalePresets(width, height, recScale, currentScale) {
  var preferred = ["1", "1.25", "1.5", "1.6", "2", "2.5", "3"]
  var byEff = {}
  for (var i = 0; i < preferred.length; i++) {
    var req = Number(preferred[i])
    var eff = cleanScale(req, width, height)
    if (!eff) continue
    var dist = Math.abs(req - Number(eff))
    if (!byEff[eff] || dist < byEff[eff].dist) {
      byEff[eff] = { value: eff, dist: dist, num: Number(eff) }
    }
  }
  if (recScale) {
    var re = cleanScale(recScale, width, height) || String(recScale)
    if (!byEff[re]) byEff[re] = { value: re, dist: 0, num: Number(re) }
  }
  var all = Object.keys(byEff).map(function(k) { return byEff[k] })
    .sort(function(a, b) { return a.num - b.num })

  // Keep the 5 most useful presets around the monitor's sweet spot (avoid 3x clutter on 4K/1440p)
  var maxShow = Number(height) >= 2880 ? 3.0 : (Number(height) >= 2160 ? 2.0 : (Number(height) >= 1440 ? 2.0 : 1.6))
  var filtered = all.filter(function(item) {
    return item.num <= maxShow + 0.01 || item.value === recScale || item.value === normalizeScale(currentScale)
  })
  if (filtered.length > 5) {
    // Prefer keeping 1, 1.25, 1.5, 1.6, 2 and recScale
    var keep = []
    var must = {}
    must["1"] = true
    if (recScale) must[recScale] = true
    for (var j = 0; j < filtered.length; j++) {
      if (keep.length < 5) keep.push(filtered[j])
    }
    filtered = keep
  }
  return filtered.map(function(item) { return item.value })
}

function stepCleanScale(cleanList, currentScale, delta) {
  var list = (cleanList && cleanList.length > 0) ? cleanList : ["1", "1.25", "1.5", "1.6", "2"]
  var cur = Number(currentScale) || 1
  var bestIdx = 0
  var bestDiff = Infinity
  for (var i = 0; i < list.length; i++) {
    var d = Math.abs(Number(list[i]) - cur)
    if (d < bestDiff) { bestDiff = d; bestIdx = i }
  }
  var nextIdx = Math.max(0, Math.min(list.length - 1, bestIdx + delta))
  return String(list[nextIdx])
}

function textSizeLockstepInfo(px) {
  var s = Math.max(9, Math.min(20, Math.round(Number(px) || 12)))
  var termPt = Math.round(s * 9.0 / 12.0)
  // Mirrors omarchy-display-text-size quantization against 11pt GTK font
  var gtkFactor = Math.round(11.0 * s / 12.0) / 11.0
  return {
    px: s,
    termPt: termPt,
    gtkFactor: gtkFactor.toFixed(2)
  }
}

function availableScales(presets, width, height) {
  if (!Array.isArray(presets) || Number(width) <= 0 || Number(height) <= 0) return presets || []
  var byEffective = {}
  for (var i = 0; i < presets.length; i++) {
    var req = Number(presets[i])
    var eff = Number(cleanScale(req, width, height))
    if (!isFinite(req) || !isFinite(eff)) continue
    var key = normalizeScale(eff)
    var existing = byEffective[key]
    if (!existing || Math.abs(req - eff) < existing.distance) {
      byEffective[key] = { value: String(presets[i]), index: i, distance: Math.abs(req - eff) }
    }
  }
  return Object.keys(byEffective)
    .map(function(k) { return byEffective[k] })
    .sort(function(a, b) { return a.index - b.index })
    .map(function(c) { return c.value })
}

function matchingScaleIndex(scales, currentScale, width, height) {
  var current = Number(currentScale)
  if (!Array.isArray(scales) || !isFinite(current)) return -1
  var bestIdx = -1
  var bestDist = Infinity
  var normCur = normalizeScale(current)
  for (var i = 0; i < scales.length; i++) {
    if (cleanScale(scales[i], width, height) !== normCur) continue
    var d = Math.abs(Number(scales[i]) - current)
    if (d < bestDist) {
      bestIdx = i
      bestDist = d
    }
  }
  return bestIdx
}

function resolutionOptions(availableModes, width, height) {
  if (!Array.isArray(availableModes)) return []
  var sizes = {}
  for (var i = 0; i < availableModes.length; i++) {
    var m = /^(\d+)x(\d+)@/.exec(String(availableModes[i]))
    if (!m) continue
    var w = Number(m[1])
    var h = Number(m[2])
    if (w > 0 && h > 0) sizes[w + "x" + h] = { w: w, h: h }
  }
  var all = Object.keys(sizes).map(function(k) { return sizes[k] })
  if (all.length === 0) return []
  all.sort(function(a, b) { return b.w * b.h - a.w * a.h || b.w - a.w })

  var nativeMode = all[0]
  var aspect = nativeMode.w / nativeMode.h
  var options = all.filter(function(sz) {
    return sz.h >= 1080 && Math.abs(sz.w / sz.h - aspect) < 0.01
  }).slice(0, 5).map(function(sz) { return sz.w + "x" + sz.h })

  var cur = Number(width) + "x" + Number(height)
  if (sizes[cur] && options.indexOf(cur) < 0) {
    options.push(cur)
    options.sort(function(a, b) { return sizes[b].w * sizes[b].h - sizes[a].w * sizes[a].h })
  }
  return options.reverse()
}

function resolutionLabel(resolution) {
  var m = /^(\d+)x(\d+)$/.exec(String(resolution || ""))
  if (!m) return String(resolution || "")
  var w = Number(m[1])
  var h = Number(m[2])
  if (h >= 4320) return "8K"
  if (w >= 6000) return "6K"
  if (w >= 5120 && h >= 2880) return "5K"
  if (w >= 5120 && h >= 2160) return "5K2K"
  if (w >= 3840 && h >= 2160) return "4K"
  return h + "p"
}

function refreshOptions(availableModes, width, height) {
  if (!Array.isArray(availableModes)) return []
  var prefix = Number(width) + "x" + Number(height) + "@"
  var rates = {}
  for (var i = 0; i < availableModes.length; i++) {
    var mode = String(availableModes[i])
    if (mode.indexOf(prefix) !== 0) continue
    var rate = parseFloat(mode.slice(prefix.length))
    if (!(rate >= 59.5)) continue
    var whole = Math.round(rate)
    if (!rates[whole] || rate > rates[whole]) rates[whole] = rate
  }
  var wholes = Object.keys(rates).map(Number).sort(function(a, b) { return a - b })
  if (wholes.length === 0) return []
  return wholes.map(function(whole) {
    return {
      whole: whole,
      label: whole + " Hz",
      rate: String(Number(rates[whole].toFixed(2)))
    }
  })
}

function rotationDegrees(transform) {
  var t = Number(transform) || 0
  if (t >= 0 && t < 4) return t * 90
  return 0
}

function displayTitle(display, builtInFallback) {
  if (!display) return String(builtInFallback || "Display")
  if (/^(eDP|LVDS|DSI)-/.test(String(display.name || ""))) {
    return String(builtInFallback || "Built-in Display")
  }
  var model = String(display.model || "").trim()
  if (model) return model
  var make = String(display.make || "").trim()
  if (make) return make
  return String(display.name || builtInFallback || "Display")
}

function buildMonitorSegments(displays, scalePresets, builtInFallback) {
  var list = []
  var arr = displays || []
  for (var i = 0; i < arr.length; i++) {
    var d = arr[i]
    if (!d || !d.name || !d.enabled || !(Number(d.width) > 0)) continue
    var w = Number(d.width)
    var h = Number(d.height)
    var builtIn = /^(eDP|LVDS|DSI)-/.test(String(d.name))
    var cleanScales = enumerateCleanScales(w, h, 1.0, 3.0)
    var rec = recommendDisplaySettings(w, h, d.physicalWidth, d.physicalHeight, builtIn, cleanScales)
    var curScale = normalizeScale(d.scale)
    var scales = smartScalePresets(w, h, rec.recommendedScale, curScale)
    var resolutions = resolutionOptions(d.availableModes, w, h)
    var refreshes = refreshOptions(d.availableModes, w, h)
    var rate = Math.round(Number(d.refreshRate) || 0)
    var curRes = w + "x" + h
    var bRaw = d.brightness
    var hasBrightness = bRaw !== undefined && bRaw !== null && bRaw !== "unavailable" && isFinite(Number(bRaw)) && Number(bRaw) >= 0
    var logRes = logicalResolution(w, h, curScale, d.transform)
    var effPpi = rec.nativePpi > 0 ? Math.round(rec.nativePpi / (Number(curScale) || 1)) : 0
    list.push({
      name: String(d.name),
      title: displayTitle(d, builtInFallback),
      builtIn: builtIn,
      focused: !!d.focused,
      width: w,
      height: h,
      physicalWidth: Number(d.physicalWidth) || 0,
      physicalHeight: Number(d.physicalHeight) || 0,
      diagonal: rec.diagonal,
      nativePpi: rec.nativePpi,
      effectivePpi: effPpi,
      hasEdid: rec.hasEdid,
      logicalLabel: logRes.label,
      logicalWidth: logRes.w,
      logicalHeight: logRes.h,
      currentRes: curRes,
      shortRes: resolutionLabel(curRes),
      refreshRate: Number(d.refreshRate) || 0,
      refreshWhole: rate,
      scale: curScale,
      scales: scales,
      cleanScales: cleanScales,
      scaleIndex: matchingScaleIndex(scales, d.scale, w, h),
      recommendedScale: rec.recommendedScale,
      recommendedLogical: rec.recommendedLogical,
      recommendedEffPpi: rec.recommendedEffPpi,
      recommendedTextPx: rec.recommendedTextPx,
      resolutions: resolutions,
      refreshes: refreshes,
      transform: Number(d.transform) || 0,
      rotation: rotationDegrees(d.transform),
      brightnessAvailable: hasBrightness,
      brightness: hasBrightness ? clampBrightness(bRaw) : -1
    })
  }
  return list
}

function parseMonitorState(raw) {
  var lines = String(raw || "").split("\n")
  var bStr = String(lines[0] || "").trim()
  var brightnessAvailable = bStr !== "unavailable" && bStr !== "" && isFinite(parseInt(bStr, 10))
  var brightnessPercent = brightnessAvailable ? Math.max(0, Math.min(100, parseInt(bStr, 10))) : 100
  var focusedMonitor = String(lines[5] || "").trim()
  var monitorScale = normalizeScale(String(lines[6] || "1").trim())
  var displays = []
  var enabledCount = 0
  try {
    var parsed = JSON.parse(String(lines[7] || "[]").trim() || "[]")
    if (Array.isArray(parsed)) {
      displays = parsed
      for (var i = 0; i < parsed.length; i++) {
        if (parsed[i] && parsed[i].enabled) enabledCount++
      }
    }
  } catch (e) {}

  return {
    brightnessAvailable: brightnessAvailable,
    brightnessPercent: brightnessPercent,
    focusedMonitor: focusedMonitor,
    monitorScale: monitorScale,
    displays: displays,
    enabledDisplayCount: enabledCount
  }
}

// =============================================================================
// POWER PROFILES
// =============================================================================

function parseProfiles(raw) {
  var lines = String(raw || "").split("\n")
  var profiles = []
  var activeProfile = ""
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    var name = String(parts[0] || "").trim()
    if (!name) continue
    profiles.push(name)
    if (String(parts[1] || "").trim() === "1") activeProfile = name
  }
  if (!activeProfile && profiles.length > 0) activeProfile = profiles[0]
  return { profiles: profiles, activeProfile: activeProfile }
}

function profileKey(name) {
  var key = String(name || "").toLowerCase()
  if (key === "power-saver" || key === "balanced" || key === "performance") return key
  return ""
}

function profileIcon(name) {
  var key = String(name || "").toLowerCase()
  if (key === "power-saver") return "󰌪"
  if (key === "balanced") return "󰗑"
  if (key === "performance") return "󰓅"
  return "󰗑"
}

// =============================================================================
// AUDIO / PIPEWIRE HELPERS (aligned with Omarchy's official audio panel)
// =============================================================================

function parseAvailability(raw) {
  var map = {}
  var hasAny = false
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    if (parts.length >= 2 && parts[0]) {
      map[parts[0]] = parts[1] !== "0"
      hasAny = true
    }
  }
  return { map: map, loaded: hasAny }
}

function isAudioSource(node) {
  if (!node || node.isSink || node.isStream) return false
  if (node.audio) return true
  var name = String(node.name || "").toLowerCase()
  return name.indexOf("alsa_input") === 0 || name.indexOf("bluez_input") === 0
}

function isMonitorSource(node) {
  if (!node) return false
  var name = String(node.name || "").toLowerCase()
  return name.slice(-8) === ".monitor"
}

function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  return node.isSink === true
}

function filterAvailableSinks(nodes, availabilityObj, currentSink) {
  var out = []
  var avail = availabilityObj && availabilityObj.loaded ? availabilityObj.map : null
  var curName = currentSink ? String(currentSink.name || "") : ""
  for (var i = 0; i < nodes.length; i++) {
    var n = nodes[i]
    if (!n || !n.isSink || n.isStream) continue
    var name = String(n.name || "")
    if (!name) continue
    if (avail && Object.prototype.hasOwnProperty.call(avail, name) && avail[name] === false && name !== curName) {
      continue
    }
    out.push(n)
  }
  return out
}

function filterAvailableSources(nodes, availabilityObj, currentSource) {
  var out = []
  var avail = availabilityObj && availabilityObj.loaded ? availabilityObj.map : null
  var curName = currentSource ? String(currentSource.name || "") : ""
  for (var i = 0; i < nodes.length; i++) {
    var n = nodes[i]
    if (!n || n.isSink || n.isStream) continue
    var name = String(n.name || "")
    if (!name || name === "quickshell") continue
    if (isMonitorSource(n)) continue
    if (avail) {
      // Only expose real PulseAudio/PipeWire sources (drops internal UCM Split / raw capture helper nodes)
      var listed = Object.prototype.hasOwnProperty.call(avail, name)
      if (!listed && name !== curName) continue
      if (listed && avail[name] === false && name !== curName) continue
    } else if (!isAudioSource(n)) {
      continue
    }
    out.push(n)
  }
  return out
}

function _cleanBaseAudioName(raw) {
  return String(raw || "")
    .replace(/^sof-soundwire\s+/i, "")
    .replace(/^Built-?in Audio\s+/i, "")
    .replace(/\s+Headphones\s*\/\s*Line\s*[0-9\-]+$/i, "")
    .replace(/\s+Input\s+\d+\s*(Mic|Inst\/Line|Line|Inst|XLR)?$/i, "")
    .replace(/\s+Analog Stereo$/i, "")
    .replace(/\s+Digital Stereo\s*\([^)]*\).*$/i, "")
    .replace(/\s+Multichannel$/i, "")
    .replace(/\s+Pro Audio$/i, "")
    .replace(/\s+High Definition Audio Controller.*$/i, "")
    .trim()
}

function isVirtualAudioNode(node) {
  if (!node) return false
  var s = (String(node.name || "") + " " + String(node.description || "")).toLowerCase()
  return s.indexOf("virtual") !== -1
    || s.indexOf("fallback") !== -1
    || s.indexOf("dummy") !== -1
    || s.indexOf("null") !== -1
    || s.indexOf("loopback") !== -1
    || s.indexOf("resolve-") === 0
}

function isUsbInterfaceNode(node) {
  if (!node) return false
  var name = String(node.name || "").toLowerCase()
  var desc = String(node.description || "").toLowerCase()
  if (name.indexOf("alsa_input.usb-") === 0 || name.indexOf("alsa_output.usb-") === 0) {
    if (desc.indexOf("scarlett") !== -1 || desc.indexOf("focusrite") !== -1 || desc.indexOf("clarett") !== -1
      || desc.indexOf("motu") !== -1 || desc.indexOf("audient") !== -1 || desc.indexOf("steinberg") !== -1
      || desc.indexOf("presonus") !== -1 || desc.indexOf("universal audio") !== -1 || desc.indexOf("volt") !== -1
      || desc.indexOf("behringer") !== -1 || desc.indexOf("solid state logic") !== -1 || desc.indexOf("ssl ") !== -1
      || desc.indexOf("rme") !== -1 || desc.indexOf("evo ") !== -1 || desc.indexOf("umc") !== -1
      || name.indexOf("hifi__mic1__") !== -1 || name.indexOf("hifi__mic2__") !== -1 || name.indexOf("hifi__line__") !== -1) {
      return true
    }
  }
  return false
}

function describeAudioNode(node, isSource, hwInfo) {
  var fallback = isSource ? "Microphone" : "Output"
  if (!node) return { title: fallback, subtitle: "", glyph: isSource ? "󰍬" : "󰓃", rank: 50, isVirtual: false, isUsbInterface: false }

  var name = String(node.name || "")
  var nameL = name.toLowerCase()
  var desc = String(node.description || "").trim()
  var descL = desc.toLowerCase()
  var nick = String(node.nickname || "").trim()
  var hw = hwInfo && hwInfo.present ? hwInfo : null

  // 1. Virtual / Fallback sources & sinks (e.g. resolve-virtual-mic)
  if (isVirtualAudioNode(node)) {
    var vSub = nameL.indexOf("resolve") !== -1
      ? "Virtual fallback · DaVinci Resolve"
      : "Virtual audio device"
    return {
      title: desc || nick || name || fallback,
      subtitle: vSub,
      glyph: "󰒍",
      rank: 90,
      isVirtual: true,
      isUsbInterface: false
    }
  }

  // 2. HDMI / DisplayPort Monitor audio (e.g. GA102 ... [MAG 272URDF])
  if (!isSource && (nameL.indexOf("hdmi") !== -1 || nameL.indexOf("displayport") !== -1 || descL.indexOf("(hdmi") !== -1)) {
    var monMatch = /\[([^\]]+)\]/.exec(desc)
    var monTitle = (monMatch && monMatch[1]) ? monMatch[1].trim()
      : (nick && nick.toLowerCase().indexOf("nvidia") === -1 && nick.toLowerCase().indexOf("hda") === -1 ? nick : _cleanBaseAudioName(desc))
    return {
      title: monTitle || "HDMI Audio",
      subtitle: "Monitor · HDMI / DisplayPort",
      glyph: "󰍹",
      rank: 20,
      isVirtual: false,
      isUsbInterface: false
    }
  }

  // 3. Bluetooth headsets & speakers
  if (nameL.indexOf("bluez") !== -1) {
    return {
      title: nick || _cleanBaseAudioName(desc) || "Bluetooth Audio",
      subtitle: isSource ? "Bluetooth Headset Mic" : "Bluetooth Audio",
      glyph: isHeadphones(node) ? "󰋋" : "󰂯",
      rank: 5,
      isVirtual: false,
      isUsbInterface: false
    }
  }

  // 4. External USB Audio Interfaces (Focusrite Scarlett, MOTU, Audient, etc.)
  if (isUsbInterfaceNode(node)) {
    var baseCard = _cleanBaseAudioName(desc) || nick || "USB Audio Interface"
    // Shorten "(3rd Gen.)" only when appending an input channel so titles stay punchy
    var shortCard = baseCard.replace(/\s*\([^)]*Gen\.?\)/i, "").trim() || baseCard

    if (isSource) {
      var mIn = /Input\s+(\d+)\s*(.*)$/i.exec(desc)
      if (nameL.indexOf("__mic1__") !== -1 || (mIn && mIn[1] === "1")) {
        var tags = ["XLR Microphone", "Mono"]
        if (hw && hw.controls) {
          for (var ci = 0; ci < hw.controls.length; ci++) {
            var c = hw.controls[ci]
            if (c.key === "air" && c.value === true) tags.push("AIR")
            if (c.key === "phantom" && c.value === true) tags.push("+48V")
          }
        }
        return {
          title: shortCard + " · Input 1",
          subtitle: tags.join(" · "),
          glyph: "󰍬",
          rank: 1,
          isVirtual: false,
          isUsbInterface: true
        }
      }
      if (nameL.indexOf("__mic2__") !== -1 || (mIn && mIn[1] === "2") || descL.indexOf("inst/line") !== -1) {
        var in2Mode = "Instrument / Line-In"
        if (hw && hw.controls) {
          for (var cj = 0; cj < hw.controls.length; cj++) {
            if (hw.controls[cj].key === "in2_level") {
              in2Mode = String(hw.controls[cj].value) === "Inst" ? "¼\" Instrument (Hi-Z)" : "¼\" Line-In"
            }
          }
        }
        return {
          title: shortCard + " · Input 2",
          subtitle: in2Mode + " · Mono",
          glyph: "󱡬",
          rank: 2,
          isVirtual: false,
          isUsbInterface: true
        }
      }
      if (mIn) {
        var portDetail = String(mIn[2] || "").trim()
        return {
          title: shortCard + " · Input " + mIn[1],
          subtitle: (portDetail ? portDetail + " · " : "") + "USB Audio Interface",
          glyph: "󰍬",
          rank: 2,
          isVirtual: false,
          isUsbInterface: true
        }
      }
      return {
        title: baseCard,
        subtitle: "USB Audio Interface Input",
        glyph: "󰍬",
        rank: 2,
        isVirtual: false,
        isUsbInterface: true
      }
    } else {
      var outPort = /Headphones|Line/i.test(desc) ? "Headphones / Line 1–2" : "Stereo Output"
      var outTags = [outPort, "USB Interface"]
      if (hw && hw.controls) {
        for (var ck = 0; ck < hw.controls.length; ck++) {
          if (hw.controls[ck].key === "direct_monitor" && hw.controls[ck].value === true) {
            outTags.push("Direct Mon")
          }
        }
      }
      return {
        title: baseCard,
        subtitle: outTags.join(" · "),
        glyph: "󰋋",
        rank: 1,
        isVirtual: false,
        isUsbInterface: true
      }
    }
  }

  // 5. Standalone USB Microphones / Webcams / USB Headsets
  if (nameL.indexOf(".usb-") !== -1) {
    var isCam = descL.indexOf("webcam") !== -1 || descL.indexOf("camera") !== -1 || descL.indexOf("brio") !== -1 || descL.indexOf("c920") !== -1
    var usbTitle = _cleanBaseAudioName(desc) || nick || fallback
    return {
      title: usbTitle,
      subtitle: isSource ? (isCam ? "Webcam Microphone" : "USB Microphone") : (isHeadphones(node) ? "USB Headset" : "USB Audio"),
      glyph: isSource ? (isCam ? "󰄀" : "󰍬") : (isHeadphones(node) ? "󰋋" : "󰓃"),
      rank: 4,
      isVirtual: false,
      isUsbInterface: false
    }
  }

  // 6. Onboard / Motherboard / Built-in Audio
  var clean = _cleanBaseAudioName(desc || nick || name) || fallback
  return {
    title: clean,
    subtitle: isSource ? "Onboard Analog Input" : (isHeadphones(node) ? "Onboard Headphones" : "Onboard Analog Output"),
    glyph: isSource ? sourceGlyph(node) : sinkGlyph(node),
    rank: 15,
    isVirtual: false,
    isUsbInterface: false
  }
}

function sortAudioNodes(nodes, isSource, hwInfo) {
  var list = (nodes || []).slice()
  list.sort(function(a, b) {
    var da = describeAudioNode(a, isSource, hwInfo)
    var db = describeAudioNode(b, isSource, hwInfo)
    if (da.rank !== db.rank) return da.rank - db.rank
    return da.title.localeCompare(db.title)
  })
  return list
}

function friendlyDeviceLabel(node, fallback) {
  var fb = String(fallback || "Device")
  if (!node) return fb
  if (node.isStream) {
    return streamAppName(node, fb)
  }
  var info = describeAudioNode(node, !node.isSink, null)
  return info.title || fb
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function cleanStreamText(s) {
  return String(s || "").replace(/\s+/g, " ").trim()
}

function streamAppName(node, fallback) {
  var fb = String(fallback || "Application")
  if (!node) return fb
  var p = nodeProps(node)
  var raw = cleanStreamText(
    p["application.name"]
      || node.nickname
      || node.description
      || p["node.name"]
      || node.name
      || fb
  )
  return raw || fb
}

function streamMediaTitle(node, appName) {
  if (!node) return ""
  var p = nodeProps(node)
  var title = cleanStreamText(p["media.name"] || "")
  if (!title) return ""
  var low = title.toLowerCase()
  var appLow = cleanStreamText(appName || "").toLowerCase()
  if (low === appLow) return ""
  if (low === "playback" || low === "audiostream" || low === "audio stream" || low === "audio-src" || low === "output") {
    return ""
  }
  return title
}

function groupAudioStreams(nodes, fallback) {
  var list = nodes && nodes.length ? nodes : []
  var groups = []
  var byKey = {}
  for (var i = 0; i < list.length; i++) {
    var n = list[i]
    if (!n || !n.audio) continue
    var app = streamAppName(n, fallback)
    var key = app.toLowerCase()
    if (!byKey[key]) {
      byKey[key] = true
      groups.push({ key: key, appName: app })
    }
  }
  return groups
}

function isHeadphones(node) {
  if (!node) return false
  var s = (String(node.name || "") + " " + String(node.description || "") + " " + String(node.nickname || "")).toLowerCase()
  return s.indexOf("headphone") !== -1 || s.indexOf("headset") !== -1 || s.indexOf("airpods") !== -1 || s.indexOf("buds") !== -1 || s.indexOf("bluez") !== -1
}

function sinkGlyph(node) {
  if (!node) return "󰓃"
  var s = (String(node.name || "") + " " + String(node.description || "")).toLowerCase()
  if (s.indexOf("bluez") !== -1) return "󰂯"
  if (isHeadphones(node)) return "󰋋"
  if (s.indexOf("hdmi") !== -1 || s.indexOf("displayport") !== -1) return "󰍹"
  return "󰓃"
}

function sourceGlyph(node) {
  if (!node) return "󰍬"
  var s = (String(node.name || "") + " " + String(node.description || "")).toLowerCase()
  if (s.indexOf("bluez") !== -1 || s.indexOf("headset") !== -1) return "󰋋"
  if (s.indexOf("webcam") !== -1 || s.indexOf("camera") !== -1) return "󰄀"
  return "󰍬"
}

// =============================================================================
// BLUETOOTH & WI-FI HELPERS
// =============================================================================

function btDeviceLabel(dev, fallback) {
  var fb = String(fallback || "Bluetooth device")
  if (!dev) return fb
  var name = String(dev.name || dev.deviceName || dev.alias || dev.address || "").trim()
  return name || fb
}

function btDeviceGlyph(dev, fallback) {
  if (!dev) return "󰂯"
  var icon = String(dev.icon || "").toLowerCase()
  var name = btDeviceLabel(dev, fallback).toLowerCase()
  if (icon.indexOf("audio") !== -1 || icon.indexOf("head") !== -1
      || name.indexOf("airpods") !== -1 || name.indexOf("buds") !== -1
      || name.indexOf("soundcore") !== -1 || name.indexOf("sleep") !== -1
      || name.indexOf("ear") !== -1 || name.indexOf("headphone") !== -1
      || name.indexOf("headset") !== -1 || name.indexOf("beats") !== -1
      || name.indexOf("bose") !== -1 || name.indexOf("sennheiser") !== -1
      || name.indexOf("wh-") !== -1 || name.indexOf("wf-") !== -1) return "󰋋"
  if (icon.indexOf("speaker") !== -1 || name.indexOf("speaker") !== -1 || name.indexOf("jbl") !== -1 || name.indexOf("sonos") !== -1 || name.indexOf("homepod") !== -1) return "󰓃"
  if (icon.indexOf("mouse") !== -1 || name.indexOf("mouse") !== -1 || name.indexOf("trackpad") !== -1 || name.indexOf("mx master") !== -1) return "󰍽"
  if (icon.indexOf("keyboard") !== -1 || name.indexOf("keyboard") !== -1 || name.indexOf("keychron") !== -1 || name.indexOf("mx keys") !== -1) return "󰌌"
  if (icon.indexOf("phone") !== -1 || name.indexOf("iphone") !== -1 || name.indexOf("pixel") !== -1) return "󰄜"
  if (icon.indexOf("input-gaming") !== -1 || name.indexOf("controller") !== -1 || name.indexOf("dualshock") !== -1 || name.indexOf("dualsense") !== -1 || name.indexOf("xbox") !== -1) return "󰊗"
  return "󰂯"
}

function isAddressLike(s) {
  return /^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$/.test(String(s || "").trim())
}

function bluetoothDeviceLists(devices, fallback) {
  var connected = []
  var paired = []
  var discovered = []
  var list = devices || []
  for (var i = 0; i < list.length; i++) {
    var d = list[i]
    if (!d || !d.address) continue
    var label = btDeviceLabel(d, fallback)
    var row = {
      address: String(d.address),
      name: label,
      glyph: btDeviceGlyph(d, fallback),
      connected: !!d.connected,
      paired: !!(d.paired || d.bonded || d.trusted),
      batteryAvailable: !!(d.batteryAvailable && d.battery !== undefined && d.battery >= 0),
      batteryPercent: d.battery !== undefined ? Math.round(Number(d.battery) <= 1 ? Number(d.battery) * 100 : Number(d.battery)) : -1
    }
    if (row.connected) connected.push(row)
    else if (row.paired) paired.push(row)
    else if (!isAddressLike(label)) discovered.push(row)
  }
  return { connected: connected, paired: paired, discovered: discovered }
}

function wifiSignalGlyph(strength) {
  var s = Number(strength || 0)
  if (s > 1) s = s / 100.0
  if (s >= 0.75) return "󰤨"
  if (s >= 0.50) return "󰤥"
  if (s >= 0.25) return "󰤢"
  if (s > 0.0) return "󰤟"
  return "󰤯"
}

function wifiNetworkRows(rawNetworks) {
  var list = rawNetworks || []
  var bySsid = {}
  for (var i = 0; i < list.length; i++) {
    var n = list[i]
    if (!n) continue
    var ssid = String(n.ssid || n.name || "").trim()
    if (!ssid) continue
    var strength = Number(n.signalStrength !== undefined ? n.signalStrength : (n.strength || 0))
    if (strength > 1) strength = strength / 100.0
    var connected = !!n.connected
    var known = !!(n.known || n.saved || connected)
    var secure = !!(n.security && String(n.security) !== "none" && String(n.security) !== "0") || !!n.isSecure
    var existing = bySsid[ssid]
    if (!existing || connected || (!existing.connected && strength > existing.strength)) {
      bySsid[ssid] = {
        ssid: ssid,
        strength: strength,
        percent: Math.round(Math.max(0, Math.min(1, strength)) * 100),
        glyph: wifiSignalGlyph(strength),
        connected: connected,
        known: known,
        secure: secure,
        netObj: n
      }
    }
  }
  var rows = []
  for (var k in bySsid) rows.push(bySsid[k])
  rows.sort(function(a, b) {
    if (a.connected !== b.connected) return a.connected ? -1 : 1
    if (a.known !== b.known) return a.known ? -1 : 1
    return b.strength - a.strength
  })
  return rows
}
