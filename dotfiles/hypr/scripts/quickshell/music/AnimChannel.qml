import QtQuick
import QtMultimedia
import "../"

// One clip for the music widget record. A video loops forever on a single player: animations.sh
// only hands over files that already loop cleanly (clips that flow into themselves are untouched,
// the others carry a cross-fade baked in), and Qt's own looping has no gap between laps, so
// nothing is added at run time. A picture is simply shown.
Item {
    id: ch

    property string kind: "video"           // "video" or "image"
    property string path: ""
    property bool active: false             // decode and play only while this is true
    property string bg: "full"              // "dark" or "light" backgrounds are keyed out by the shader, "full" fills the frame
    readonly property real key: bg === "dark" ? 1 : (bg === "light" ? 2 : 0)
    property real rate: 0.75                // playback speed; clips run a little slower than they were made
    property bool videoReady: false
    readonly property bool ready: isVideo ? videoReady : imgItem.status === Image.Ready     // first frame is available
    signal failed()

    // Big enough that the picture's shorter side has at least as many pixels as the record shows.
    width: 640
    height: 640
    visible: false

    readonly property bool isVideo: kind === "video"
    readonly property Item texMain: isVideo ? videoTexture : imgItem
    readonly property real aspect: isVideo
        ? (vOut.contentRect.height > 0 ? vOut.contentRect.width / vOut.contentRect.height : 1)
        : (imgItem.implicitHeight > 0 ? imgItem.implicitWidth / imgItem.implicitHeight : 1)
    // Where the picture sits inside the texture: x, y, width, height (0..1).
    readonly property vector4d content: isVideo
        ? Qt.vector4d(vOut.contentRect.x / width, vOut.contentRect.y / height, vOut.contentRect.width / width, vOut.contentRect.height / height)
        : Qt.vector4d(0, 0, 1, 1)

    function fileUrl() { return path !== "" ? "file://" + path : ""; }

    onActiveChanged: {
        if (!isVideo) return;
        if (active) player.play(); else player.pause();
    }
    onPathChanged: videoReady = false

    MediaPlayer {
        id: player
        source: ch.isVideo ? ch.fileUrl() : ""
        videoOutput: vOut
        loops: MediaPlayer.Infinite
        playbackRate: ch.rate
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia && !ch.videoReady) {
                ch.videoReady = true;
                if (ch.active) play(); else pause();      // pause() shows the first frame
            }
        }
        onErrorOccurred: ch.failed()
    }
    VideoOutput { id: vOut; width: ch.width; height: ch.height; fillMode: VideoOutput.PreserveAspectFit }
    ShaderEffectSource { id: videoTexture; width: ch.width; height: ch.height; sourceItem: vOut; live: true; visible: false }

    Image {
        id: imgItem
        source: !ch.isVideo ? ch.fileUrl() : ""
        asynchronous: false
        smooth: true
        visible: false
        onStatusChanged: if (status === Image.Error) ch.failed()
    }
}
