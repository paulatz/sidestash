import QtQuick
import org.kde.kwin as KWinComponents
import "geometry.js" as Geometry

Item {
    id: root

    // Bumped to make the miniatures recompute position and visibility.
    property int revision: 0
    // Per-window state, keyed by internalId.
    property var drags: ({})      // interactive move in progress
    property var tiled: ({})      // size to give back when a tiled window is dragged away
    property var stashed: ({})    // data needed to restore a stashed window
    property var fading: []       // windows made transparent while minimizing
    property bool outlineShown: false

    // ---- configuration (read on each use, so changes apply immediately) ----

    function number(key, fallback) {
        const v = Number(KWin.readConfig(key, fallback));
        return isNaN(v) ? fallback : v;
    }

    function flag(key, fallback) {
        const v = KWin.readConfig(key, fallback);
        return v === true || v === "true";
    }

    function options() {
        return {
            snapDistance: number("SnapDistance", 24),
            edgeDistance: number("EdgeDistance", 24),
            cornerPercent: number("CornerPercent", 20),
            topMaximize: flag("TopMaximize", true),
            stashAnywhere: flag("StashAnywhere", false)
        };
    }

    // ---- screens and zones ----

    function outputByName(name) {
        const screens = KWinComponents.Workspace.screens;
        for (let i = 0; i < screens.length; ++i) {
            if (screens[i].name === name) {
                return screens[i];
            }
        }
        return screens[0];
    }

    function areaFor(output) {
        const desktop = KWinComponents.Workspace.currentDesktopForScreen(output);
        const a = KWinComponents.Workspace.clientArea(KWin.MaximizeArea, output, desktop);
        return Geometry.rect(a.x, a.y, a.width, a.height);
    }

    function zonesFor(output, window) {
        if (Geometry.screenListed(KWin.readConfig("DisabledScreens", ""), output.name)) {
            return Geometry.zones(areaFor(output), 0, 0);
        }
        return Geometry.zones(areaFor(output),
                              flag("LeftEnabled", true) ? number("LeftPercent", 15) : 0,
                              flag("RightEnabled", true) ? number("RightPercent", 15) : 0);
    }

    // Where "maximized" goes: the center zone, or the whole area as KWin normally does.
    function maximizeRect(output, window) {
        return flag("ConfineMaximized", true) ? zonesFor(output, window).center : areaFor(output);
    }

    // ---- window filtering ----

    function isMiniature(window) {
        return String(window.caption).indexOf("sidestash-miniature-") === 0;
    }

    function eligible(window) {
        return window && !window.deleted && window.normalWindow && !isMiniature(window);
    }

    function copyRect(g) {
        return Geometry.rect(g.x, g.y, g.width, g.height);
    }

    // ---- maximized windows only fill the center ----

    function confineMaximized(window, mode) {
        // MaximizeMode: 1 vertical, 2 horizontal, 3 full. Only horizontal matters here.
        if (!eligible(window) || !(mode & 2) || window.fullScreen || window.move || window.resize
                || !flag("ConfineMaximized", true)) {
            return;
        }
        const z = zonesFor(window.output, window);
        if (!Geometry.isActive(z)) {
            return;
        }
        const center = z.center;
        const g = window.frameGeometry;
        const y = (mode & 1) ? center.y : g.y;
        const height = (mode & 1) ? center.height : g.height;
        if (Math.abs(g.x - center.x) < 1 && Math.abs(g.width - center.width) < 1
                && Math.abs(g.y - y) < 1 && Math.abs(g.height - height) < 1) {
            return;
        }
        window.frameGeometry = Qt.rect(center.x, y, center.width, height);
    }

    // Re-apply when KWin resets a maximized window to the full width (panel or screen changes).
    function checkGeometry(window) {
        if (!window.deleted && (window.maximizeMode & 2) && flag("ConfineMaximized", true)) {
            const z = zonesFor(window.output, window);
            if (!Geometry.isActive(z)) {
                return;
            }
            const center = z.center;
            const g = window.frameGeometry;
            if (g.x < center.x - 1 || g.x + g.width > center.x + center.width + 1) {
                Qt.callLater(() => confineMaximized(window, window.maximizeMode));
            }
        }
    }

    // ---- dragging windows ----

    function dragStarted(window) {
        if (!eligible(window) || !window.move) {
            return;
        }
        const id = String(window.internalId);
        const start = copyRect(window.frameGeometry);
        drags[id] = { start: start, wasMaximized: window.maximizeMode === 3, action: null };

        // Give a window tiled by this script its former size back, under the cursor.
        const old = tiled[id];
        if (old) {
            delete tiled[id];
            if (window.maximizeMode === 0) {
                const cursor = KWinComponents.Workspace.cursorPos;
                const ratio = Geometry.clamp((cursor.x - start.x) / start.width, 0, 1);
                window.frameGeometry = Qt.rect(cursor.x - ratio * old.width, start.y, old.width, old.height);
            }
        }
    }

    function miniatureRectAt(window, action, cursor) {
        const output = KWinComponents.Workspace.screenAt(cursor);
        const z = zonesFor(output, window);
        const g = window.frameGeometry;
        const size = Geometry.miniatureSize(g.width, g.height, z[action.side], z.center.width);
        // Keep the cursor at the same relative spot as on the window.
        const rx = Geometry.clamp((cursor.x - g.x) / g.width, 0, 1);
        const ry = Geometry.clamp((cursor.y - g.y) / g.height, 0, 1);
        return {
            output: output,
            zone: z[action.side],
            rect: Geometry.fitInto(cursor.x - rx * size.width, cursor.y - ry * size.height, size, z[action.side])
        };
    }

    function dragStepped(window) {
        const drag = drags[String(window.internalId)];
        if (!drag) {
            return;
        }
        const cursor = KWinComponents.Workspace.cursorPos;
        const output = KWinComponents.Workspace.screenAt(cursor);
        if (!output) {
            return;
        }
        let action = Geometry.dropAction(cursor, areaFor(output), zonesFor(output, window), options());
        if (action && action.type === "stash" && !window.minimizable) {
            action = null;
        }
        if (action && action.type !== "stash" && !window.resizeable) {
            action = null;
        }
        if (action && action.type === "maximize") {
            action.rect = maximizeRect(output, window);
        }
        drag.action = action;

        if (action) {
            const r = action.type === "stash" ? miniatureRectAt(window, action, cursor).rect : action.rect;
            KWinComponents.Workspace.showOutline(r.x, r.y, r.width, r.height);
            outlineShown = true;
        } else {
            hideOutline();
        }
    }

    function hideOutline() {
        if (outlineShown) {
            KWinComponents.Workspace.hideOutline();
            outlineShown = false;
        }
    }

    function dragFinished(window) {
        const id = String(window.internalId);
        const drag = drags[id];
        if (!drag) {
            return;
        }
        delete drags[id];
        hideOutline();

        const g = window.frameGeometry;
        const cancelled = Math.abs(g.x - drag.start.x) < 1 && Math.abs(g.y - drag.start.y) < 1;
        const action = drag.action;
        if (cancelled || !action) {
            return;
        }

        if (action.type === "stash") {
            const cursor = KWinComponents.Workspace.cursorPos;
            const target = miniatureRectAt(window, action, cursor);
            // Deferred so that KWin has finished its own move handling.
            Qt.callLater(() => stash(window, action.side, target, drag));
        } else if (action.type === "maximize") {
            Qt.callLater(() => window.setMaximize(true, true));
        } else {
            tiled[id] = { width: g.width, height: g.height };
            const r = action.rect;
            Qt.callLater(() => {
                window.setMaximize(false, false);
                window.frameGeometry = Qt.rect(r.x, r.y, r.width, r.height);
            });
        }
    }

    // ---- stashing and restoring ----

    function stash(window, side, target, drag) {
        if (window.deleted) {
            return;
        }
        const id = String(window.internalId);
        // In case KWin's own edge tiling is still enabled and acted on this drop.
        if (window.tile) {
            window.tile = null;
        }

        const g = window.frameGeometry;
        const width = g.width;
        const height = g.height;
        stashed[id] = { start: drag.start, wasMaximized: drag.wasMaximized, outputName: target.output.name };
        if (!minimizeSilently(window)) {
            delete stashed[id];
            return;
        }

        // A persistent miniature may already exist: move it instead of adding another.
        if (miniatureIndex(window) < 0) {
            miniatures.append({ "win": window });
        }
        const mini = miniatureObjects.objectAt(miniatureIndex(window));
        mini.sourceWidth = width;
        mini.sourceHeight = height;
        mini.outputName = target.output.name;
        mini.side = side;
        mini.fx = (target.rect.x + target.rect.width / 2 - target.zone.x) / target.zone.width;
        mini.fy = (target.rect.y + target.rect.height / 2 - target.zone.y) / target.zone.height;
        revision++;
    }

    // Minimize while transparent, so no minimize animation is visible.
    // Returns false if refused, e.g. by a window rule.
    function minimizeSilently(window) {
        // Never record the opacity of a window that is already faded out.
//        if (!fading.some(fade => fade.window === window)) {
//            fading.push({ window: window, opacity: window.opacity, ticks: 0 });
//        }
//        const index = miniatureIndex(window);
//        if (index >= 0) {
//            miniatureObjects.objectAt(index).thumbnailReady = false;
//        }
//        window.opacity = 0;
        window.minimized = true;
        if (!window.minimized) {
//            finishFade(window);
            return false;
        }
//        fadeTimer.start();
        return true;
    }
    
    function miniatureIndex(window) {
        for (let i = 0; i < miniatures.count; ++i) {
            if (miniatures.get(i).win === window) {
                return i;
            }
        }
        return -1;
    }

    function finishFade(window) {
        for (let i = fading.length - 1; i >= 0; --i) {
            if (fading[i].window === window) {
                if (!window.deleted) {
                    window.opacity = fading[i].opacity;
                }
                fading.splice(i, 1);
            }
        }
        const index = miniatureIndex(window);
        if (index >= 0) {
            miniatureObjects.objectAt(index).thumbnailReady = true;
        }
    }

    function restore(window) {
        if (!window.deleted) {
            window.minimized = false; // handled by minimizedChanged()
            KWinComponents.Workspace.activeWindow = window;
        }
    }

    // Rescale the miniature when its window is resized while shown.
    function syncMiniatureSize(window) {
        if (window.minimized || window.deleted) {
            return;
        }
        const index = miniatureIndex(window);
        if (index < 0) {
            return;
        }
        const g = window.frameGeometry;
        const mini = miniatureObjects.objectAt(index);
        if (g.width > 0 && g.height > 0
                && (mini.sourceWidth !== g.width || mini.sourceHeight !== g.height)) {
            mini.sourceWidth = g.width;
            mini.sourceHeight = g.height;
        }
    }

    function removeMiniature(window) {
        const index = miniatureIndex(window);
        if (index >= 0) {
            miniatures.remove(index);
        }
    }

    function clicked(window) {
        if (window.deleted) {
            return;
        }
        if (window.minimized || KWinComponents.Workspace.activeWindow !== window) {
            restore(window); // also activates a window that is shown but not active
        } else if (window.minimizable) {
            minimizeSilently(window);
        }
    }

    // The miniature is dragged out of the side zones: restore the window and drop the miniature.
    function release(window) {
        if (window.deleted) {
            return;
        }
        if (window.minimized) {
            restore(window);
        }
        removeMiniature(window);
        delete stashed[String(window.internalId)];
    }

    // Where a window goes when it first comes back after being stashed.
    function restoreRect(window) {
        const info = stashed[String(window.internalId)];
        const output = outputByName(info.outputName);
        return info.wasMaximized ? maximizeRect(output, window)
                                 : Geometry.intoCenter(info.start, zonesFor(output, window).center);
    }

    function showRestoreOutline(window) {
        if (!window.minimized) {
            return; // already on screen, nothing will move
        }
        const r = stashed[String(window.internalId)] ? restoreRect(window) : window.frameGeometry;
        KWinComponents.Workspace.showOutline(r.x, r.y, r.width, r.height);
        outlineShown = true;
    }

    function minimizedChanged(window) {
        const id = String(window.internalId);
        const info = stashed[id];
        const index = miniatureIndex(window);
        if (window.minimized) {
            // Minimized again after a first restore: follow a resize made in between.
            if (index >= 0 && !info) {
                const mini = miniatureObjects.objectAt(index);
                mini.sourceWidth = window.frameGeometry.width;
                mini.sourceHeight = window.frameGeometry.height;
            }
            return;
        }
        if (!info && index < 0) {
            return;
        }
        // Restored by a click, a drag out of the side zones, the task bar or Alt+Tab.
        finishFade(window);
        const g = info ? restoreRect(window) : null;
        delete stashed[id];
        if (!flag("PersistentMiniatures", false)) {
            removeMiniature(window);
        }
        if (info) {
            window.frameGeometry = Qt.rect(g.x, g.y, g.width, g.height);
            if (info.wasMaximized) {
                window.setMaximize(true, true);
            }
        }
    }

    function forget(window) {
        const id = String(window.internalId);
        finishFade(window);
        const index = miniatureIndex(window);
        if (index >= 0) {
            miniatures.remove(index);
        }
        delete drags[id];
        delete tiled[id];
        delete stashed[id];
        for (let i = tracked.count - 1; i >= 0; --i) {
            if (tracked.get(i).win === window) {
                tracked.remove(i);
            }
        }
    }

    // Applies settings changes to existing miniatures.
    function releaseOrphans() {
        const persistent = flag("PersistentMiniatures", false);
        const orphans = [];
        for (let i = 0; i < miniatures.count; ++i) {
            const mini = miniatureObjects.objectAt(i);
            const active = Geometry.isActive(zonesFor(outputByName(mini.outputName), mini.win));
            if (!active || (!persistent && !mini.win.minimized)) {
                orphans.push(mini.win);
            }
        }
        for (const window of orphans) {
            window.minimized = false; // handled by minimizedChanged()
            removeMiniature(window);
            delete stashed[String(window.internalId)];
        }
    }

    // ---- miniature helpers ----

    function shouldShow(window, outputName) {
        const ws = KWinComponents.Workspace;
        const output = outputByName(outputName);
        const desktop = ws.currentDesktopForScreen(output);
        const desktops = window.desktops;
        let onDesktop = desktops.length === 0;
        for (let i = 0; i < desktops.length; ++i) {
            onDesktop = onDesktop || desktops[i] === desktop;
        }
        const activities = window.activities;
        const onActivity = activities.length === 0 || activities.indexOf(ws.currentActivity) >= 0;
        const active = ws.activeWindow;
        const covered = active && active.fullScreen && active.output === output;
        return onDesktop && onActivity && !covered;
    }

    function raiseMiniature(title) {
        const windows = KWinComponents.Workspace.stackingOrder;
        for (let i = 0; i < windows.length; ++i) {
            if (windows[i].caption === title) {
                KWinComponents.Workspace.raiseWindow(windows[i]);
                return;
            }
        }
    }

    function track(window) {
        if (eligible(window)) {
            tracked.append({ "win": window });
            Qt.callLater(() => confineMaximized(window, window.maximizeMode));
        }
    }

    // ---- objects ----

    ListModel { id: tracked }
    ListModel { id: miniatures }

    // Signal connections per window; removed automatically with the script.
    Instantiator {
        model: tracked
        delegate: QtObject {
            id: entry
            required property var win

            property Connections connections: Connections {
                target: entry.win

                function onInteractiveMoveResizeStarted() { root.dragStarted(entry.win); }
                function onInteractiveMoveResizeStepped() { root.dragStepped(entry.win); }
                function onInteractiveMoveResizeFinished() { root.dragFinished(entry.win); }
                function onMaximizedAboutToChange(mode) {
                    // Run after KWin has applied its own full-width geometry.
                    const window = entry.win;
                    Qt.callLater(() => root.confineMaximized(window, mode));
                }
                function onFrameGeometryChanged() {
                    root.checkGeometry(entry.win);
                    root.syncMiniatureSize(entry.win);
                }
                function onMinimizedChanged() { root.minimizedChanged(entry.win); }
                function onDesktopsChanged() { root.revision++; }
                function onActivitiesChanged() { root.revision++; }
                function onFullScreenChanged() { root.revision++; }
            }
        }
    }

    Instantiator {
        id: miniatureObjects
        model: miniatures
        delegate: Miniature {
            host: root
        }
    }

    // Gives windows their opacity back once the minimize animation is over.
    Timer {
        id: fadeTimer
        interval: 50
        repeat: true
        onTriggered: {
            const ws = KWinComponents.Workspace;
            const animating = ws.isEffectActive("squash") || ws.isEffectActive("magiclamp");
            for (let i = root.fading.length - 1; i >= 0; --i) {
                const fade = root.fading[i];
                fade.ticks++;
                if ((fade.ticks >= 2 && !animating) || fade.ticks >= 40) {
                    root.finishFade(fade.window);
                }
            }
            if (root.fading.length === 0) {
                stop();
            }
        }
    }

    Connections {
        target: KWinComponents.Workspace

        function onWindowAdded(window) { root.track(window); }
        function onWindowRemoved(window) { root.forget(window); }
        function onWindowActivated() { root.revision++; }
        function onCurrentDesktopChanged() { root.revision++; }
        function onCurrentActivityChanged() { root.revision++; }
        function onScreensChanged() { root.revision++; }
        function onVirtualScreenGeometryChanged() { root.revision++; }
    }

    // Picks up changed settings and panel sizes for existing miniatures.
    Timer {
        interval: 2000
        repeat: true
        running: miniatures.count > 0
        onTriggered: {
            root.releaseOrphans();
            root.revision++;
        }
    }

    Component.onCompleted: {
        // A warning so that it shows in the journal: tells which version is really running.
        const names = [];
        const screens = KWinComponents.Workspace.screens;
        for (let i = 0; i < screens.length; ++i) {
            names.push(screens[i].name);
        }
        console.warn("sidestash 0.4.2 loaded; screens: " + names.join(", ")
                     + "; turned off on: " + (KWin.readConfig("DisabledScreens", "") || "none"));

        const windows = KWinComponents.Workspace.stackingOrder;
        for (let i = 0; i < windows.length; ++i) {
            track(windows[i]);
        }
    }

    Component.onDestruction: {
        // Never leave a window invisible. Stashed windows stay in the task bar.
        for (const fade of fading) {
            if (!fade.window.deleted) {
                fade.window.opacity = fade.opacity;
            }
        }
        hideOutline();
    }
}
