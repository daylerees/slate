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
    // (see-through by these, whatever Appearance → Glass → Opacity is: each follows it until set)
    GroupLabel { text: "Glass" }
    Group {
        ToggleSetting {
            label: "Blur"
            detail: "What's behind the bar is blurred, like frosted glass. Off, you see straight through it"
            key: "barBlur"
            needsMet: Config.barSeeThrough
            needs: "Needs Background opacity below 100%"
            needsPage: "bar"; needsLabel: "Background opacity"
        }
        Separator {}
        SettingRow {
            label: "Background opacity"
            settingKey: "barOpacity"
            defaultText: "Appearance's opacity"
            detail: "How solid the bar's background is: 100% can't be seen through, lower is clearer"
            ValueSlider { per: 100; from: 0; to: 100; stepSize: 1; suffix: "%"; value: Math.round((Config.s.barOpacity < 0 ? Config.barGlassOpacity : Config.s.barOpacity) * 100); onMoved: v => Config.s.barOpacity = v / 100 }
        }
        Separator {}
        SettingRow {
            label: "Contents opacity"
            settingKey: "barItemOpacity"
            needsMet: Config.barSeeThrough
            needs: "Needs Background opacity below 100%"
            needsPage: "bar"; needsLabel: "Background opacity"
            detail: "How solid the containers on the bar are, with everything in them: their icons, text and dividers. At 0% they're gone"
            ValueSlider { per: 100; from: 0; to: 100; stepSize: 1; suffix: "%"; value: Math.round(Config.barItemOpacity * 100); onMoved: v => Config.s.barItemOpacity = v / 100 }
        }
        Separator {}
        SettingRow {
            label: "Hover opacity"
            settingKey: "barItemHoverOpacity"
            needsMet: Config.barSeeThrough
            needs: "Needs Background opacity below 100%"
            needsPage: "bar"; needsLabel: "Background opacity"
            detail: "How solid a container is while the pointer's over it, with everything in it: its icons, text, highlight and dividers"
            ValueSlider { per: 100; from: 0; to: 100; stepSize: 1; suffix: "%"; value: Math.round(Config.barItemHoverOpacity * 100); onMoved: v => Config.s.barItemHoverOpacity = v / 100 }
        }
        Separator {}
        ToggleSetting {
            label: "Panel blur"
            detail: "What's behind the panels that open from the bar is blurred. Off, you see straight through them"
            key: "barPanelBlur"
            needsMet: Config.panelSeeThrough
            needs: "Needs Panel opacity below 100%"
            needsPage: "bar"; needsLabel: "Panel opacity"
        }
        Separator {}
        SettingRow {
            label: "Panel opacity"
            settingKey: "barPanelOpacity"
            defaultText: "Appearance's opacity"
            detail: Config.s.barPanelBlur ? "How solid the panels that open from the bar are: 100% can't be seen through, lower is clearer"
                : "How solid the panels that open from the bar are. With their blur off they stay mostly solid, so they can be read: 0% is as clear as they go"
            ValueSlider { per: 100; from: 0; to: 100; stepSize: 1; suffix: "%"; value: Math.round((Config.s.barPanelOpacity < 0 ? Config.glassOpacity : Config.s.barPanelOpacity) * 100); onMoved: v => Config.s.barPanelOpacity = v / 100 }
        }
    }
}
