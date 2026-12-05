// Bluetooth pairing questions, asked in Slate's confirmation window (PowerConfirm.qml): a code to
// check, a PIN or code to type, a code to type on the device, a device asking to pair. BlueZ asks
// its pairing agent, scripts/bt-agent.py, which Slate keeps running here; the agent asks over IPC
// and waits:
//   btpair ask <id> <json>   {kind: confirm|authorize|pin|passkey|display, device, code?}
//   btpair answer <id>       "waiting", then {"yes": bool, "text"?: what was typed}
//   btpair withdraw <id>     BlueZ took it back (the device gave up, pairing finished)
// What's typed goes to the agent once and isn't kept here.

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var confirm: null               // Slate's question window (PowerConfirm.qml)
    property var answers: ({})               // id → the answer, until the agent reads it
    property var open: ({})                  // id → true while it's asked and unanswered

    // The agent, while Slate runs (not on the login screen, nor in the tests, which start their
    // own with a stand-in BlueZ)
    Process {
        id: agent
        running: !Config.isLoginScreen && !Config.testMode
        command: ["python3", Quickshell.shellPath("scripts/bt-agent.py")]
        // (what it says, in Slate's log: registered, or why not. Never what was typed)
        stdout: SplitParser { onRead: line => console.info(line) }
        stderr: SplitParser { onRead: line => console.warn(line) }
        // (started again if it stops: bluetoothd restarting doesn't need it, it re-registers)
        onRunningChanged: if (!running && !Config.isLoginScreen && !Config.testMode) restartAgent.restart()
    }
    Timer { id: restartAgent; interval: 5000; onTriggered: agent.running = true }

    function ask(id, spec) {
        let q = {};
        try { q = JSON.parse(spec); } catch (e) { return; }
        if (!confirm || !id || open[id]) return;
        const dev = String(q.device || "").trim() || "the device";
        const code = String(q.code || "");
        let s;
        if (q.kind === "confirm")
            s = { title: "Pair with " + dev + "?", body: "Check " + dev + " shows this code, then choose Pair. If it shows a different one, choose Cancel.",
                  button: "Pair", shown: code };
        else if (q.kind === "authorize")
            s = { title: "Pair with " + dev + "?", body: dev + " would like to pair with this computer.", button: "Pair" };
        else if (q.kind === "pin")
            s = { title: "Pair with " + dev, body: "Type the PIN for " + dev + ". It's often in its manual, or 0000.",
                  button: "Pair", input: { placeholder: "PIN", maxLength: 16 } };
        else if (q.kind === "passkey")
            s = { title: "Pair with " + dev, body: "Type the code " + dev + " shows.", button: "Pair",
                  input: { placeholder: "Code", maxLength: 6 } };
        else if (q.kind === "display")
            s = { title: "Type this code on " + dev, body: "Then press Enter on " + dev + ". This goes away once it's paired.",
                  button: "Done", shown: code };
        else return;
        s.id = "btpair-" + id;
        s.code = 0xEA37;                     // bluetooth
        s.danger = false;
        mark(id, true);
        confirm.confirmWith(s, (opt, typed) => answer(id, { yes: true, text: typed || "" }), () => answer(id, { yes: false }));
    }
    function answer(id, a) {
        const all = Object.assign({}, answers);
        all[id] = JSON.stringify(a);
        answers = all;
        mark(id, false);
    }
    function mark(id, on) { const o = Object.assign({}, open); if (on) o[id] = true; else delete o[id]; open = o; }

    IpcHandler {
        target: "btpair"
        function ask(id: string, spec: string): void { root.ask(id, spec); }
        function answer(id: string): string {
            const a = root.answers[id];
            if (a !== undefined) {
                const rest = Object.assign({}, root.answers);
                delete rest[id];
                root.answers = rest;
                return a;
            }
            return root.open[id] ? "waiting" : JSON.stringify({ yes: false });
        }
        function withdraw(id: string): void {
            if (!root.open[id]) return;
            root.confirm.withdraw("btpair-" + id);
            root.mark(id, false);
        }
    }
}
