import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import "geometry.js" as Geometry

// One stashed window: a small frameless window drawn by KWin itself.
Window {
    id: mini

    required property var win
    // The main script object, which knows the zones.
    property var host
    property string outputName
    property string side: "left"
    // Center of the miniature, as a fraction of its side zone.
    property real fx: 0.5
    property real fy: 0.5
    // Size of the window when it was stashed.
    property real sourceWidth: 1
    property real sourceHeight: 1
    // Live position while being dragged.
    property var dragRect: null
    property bool thumbnailReady: false
    // Still image shown while the window changes state (grab result, or null).
    property var snapshot: null

    readonly property bool _q_showWithoutActivating: true
    readonly property rect placed: {
        if (!host || !outputName) {
            return Qt.rect(0, 0, 1, 1);
        }
        host.revision; // re-evaluate when screens or settings change
        if (dragRect) {
            return Qt.rect(dragRect.x, dragRect.y, dragRect.width, dragRect.height);
        }
        const z = host.zonesFor(host.outputByName(outputName), win);
        const s = z[side].width > 0 ? side : Geometry.nearestSide(z[side].x, z);
        const zone = z[s];
        const size = Geometry.miniatureSize(sourceWidth, sourceHeight, zone, z.center.width);
        const r = Geometry.fitInto(zone.x + fx * zone.width - size.width / 2,
                                   zone.y + fy * zone.height - size.height / 2,
                                   size, zone);
        return Qt.rect(r.x, r.y, r.width, r.height);
    }

    title: "sidestash-miniature-" + win.internalId
    transientParent: null
    color: "transparent"
    flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    x: placed.x
    y: placed.y
    width: placed.width
    height: placed.height
    visible: {
        if (!host || !outputName) {
            return false;
        }
        host.revision;
        return host.shouldShow(win, outputName);
    }

    // Created only once the window is opaque again, or it would be captured blank.
    Loader {
        id: thumbnail
        anchors.fill: parent
        active: mini.thumbnailReady && mini.visible
        sourceComponent: KWinComponents.WindowThumbnail {
            client: mini.win
        }
    }

    // Covers the live thumbnail, which can be briefly empty during a state change.
    Image {
        anchors.fill: parent
        source: mini.snapshot ? mini.snapshot.url : ""
        visible: mini.snapshot !== null
    }

    Timer {
        id: unfreeze
        interval: 400
        onTriggered: {
            if (mini.thumbnailReady) {
                mini.snapshot = null;
            } else {
                restart(); // still waiting for the minimize animation
            }
        }
    }

    Kirigami.Icon {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 4
        width: Math.min(32, parent.width / 3, parent.height / 3)
        height: width
        source: mini.win.icon
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        radius: 4
        border.width: mouse.containsMouse ? 2 : 1
        border.color: mouse.containsMouse ? Kirigami.Theme.highlightColor : "#60808080"
    }

    MouseArea {
        id: mouse

        property point pressCursor
        property point pressPos
        property bool dragging: false

        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

        // Global cursor position: local coordinates move together with the window.
        onPressed: {
            pressCursor = Qt.point(KWinComponents.Workspace.cursorPos.x, KWinComponents.Workspace.cursorPos.y);
            pressPos = Qt.point(mini.x, mini.y);
            dragging = false;
            mini.host.raiseMiniature(mini.title);
        }
        onPositionChanged: {
            if (!pressed) {
                return;
            }
            const cursor = KWinComponents.Workspace.cursorPos;
            const dx = cursor.x - pressCursor.x;
            const dy = cursor.y - pressCursor.y;
            if (!dragging && Math.abs(dx) + Math.abs(dy) < 8) {
                return;
            }
            dragging = true;
            mini.dragTo(pressPos.x + dx, pressPos.y + dy);
        }
        onReleased: {
            if (dragging) {
                mini.drop();
            } else if (containsMouse) {
                mini.activate();
            }
            dragging = false;
        }
        onCanceled: {
            mini.host.hideOutline();
            mini.dragRect = null;
            dragging = false;
        }
    }

    function activate() {
        // Captured first: the call may destroy the miniature.
        const h = host;
        const w = win;
        const toggle = () => Qt.callLater(() => h.clicked(w));

        // Only a persistent miniature survives the click and needs a still image.
        if (!h.flag("PersistentMiniatures", false) || !thumbnail.item) {
            toggle();
            return;
        }
        const ratio = Screen.devicePixelRatio;
        const grabbing = thumbnail.grabToImage(result => {
            snapshot = result;
            unfreeze.restart();
            toggle();
        }, Qt.size(Math.round(width * ratio), Math.round(height * ratio)));
        if (!grabbing) {
            toggle();
        }
    }

    // Inside a side zone the miniature is rearranged; anywhere else, releasing restores it.
    function dragTo(px, py) {
        const cursor = KWinComponents.Workspace.cursorPos;
        const output = KWinComponents.Workspace.screenAt(cursor);
        if (!output) {
            return;
        }
        const z = host.zonesFor(output, win);
        const s = Geometry.sideAt(cursor.x, z);
        if (!s) {
            dragRect = { x: px, y: py, width: mini.width, height: mini.height, out: true };
            host.showRestoreOutline(win);
            return;
        }
        host.hideOutline();
        const size = Geometry.miniatureSize(sourceWidth, sourceHeight, z[s], z.center.width);
        const r = Geometry.fitInto(px, py, size, z[s]);
        dragRect = { x: r.x, y: r.y, width: r.width, height: r.height, side: s, output: output.name };
    }

    function drop() {
        if (!dragRect) {
            return;
        }
        if (dragRect.out) {
            host.hideOutline();
            // Deferred: releasing destroys this object.
            const h = host;
            const w = win;
            Qt.callLater(() => h.release(w));
            return;
        }
        const zone = host.zonesFor(host.outputByName(dragRect.output), win)[dragRect.side];
        outputName = dragRect.output;
        side = dragRect.side;
        fx = (dragRect.x + dragRect.width / 2 - zone.x) / zone.width;
        fy = (dragRect.y + dragRect.height / 2 - zone.y) / zone.height;
        dragRect = null;
    }
}
