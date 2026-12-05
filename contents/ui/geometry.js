.pragma library

// Pure geometry. Rects are plain {x, y, width, height} objects.

function rect(x, y, width, height) {
    return { x: x, y: y, width: width, height: height };
}

function clamp(v, lo, hi) {
    return Math.max(lo, Math.min(v, Math.max(lo, hi)));
}

// Split the usable screen area into left / center / right.
function zones(area, leftPercent, rightPercent) {
    var l = Math.round(area.width * clamp(leftPercent, 0, 45) / 100);
    var r = Math.round(area.width * clamp(rightPercent, 0, 45) / 100);
    return {
        left: rect(area.x, area.y, l, area.height),
        center: rect(area.x + l, area.y, area.width - l - r, area.height),
        right: rect(area.x + area.width - r, area.y, r, area.height)
    };
}

// False when both side zones are 0 wide or the screen is switched off.
function isActive(z) {
    return z.left.width > 0 || z.right.width > 0;
}

// Screen names are compared without case; the list is separated by commas or spaces.
function screenListed(list, name) {
    return String(list).toLowerCase().split(/[\s,;"']+/).indexOf(String(name).toLowerCase()) >= 0;
}

// What dropping at this cursor position does:
// {type: "stash", side} | {type: "tile", rect} | {type: "maximize", rect} | null
function dropAction(cursor, area, z, opts) {
    if (!isActive(z)) {
        return null;
    }
    var areaRight = area.x + area.width;
    var cLeft = z.center.x;
    var cRight = z.center.x + z.center.width;

    if (z.left.width > 0) {
        var leftLimit = opts.stashAnywhere ? cLeft - opts.snapDistance : area.x + opts.edgeDistance;
        if (cursor.x < leftLimit) {
            return { type: "stash", side: "left" };
        }
    }
    if (z.right.width > 0) {
        var rightLimit = opts.stashAnywhere ? cRight + opts.snapDistance : areaRight - opts.edgeDistance;
        if (cursor.x >= rightLimit) {
            return { type: "stash", side: "right" };
        }
    }

    var side = null;
    if (z.left.width > 0 && Math.abs(cursor.x - cLeft) <= opts.snapDistance) {
        side = "left";
    } else if (z.right.width > 0 && Math.abs(cursor.x - cRight) <= opts.snapDistance) {
        side = "right";
    }
    if (side) {
        var c = z.center;
        var halfW = Math.round(c.width / 2);
        var halfH = Math.round(c.height / 2);
        var x = side === "left" ? c.x : c.x + halfW;
        var w = side === "left" ? halfW : c.width - halfW;
        var corner = c.height * opts.cornerPercent / 100;
        if (cursor.y < c.y + corner) {
            return { type: "tile", rect: rect(x, c.y, w, halfH) };
        }
        if (cursor.y >= c.y + c.height - corner) {
            return { type: "tile", rect: rect(x, c.y + halfH, w, c.height - halfH) };
        }
        return { type: "tile", rect: rect(x, c.y, w, c.height) };
    }

    if (opts.topMaximize && cursor.y <= area.y + 5 && cursor.x >= cLeft && cursor.x < cRight) {
        return { type: "maximize", rect: z.center };
    }
    return null;
}

// A window as wide as the center becomes a miniature as wide as the side zone.
// Wider or very tall windows are shrunk further so the miniature still fits.
function miniatureSize(winW, winH, zone, centerWidth) {
    var scale = zone.width / centerWidth;
    scale = Math.min(scale, zone.width / winW, zone.height / winH);
    return {
        width: Math.max(1, Math.round(winW * scale)),
        height: Math.max(1, Math.round(winH * scale))
    };
}

// Keep a rect of this size inside the zone, as close to (x, y) as possible.
function fitInto(x, y, size, zone) {
    return rect(Math.round(clamp(x, zone.x, zone.x + zone.width - size.width)),
                Math.round(clamp(y, zone.y, zone.y + zone.height - size.height)),
                size.width, size.height);
}

function nearestSide(x, z) {
    if (z.left.width <= 0) {
        return "right";
    }
    if (z.right.width <= 0) {
        return "left";
    }
    return x < z.center.x + z.center.width / 2 ? "left" : "right";
}

// The side zone containing this x position, or null when it is in neither.
function sideAt(x, z) {
    if (z.left.width > 0 && x >= z.left.x && x < z.left.x + z.left.width) {
        return "left";
    }
    if (z.right.width > 0 && x >= z.right.x && x < z.right.x + z.right.width) {
        return "right";
    }
    return null;
}

// Move (and shrink if needed) a window rect so that it lies inside the center.
function intoCenter(g, center) {
    var w = Math.min(g.width, center.width);
    var h = Math.min(g.height, center.height);
    return fitInto(g.x, g.y, { width: w, height: h }, center);
}
