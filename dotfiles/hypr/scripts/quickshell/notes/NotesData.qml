import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    readonly property string ctlScript: {
        let localPath = Qt.resolvedUrl("notes_ctl.sh").toString().replace(/^file:\/\//, "");
        return localPath;
    }

    readonly property string stateDir: {
        let xdg = Quickshell.env("XDG_STATE_HOME");
        let home = Quickshell.env("HOME");
        return (xdg && xdg.length > 0 ? xdg : home + "/.local/state") + "/desktop/notes";
    }

    readonly property string stateFile: stateDir + "/notes.json"

    property var notesData: ({
        version: 1,
        activePageIndex: 0,
        ui: { visible: true },
        pages: []
    })

    property int activePageIndex: 0
    property int totalPages: 1
    property var activePage: null
    property var activeItems: []
    property bool isBookVisible: true

    property real posX: (notesData.ui && notesData.ui.x !== undefined) ? notesData.ui.x : -1
    property real posY: (notesData.ui && notesData.ui.y !== undefined) ? notesData.ui.y : -1
    property real noteWidth: (notesData.ui && notesData.ui.w) ? notesData.ui.w : 340
    property real noteHeight: (notesData.ui && notesData.ui.h) ? notesData.ui.h : 440

    FileView {
        id: stateFileView
        path: root.stateFile
        watchChanges: true
        onTextChanged: root.parseStateJson(stateFileView.text())
        onFileChanged: {
            stateFileView.reload();
            root.parseStateJson(stateFileView.text());
        }
    }

    Process {
        id: initProc
        command: ["bash", root.ctlScript, "init"]
        running: false
    }

    Component.onCompleted: {
        initProc.running = true;
        stateFileView.reload();
        parseStateJson(stateFileView.text());
    }

    function parseStateJson(txt) {
        if (!txt || txt.trim() === "") return;
        try {
            let data = JSON.parse(txt.trim());
            root.notesData = data;
            root.activePageIndex = data.activePageIndex || 0;
            root.isBookVisible = (data.ui && data.ui.visible !== undefined) ? data.ui.visible : true;
            if (data.pages && data.pages.length > 0) {
                root.totalPages = data.pages.length;
                let idx = Math.max(0, Math.min(root.activePageIndex, data.pages.length - 1));
                root.activePage = data.pages[idx];
                root.activeItems = root.activePage.items || [];
            } else {
                root.totalPages = 1;
                root.activePage = null;
                root.activeItems = [];
            }
        } catch (e) {
            console.warn("NotesData: failed to parse notes.json: " + e);
        }
    }

    function runCtl(args) {
        let cmd = ["bash", root.ctlScript].concat(args);
        let p = Qt.createQmlObject('import Quickshell.Io; Process {}', root);
        p.command = cmd;
        p.exited.connect(function() {
            stateFileView.reload();
            root.parseStateJson(stateFileView.text());
            p.destroy();
        });
        p.running = true;
    }

    function addNote(text) {
        if (!text || text.trim() === "") return;
        runCtl(["add", text.trim()]);
    }

    function toggleItem(id) {
        if (!id) return;
        runCtl(["toggle", id]);
    }

    function deleteItem(id) {
        if (!id) return;
        runCtl(["delete", id]);
    }

    function editItem(id, text) {
        if (!id || !text) return;
        runCtl(["edit", id, text.trim()]);
    }

    function nextPage() {
        runCtl(["next-page"]);
    }

    function prevPage() {
        runCtl(["prev-page"]);
    }

    function addPage(title) {
        runCtl(["add-page", title || "New Page"]);
    }

    function deletePage() {
        runCtl(["delete-page"]);
    }

    function setTitle(title) {
        if (!title || title.trim() === "") return;
        runCtl(["set-title", title.trim()]);
    }

    function toggleVisible() {
        runCtl(["toggle-visible"]);
    }

    function setGeom(x, y, w, h) {
        runCtl(["set-geom", Math.round(x), Math.round(y), Math.round(w), Math.round(h)]);
    }
}
