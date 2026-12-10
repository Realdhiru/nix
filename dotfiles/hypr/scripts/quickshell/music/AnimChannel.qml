import QtQuick
import QtMultimedia
import "../"

// One clip for the music widget record, played as an endless loop.
//
// A video keeps two players on the same file. Shortly before the first one ends, the second starts
// from the beginning and fades in over the last part of the first (loopMix 0 -> 1); then the second
// becomes the main player and the first waits at frame 0 for the next lap. A clip whose end does not
// match its start therefore still repeats without a jump, and there is never a pause for a restart.
// A picture is simply shown. The shader samples texMain and, while a lap is blending, texOver.
Item {
    id: ch

    property string kind: "video"           // "video" or "image"
    property string path: ""
    property bool active: false             // decode and play only while this is true
    property real loopMix: 0
    property bool videoReady: false
    readonly property bool ready: isVideo ? videoReady : imgItem.status === Image.Ready     // first frame is available
    signal failed()

    // Big enough that the picture's shorter side is at least as many pixels as the record shows.
    width: 640
    height: 640
    visible: false

    readonly property bool isVideo: kind === "video"
    property int lead: 0                    // which player is the main one
    property bool overlapping: false
    readonly property MediaPlayer mainPlayer: lead === 0 ? p0 : p1
    readonly property MediaPlayer otherPlayer: lead === 0 ? p1 : p0
    readonly property VideoOutput mainOut: lead === 0 ? v0 : v1

    readonly property Item texMain: isVideo ? (lead === 0 ? s0 : s1) : imgItem
    readonly property Item texOver: isVideo ? (lead === 0 ? s1 : s0) : imgItem
    readonly property real aspect: isVideo
        ? (mainOut.contentRect.height > 0 ? mainOut.contentRect.width / mainOut.contentRect.height : 1)
        : (imgItem.implicitHeight > 0 ? imgItem.implicitWidth / imgItem.implicitHeight : 1)
    readonly property vector4d content: isVideo
        ? Qt.vector4d(mainOut.contentRect.x / width, mainOut.contentRect.y / height, mainOut.contentRect.width / width, mainOut.contentRect.height / height)
        : Qt.vector4d(0, 0, 1, 1)
    // How long the end is blended into the start: a quarter of a short clip, at most 40% of the ambient time token.
    readonly property real overlapMs: Math.min(Motion.ambientMs * 0.4, Math.max(0, mainPlayer.duration) * 0.25)

    function fileUrl() { return path !== "" ? "file://" + path : ""; }

    // Start from the first frame, with the second player parked on its first frame.
    function begin() {
        if (!isVideo) return;
        mixAnim.stop();
        lead = 0; overlapping = false; loopMix = 0;
        p1.pause();
        p0.position = 0;
        if (active) p0.play(); else p0.pause();
        videoReady = true;
    }

    function onMainPosition(pos) {
        if (!isVideo || overlapping || !active) return;
        var d = mainPlayer.duration;
        if (d > 0 && overlapMs > 0 && pos >= d - overlapMs) beginOverlap();
    }

    function beginOverlap() {
        overlapping = true;
        otherPlayer.position = 0;
        otherPlayer.play();
        mixAnim.duration = Math.max(1, overlapMs);
        mixAnim.restart();
    }

    // The blended copy has taken over: it becomes the main player and the old one parks at frame 0.
    function swap() {
        var old = mainPlayer;
        lead = 1 - lead;
        overlapping = false;
        loopMix = 0;
        old.pause();
        old.position = 0;
    }

    onActiveChanged: {
        if (!isVideo) return;
        if (mixAnim.running) mixAnim.paused = !active;
        if (active) { mainPlayer.play(); if (overlapping) otherPlayer.play(); }
        else { p0.pause(); p1.pause(); }
    }
    onPathChanged: { videoReady = false; overlapping = false; loopMix = 0; mixAnim.stop(); }

    NumberAnimation {
        id: mixAnim
        target: ch
        property: "loopMix"
        from: 0; to: 1
        easing.type: Motion.flowEasing
        onFinished: ch.swap()
    }

    MediaPlayer {
        id: p0
        source: ch.isVideo ? ch.fileUrl() : ""
        videoOutput: v0
        onPositionChanged: (pos) => { if (ch.lead === 0) ch.onMainPosition(pos); }
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia && !ch.videoReady) ch.begin();
            // Safety net: if a lap ends before the blend could start, just restart it.
            if (mediaStatus === MediaPlayer.EndOfMedia && ch.lead === 0 && !ch.overlapping) { position = 0; if (ch.active) play(); }
        }
        onErrorOccurred: ch.failed()
    }
    MediaPlayer {
        id: p1
        source: ch.isVideo ? ch.fileUrl() : ""
        videoOutput: v1
        onPositionChanged: (pos) => { if (ch.lead === 1) ch.onMainPosition(pos); }
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia) pause();                 // park on the first frame
            if (mediaStatus === MediaPlayer.EndOfMedia && ch.lead === 1 && !ch.overlapping) { position = 0; if (ch.active) play(); }
        }
    }
    VideoOutput { id: v0; width: ch.width; height: ch.height; fillMode: VideoOutput.PreserveAspectFit }
    VideoOutput { id: v1; width: ch.width; height: ch.height; fillMode: VideoOutput.PreserveAspectFit }
    ShaderEffectSource { id: s0; width: ch.width; height: ch.height; sourceItem: v0; live: true; visible: false }
    ShaderEffectSource { id: s1; width: ch.width; height: ch.height; sourceItem: v1; live: true; visible: false }

    Image {
        id: imgItem
        source: !ch.isVideo ? ch.fileUrl() : ""
        asynchronous: false
        smooth: true
        visible: false
        onStatusChanged: {
            if (status === Image.Error) ch.failed();
        }
    }
}
