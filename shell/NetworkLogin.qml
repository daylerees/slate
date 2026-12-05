// A network's login, asked in Slate's confirmation window (PowerConfirm.qml): work or university
// Wi-Fi's username and password (802.1X), a Wi-Fi password that isn't saved, a VPN's password.
// NetworkManager asks its secret agent, scripts/nm-agent.py, which Slate keeps running here; the
// agent asks one field at a time over IPC and waits:
//   netlogin ask <id> <json>   {kind: work|wifi|vpn, field: username|password, network, again}
//   netlogin answer <id>       "waiting", then {"yes": bool, "text"?: what was typed}
//   netlogin withdraw <id>     NetworkManager stopped asking
// A password is typed hidden, handed to the agent once and not kept here.

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var confirm: null
    property var answers: ({})
    property var open: ({})

    Process {
        id: agent
        running: !Config.isLoginScreen && !Config.testMode
        command: ["python3", Quickshell.shellPath("scripts/nm-agent.py")]
        // (what it says, in Slate's log: registered, or why not. Never what was typed)
        stdout: SplitParser { onRead: line => console.info(line) }
        stderr: SplitParser { onRead: line => console.warn(line) }
        onRunningChanged: if (!running && !Config.isLoginScreen && !Config.testMode) restartAgent.restart()
    }
    Timer { id: restartAgent; interval: 5000; onTriggered: agent.running = true }

    function ask(id, spec) {
        let q = {};
        try { q = JSON.parse(spec); } catch (e) { return; }
        if (!confirm || !id || open[id]) return;
        const net = String(q.network || "").trim() || "the network";
        const password = q.field !== "username";
        const what = q.kind === "vpn" ? "the VPN " + net : net;
        const s = {
            title: password ? "Password for " + what : "Sign in to " + what,
            body: q.kind === "work" ? (password ? "Your password for " + net + ", from your work or school." : "Your username for " + net + ", from your work or school.")
                : q.kind === "vpn" ? "The password " + net + " asks for each time you connect."
                : "The Wi-Fi password for " + net + ".",
            button: "Connect",
            code: q.kind === "vpn" ? 0xED58 : 0xEB52,          // shield-lock / wifi
            danger: false,
            attention: true,
            input: { placeholder: password ? "Password" : "Username", secret: password, maxLength: 256 }
        };
        if (q.again) s.body = "That didn't work, so " + net + " is asking again. " + s.body;
        s.id = "netlogin-" + id;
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
        target: "netlogin"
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
            root.confirm.withdraw("netlogin-" + id);
            root.mark(id, false);
        }
    }
}
