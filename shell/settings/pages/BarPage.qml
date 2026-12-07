import QtQuick
import "../.."
import ".."

Column {
    readonly property var win: SettingsHost.win
    id: barPane
    spacing: 4
    PageTitle { text: "Menu Bar" }
    // ---- Arranging the bar: done on the bar itself, with a panel beside it (BarEditor.qml)
    GroupLabel { text: "Layout" }
    Group {
        SettingRow {
            label: "Arrange the menu bar"
            detail: "Drag things along the bar itself, put them together in containers, add space between them, and take off what you don't use. "
                + "Settings steps out of the way while you do, and comes back when you press Done"
            Button { label: "Edit layout"; onClicked: Config.barArranging = true }
        }
        Separator {}
        // The Control Center button's icon: Slate's mark, or any of the icon font's (TablerIcons.qml),
        // found by typing its name or what it shows ("cog", "house")
        DropdownSetting {
            label: "Control Center icon"
            detail: "The icon on the menu bar's Control Center button. Type to find one by name, like rocket or star"
            settingKey: "barControlIcon"
            searchable: true
            listWidth: 280
            readonly property var own: ({ value: "", label: "Slate's own" })
            options: [own].concat(TablerIcons.options)
            search: text => TablerIcons.findOptions(text, own)
            value: Config.s.barControlIcon
            onPicked: v => Config.s.barControlIcon = v
            Component.onCompleted: TablerIcons.want()
        }
    }
    GroupLabel { text: "Position & behavior" }
    Group {
        SettingRow {
            label: "Position"
            settingKey: "barPosition"
            defaultText: { const d = Config.defaultOf("barPosition"); return d.charAt(0).toUpperCase() + d.slice(1); }
            detail: "Click an edge. The dock is at the " + Config.s.dockPosition + "; if you pick its edge, it moves to the opposite one. On the left or right, the status icons drop their text and the window title turns to run along the bar"
            EdgePicker { accent: win.accent; bar: true; edge: Config.s.barPosition; onPicked: e => Config.moveBar(e) }
        }
        Separator {}
        SettingRow {
            label: "Style"
            settingKey: "barStyle"
            detail: "Attached runs edge to edge, curving into the screen. Floating sits in from the edges with space all round, rounded on every corner"
            SegmentedChoice {
                options: [{ value: "attached", label: "Attached" }, { value: "floating", label: "Floating" }]
                value: Config.s.barStyle === "floating" ? "floating" : "attached"
                onPicked: v => Config.s.barStyle = v
            }
        }
        Separator {}
        ToggleSetting {
            label: "Auto-hide"
            detail: "Slides the bar out of your way when a single window fills the screen; it comes back when you switch workspace or reach for the bar's edge"
            key: "barAutoHide"
        }
        Separator {}
        ToggleSetting {
            label: "Monochrome tray icons"
            detail: "Draws the tray's app icons in one color, like the rest of the bar, even with the Colorful look on"
            key: "barTrayMono"
        }
    }
}
