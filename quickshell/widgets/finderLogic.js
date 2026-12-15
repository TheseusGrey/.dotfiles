.pragma library

function escapeHtml(str) {
    return String(str).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function scoreMatch(indices, targetLower, targetOrig) {
    let score = 0;
    let consecutive = 0;
    for (let i = 0; i < indices.length; i++) {
        const idx = indices[i];
        score += 1;
        if (idx === 0) score += 10;
        if (i > 0 && idx === indices[i - 1] + 1) {
            consecutive++;
            score += consecutive * 2;
        } else {
            if (i > 0) {
                const gap = idx - indices[i - 1] - 1;
                score -= Math.min(gap, 3);
            }
            consecutive = 0;
        }
        if (idx === 0 || " -_/".indexOf(targetLower[idx - 1]) !== -1) score += 5;
        if (idx > 0
            && targetOrig[idx - 1] === targetOrig[idx - 1].toLowerCase()
            && targetOrig[idx] === targetOrig[idx].toUpperCase()
            && targetOrig[idx] !== targetOrig[idx].toLowerCase()) {
            score += 3;
        }
    }
    score -= Math.floor(targetLower.length / 10);
    return score;
}

function fuzzyMatchRecursive(query, targetLower, targetOrig, qi, ti, indices, depth) {
    if (depth > 10) return null;
    if (qi === query.length) return { score: scoreMatch(indices, targetLower, targetOrig), indices: indices };
    if (ti >= targetLower.length) return null;

    let bestResult = null;
    for (let i = ti; i < targetLower.length; i++) {
        if (targetLower[i] === query[qi]) {
            const result = fuzzyMatchRecursive(query, targetLower, targetOrig, qi + 1, i + 1, indices.concat([i]), depth + 1);
            if (result && (!bestResult || result.score > bestResult.score)) bestResult = result;
            if (depth > 3) break;
        }
    }
    return bestResult;
}

function fuzzyMatch(query, target) {
    if (query === "") return { score: 0, indices: [] };
    const q = query.toLowerCase();
    const t = target.toLowerCase();
    const qLen = q.length;
    const tLen = t.length;
    if (qLen > tLen) return null;

    let checkIdx = 0;
    for (let i = 0; i < qLen; i++) {
        checkIdx = t.indexOf(q[i], checkIdx);
        if (checkIdx === -1) return null;
        checkIdx++;
    }
    return fuzzyMatchRecursive(q, t, target, 0, 0, [], 0);
}

function highlightMatch(text, indices, hlColor) {
    if (!indices || indices.length === 0) return escapeHtml(text);
    const indexSet = {};
    for (let i = 0; i < indices.length; i++) indexSet[indices[i]] = true;

    let result = "";
    let inHighlight = false;
    for (let i = 0; i < text.length; i++) {
        const isMatch = indexSet[i] === true;
        if (isMatch && !inHighlight) {
            result += '<span style="color:' + hlColor + ';font-weight:bold">';
            inHighlight = true;
        } else if (!isMatch && inHighlight) {
            result += '</span>';
            inHighlight = false;
        }
        result += escapeHtml(text[i]);
    }
    if (inHighlight) result += '</span>';
    return result;
}

function modMaskToString(mask) {
    let parts = [];
    if (mask & 64) parts.push("super");
    if (mask & 1) parts.push("shift");
    if (mask & 4) parts.push("ctrl");
    if (mask & 8) parts.push("alt");
    return parts.join("+");
}

function dispatcherName(raw) {
    const value = (raw || "").toLowerCase();
    const lua = /^hl\.dispatcher\(([^)]+)\)$/.exec(value);
    return lua ? lua[1] : value;
}

function dispatcherDescription(dispatcher, arg) {
    switch (dispatcher) {
        case "exec":
        case "exec_cmd":
            return arg ? arg.split("/").pop().split(" ")[0] : "run command";
        case "killactive":
        case "closewindow":
        case "close": return "close window";
        case "movefocus":
        case "focus": return "focus " + arg;
        case "workspace": return "workspace " + arg;
        case "movetoworkspace": return "move to ws " + arg;
        case "movewindow":
        case "move": return "move window " + arg;
        case "resizeactive":
        case "resize": return "resize window";
        case "togglefloating": return "toggle float";
        case "fullscreen": return "fullscreen";
        case "togglesplit":
        case "layout": return "toggle split";
        default: return dispatcher + (arg ? " " + arg : "");
    }
}

function filterItems(query, items, limit) {
    const max = limit || 50;
    if (query === "") {
        let result = [];
        const n = Math.min(items.length, max);
        for (let i = 0; i < n; i++) {
            result.push({ name: items[i].name, subtitle: items[i].subtitle || "", data: items[i], matchIndices: [] });
        }
        return result;
    }

    let scored = [];
    for (let i = 0; i < items.length; i++) {
        const item = items[i];
        const nameResult = fuzzyMatch(query, item.name);
        const subResult = item.subtitle ? fuzzyMatch(query, item.subtitle) : null;
        const kwResult = item.keywords ? fuzzyMatch(query, item.keywords.replace(/;/g, " ")) : null;

        let bestScore = 0;
        let bestIndices = [];
        let matchedField = "name";

        if (nameResult) { bestScore = nameResult.score; bestIndices = nameResult.indices; }
        if (subResult && subResult.score > bestScore) {
            bestScore = subResult.score; bestIndices = subResult.indices; matchedField = "subtitle";
        }
        if (kwResult && kwResult.score > bestScore) {
            bestScore = kwResult.score; bestIndices = []; matchedField = "name";
        }

        if (bestScore > 0) {
            scored.push({
                name: item.name,
                subtitle: item.subtitle || "",
                data: item,
                score: bestScore,
                matchIndices: matchedField === "name" ? bestIndices : [],
                subtitleIndices: matchedField === "subtitle" ? bestIndices : []
            });
        }
    }
    scored.sort((a, b) => b.score - a.score);
    return scored.slice(0, max);
}

function appItems(entries) {
    let apps = [];
    for (let i = 0; i < entries.length; i++) {
        const e = entries[i];
        apps.push({
            name: e.name,
            subtitle: e.comment || e.genericName || "",
            keywords: (e.keywords || []).join(";"),
            entry: e,
            type: "app"
        });
        if (e.actions && e.actions.length > 0) {
            for (let j = 0; j < e.actions.length; j++) {
                const action = e.actions[j];
                apps.push({
                    name: e.name + " — " + action.name,
                    subtitle: "",
                    keywords: "",
                    entry: e,
                    action: action,
                    type: "app"
                });
            }
        }
    }
    return apps;
}
