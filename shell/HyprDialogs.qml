// Hyprland's own questions, asked in Slate's confirmation window (PowerConfirm.qml): an app that
// has stopped responding (Wait, or close it), and an app asking Hyprland for a permission
// (capturing the screen, the pointer…). Hyprland runs session/dialog/hyprland-dialog, Slate's
// stand-in for its own dialog, which asks here and waits:
//   hyprdialog ask <id> <json>   {kind: "notResponding", app} or {kind: "permission", text}
//   hyprdialog answer <id>       "waiting", then the button chosen in Hyprland's order (not
//                                responding: 0 close it, 1 wait; permission: 0 deny, 1 allow),
//                                or "none"
// The stand-in asks for the answer every quarter second: when it stops (Hyprland killed it, as
// it does once the app answers again), the question is taken back.

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var confirm: null               // Slate's question window (PowerConfirm.qml)
    property var answers: ({})               // id → "0" | "1" | "none", until the stand-in reads it
    property var heard: ({})                 // id → when the stand-in last asked (ms), while open

    function ask(id, spec) {
        let q = {};
        try { q = JSON.parse(spec); } catch (e) { return; }
        if (!confirm || !id || heard[id] !== undefined) return;
        let s;
        if (q.kind === "notResponding") {
            const app = String(q.app || "").trim() || "An app";
            s = { title: app + " isn't responding",
                  body: "It may still finish what it's doing, so you can wait a little longer. Closing it loses anything you haven't saved in it.",
                  button: "Close the app", cancelLabel: "Wait", danger: true, code: 0xEF93 };
        } else if (q.kind === "permission") {
            s = { title: "Allow this app?", body: String(q.text || ""), button: "Allow", cancelLabel: "Deny", danger: false, code: 0xED58 };
        } else return;
        s.id = "hyprdialog-" + id;
        // (not `long`: these words are the app's and Hyprland's, shown as plain text)
        hear(id);
        // (Hyprland's button order: close the app / deny first)
        const yes = q.kind === "notResponding" ? "0" : "1", no = q.kind === "notResponding" ? "1" : "0";
        confirm.confirmWith(s, () => answer(id, yes), () => answer(id, no));
    }
    function answer(id, a) {
        const all = Object.assign({}, answers);
        all[id] = a;
        answers = all;
        forget(id);
    }
    function hear(id) { const h = Object.assign({}, heard); h[id] = Date.now(); heard = h; }
    function forget(id) { const h = Object.assign({}, heard); delete h[id]; heard = h; }

    IpcHandler {
        target: "hyprdialog"
        function ask(id: string, spec: string): void { root.ask(id, spec); }
        function answer(id: string): string {
            const a = root.answers[id];
            if (a !== undefined) {
                const rest = Object.assign({}, root.answers);
                delete rest[id];
                root.answers = rest;
                return a;
            }
            if (root.heard[id] === undefined) return "none";
            root.hear(id);
            return "waiting";
        }
    }
    // (a question nobody's waiting on any more: taken back. Only while one is open)
    Timer {
        interval: 1000
        repeat: true
        running: Object.keys(root.heard).length > 0
        onTriggered: {
            const now = Date.now();
            for (const id of Object.keys(root.heard))
                if (now - root.heard[id] > 3000) { root.confirm.withdraw("hyprdialog-" + id); root.forget(id); }
        }
    }
}
