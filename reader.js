// Persistent now-playing reader for Midtrack (macOS).
// Runs as: osascript -l JavaScript reader.js
// osascript is Apple-signed, which is what grants the private MediaRemote read
// on modern macOS; a normal helper binary gets nil for the same calls.
// Prints one JSON line per snapshot:
// {"app":…,"t":title,"a":artist,"d":duration,"e":elapsed,"r":rate,"ts":timestamp}

ObjC.import('Foundation')

var bundle = $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework')
bundle.load
var MR = $.NSClassFromString('MRNowPlayingRequest')

// Register with mediaremoted so kMRMediaRemote* push notifications actually fire.
// Wrapped in try/catch so polling still works if a future macOS changes the symbol.
var pushRegistered = false
try {
    ObjC.bindFunction('MRMediaRemoteRegisterForNowPlayingNotifications', ['void', ['id']])
    var mainQueue = $.NSOperationQueue.mainQueue.underlyingQueue
    if (mainQueue) {
        $.MRMediaRemoteRegisterForNowPlayingNotifications(mainQueue)
        pushRegistered = true
    }
} catch (e) {
    pushRegistered = false
}

function snapshot() {
    if (!MR) return { app: null, t: null, a: null, d: -1, e: -1, r: 0, ts: -1 }
    var path = MR.localNowPlayingPlayerPath
    if (!path || !path.client) return { app: null, t: null, a: null, d: -1, e: -1, r: 0, ts: -1 }
    var s = { app: String(ObjC.unwrap(path.client.displayName) || ''), t: null, a: null, d: -1, e: -1, r: 0, ts: -1 }
    var item = MR.localNowPlayingItem
    if (!item) return s
    var info = item.nowPlayingInfo
    if (!info) return s
    function str(k) { var v = info.objectForKey(k); return v ? String(ObjC.unwrap(v)) : null }
    function num(k) { var v = info.objectForKey(k); return v ? v.doubleValue : -1 }
    s.t = str('kMRMediaRemoteNowPlayingInfoTitle')
    s.a = str('kMRMediaRemoteNowPlayingInfoArtist')
    s.d = num('kMRMediaRemoteNowPlayingInfoDuration')
    s.e = num('kMRMediaRemoteNowPlayingInfoElapsedTime')
    s.r = num('kMRMediaRemoteNowPlayingInfoPlaybackRate')
    var ts = info.objectForKey('kMRMediaRemoteNowPlayingInfoTimestamp')
    s.ts = ts ? ts.timeIntervalSince1970 : -1
    return s
}

function out(obj) {
    var line = JSON.stringify(obj) + '\n'
    var data = $.NSString.alloc.initWithUTF8String(line).dataUsingEncoding($.NSUTF8StringEncoding)
    $.NSFileHandle.fileHandleWithStandardOutput.writeData(data)
}

var lastKey = ''
var lastEmit = 0
var lastLine = ''
var lastTrackAt = 0
var burstUntil = 0

function trackKey(s) {
    return [s.app || '', s.t || '', s.a || '', s.r || 0, Math.round(s.d || -1)].join('|')
}

function emitFromEvent() {
    var now = Date.now()
    burstUntil = now + 2500
    var s = snapshot()
    if (s.t) lastTrackAt = now
    var line = JSON.stringify(s)
    // Skip byte-identical bursts arriving within 15 ms, otherwise push immediately.
    if (line === lastLine && (now - lastEmit) < 15) return
    out(s)
    lastLine = line
    lastKey = trackKey(s)
    lastEmit = now
}

// Subscribe to all MediaRemote change notifications so track switches,
// queue advances, and player handoffs push immediately.
var notifications = [
    'kMRMediaRemoteNowPlayingInfoDidChangeNotification',
    'kMRMediaRemoteNowPlayingApplicationDidChangeNotification',
    'kMRMediaRemoteNowPlayingPlaybackQueueDidChangeNotification',
    'kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification'
]
var tokens = notifications.map(function (name) {
    return $.NSNotificationCenter.defaultCenter.addObserverForNameObjectQueueUsingBlock(
        name,
        null,
        $.NSOperationQueue.mainQueue,
        function () { emitFromEvent() }
    )
})

function pollIntervalSeconds(s, now) {
    var playing = (s.r || 0) > 0 && Boolean(s.t)
    var nearEnd = playing && s.d > 5 && s.e >= (s.d - 3.0)
    var justStarted = playing && s.e >= 0 && s.e < 3.0
    var waitingForDuration = Boolean(s.t) && (!s.d || s.d <= 1)
    var recentGap = !s.t && lastTrackAt > 0 && (now - lastTrackAt) < 3500

    // Fast 40 ms burst around track transitions, natural ends, and MediaRemote events.
    if (now < burstUntil || nearEnd || justStarted || waitingForDuration || recentGap) {
        return 0.04
    }
    return playing ? 0.12 : 0.4
}

var runLoop = $.NSRunLoop.currentRunLoop

while (true) {
    var s = snapshot()
    var now = Date.now()
    if (s.t) lastTrackAt = now

    var key = trackKey(s)
    var playing = (s.r || 0) > 0 && Boolean(s.t)
    var inBurst = now < burstUntil

    if (key !== lastKey) {
        burstUntil = now + 2500
        inBurst = true
    }

    if (playing || inBurst || key !== lastKey || (now - lastEmit) >= 1000) {
        out(s)
        lastLine = JSON.stringify(s)
        lastKey = key
        lastEmit = now
    }

    var waitSeconds = pollIntervalSeconds(s, now)
    var deadlineMs = Date.now() + Math.round(waitSeconds * 1000)

    // Pump NSRunLoop so push notifications wake us instantaneously (<5 ms)
    // instead of sleeping blindly in JXA delay().
    while (true) {
        var remainingMs = deadlineMs - Date.now()
        if (remainingMs <= 2) break
        var beforeBurst = burstUntil
        var handled = runLoop.runModeBeforeDate(
            $.NSDefaultRunLoopMode,
            $.NSDate.dateWithTimeIntervalSinceNow(remainingMs / 1000.0)
        )
        // If a push notification fired while sleeping, switch to burst cadence immediately.
        if (burstUntil > beforeBurst) break
        if (!handled) {
            delay(Math.min(0.05, remainingMs / 1000.0))
            break
        }
    }
}
