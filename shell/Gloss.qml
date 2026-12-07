// A glossy sheen for glass (Settings → Appearance → Glass → Gloss): light catching the top of
// a shape, fading out towards its middle, with a faint bright line along the top edge. Put it
// inside a rounded shape, over its fill and under its contents:
//   Gloss { radius: parent.radius }
// A shape with one corner unlike the others (a chat bubble) says so here too, and the sheen
// follows it:  Gloss { radius: parent.radius; bottomLeftRadius: parent.bottomLeftRadius }
// It only shows with glass on (and Gloss switched on).

import QtQuick

Rectangle {
    id: g
    property real strength: 1
    // How much sheen, 0 to 2: Settings → Appearance → Windows → Gloss to start with; what's on the
    // menu bar sets the bar's (Config.barGlossAmount), and the dock's the dock's
    property real amount: Config.glossAmount
    // Take the wallpaper's colour hint as on glass, for a shape whose fill isn't its parent's
    // colour (an app icon's tile)
    property bool glassHint: false
    // A bold glossy band over the top half, its lower edge curving (dipping lowest in the
    // middle, like the top of a wide ellipse), rather than the gentle fade tall shapes
    // otherwise get: for things that should look most like glass, like notifications
    property bool band: false
    // The colour the sheen takes a hint of, in place of the fill's or the wallpaper's (an app
    // icon's tile in its own colour: IconGloss); transparent: as usual
    property color hintFrom: "transparent"
    anchors.fill: parent
    // Present whenever gloss is on (faded out at 0 opacity when not shown, which Qt skips
    // drawing). Its edge and band are one shader each, with no offscreen layers to keep
    visible: Config.glassAllowed && amount > 0
    color: "transparent"
    // Hover highlights set opacity to show it while pointed at: it fades in and out in step
    // with their colour (appearing at once, the top half showed before the rest)
    Behavior on opacity { NumberAnimation { duration: Config.ms(100) } }
    // Stronger on light colours (an accent-filled selection), where a faint white sheen
    // barely shows; as it is on dark ones
    readonly property real boost: {
        const c = parent ? parent.color : undefined;
        if (c === undefined || c.a < 0.5) return 1;
        return 1 + 6 * Math.max(0, c.hslLightness - 0.4);
    }
    readonly property real a: Math.min(0.85, (Config.s.lightMode ? 0.35 : 0.13) * strength * g.amount * boost * tinted * (onFill ? 2 : 1))
    // A coloured sheen is a little stronger, so its colour shows rather than reading as grey
    readonly property real tinted: hintAmount > 0 ? 1.35 : 1
    // On a coloured fill: an accent-filled selection, a space's colour. Goes by how much colour
    // shows (chroma), not saturation: the dark and light surfaces tinted by the wallpaper (Tint
    // boldness) are highly saturated by the numbers but still read as grey, and counted as
    // coloured they lent the sheen their own dull colour
    readonly property bool coloured: {
        const c = parent ? parent.color : undefined;
        return !glassHint && c !== undefined && c.a >= 0.5
            && c.hslSaturation * (1 - Math.abs(2 * c.hslLightness - 1)) > 0.2;
    }
    // The sheen's colour: light, with a hint of what it's on. A coloured fill lends its colour;
    // anything else (frosted glass, the dock, a grey button) the wallpaper's, as the scene
    // showing through, like the bar's capsules
    readonly property color hint: {
        if (hintFrom.a > 0) return hintFrom;
        if (coloured) return parent.color;
        // The wallpaper's vivid colour (the one an accent from the wallpaper uses); its
        // overall tone averages the whole picture and came out too grey
        const t = Config.wallpaperAccent || Config.wallpaperTone;
        return t ? Qt.color(t) : "white";
    }
    // Settings → Glass → Gloss colour. On a coloured fill at most 40% of it, so the sheen stays
    // a lighter tint of the fill (at full strength it was the fill's own colour, and vanished)
    readonly property bool onFill: coloured || hintFrom.a > 0
    // Light frosted glass (light mode, not on a coloured fill): the sheen stays close to white,
    // since a sheen in the wallpaper's colour vanished into the tinted surface beneath it
    readonly property bool lightFrost: Config.s.lightMode && !onFill
    readonly property real hintAmount: hint.hslSaturation > 0.05 ? Config.glossTint * (onFill ? 0.4 : lightFrost ? 0.25 : 1) : 0
    readonly property color sheen: Qt.rgba(1 - hintAmount + hint.r * hintAmount, 1 - hintAmount + hint.g * hintAmount,
                                           1 - hintAmount + hint.b * hintAmount, 1)
    // Taller than a bar capsule (a quick toggle, say): the shine and shade there are softer and
    // blend smoothly into each other, rather than the short shapes' crisper bands. Something
    // that changes size (the dock's magnified tiles) sets it, so its look doesn't flip as it grows
    property bool tall: height > 32 && !band
    // The shape's corners as the shader takes them: top left, top right, bottom right, bottom left
    readonly property vector4d cornerRadii: Qt.vector4d(topLeftRadius, topRightRadius, bottomRightRadius, bottomLeftRadius)
    gradient: Gradient {
        // Tall shapes: a gentler shine fading smoothly over the top half, with no band edge (a
        // bright band, a flat middle and a dark band made them look like three-tone tubes)
        // (none with band: the curved shine below takes its place)
        GradientStop { position: 0.0; color: Qt.rgba(g.sheen.r, g.sheen.g, g.sheen.b, g.band ? 0 : g.a * (g.tall ? 0.75 : 1)) }
        GradientStop { position: g.tall ? 0.18 : 0.5; color: Qt.rgba(g.sheen.r, g.sheen.g, g.sheen.b, g.band ? 0 : g.a * (g.tall ? 0.3 : 0.25)) }
        GradientStop { position: g.tall ? 0.5 : 0.55; color: "transparent" }
        GradientStop { position: 1.0; color: "transparent" }
    }
    // band: the shine as the top of a wide ellipse, so its lower edge curves, kept inside the
    // shape's rounded corners. The ellipse is 1.6× the shape's width and 1.4× its height, its
    // lowest point just past the middle (55%); bright down to the shape's top edge, then fading
    // towards the curve. Drawn by shaders/gloss.frag from the shape's outline, no layers
    // (Only built for a band: as plain bindings in every Gloss, they were re-run while rows on
    // the login screen were taken down, logging "Unable to assign [undefined]")
    Loader {
        anchors.fill: parent
        active: g.band
        sourceComponent: Component {
            ShaderEffect {
                readonly property real across: g.width * 1.6
                readonly property real down: g.height * 1.4
                readonly property vector4d rimColour: Qt.vector4d(0, 0, 0, 0)
                readonly property vector4d rimColour2: Qt.vector4d(0, 0, 0, 0)
                readonly property vector4d radii: g.cornerRadii
                readonly property vector4d radii2: g.cornerRadii
                readonly property vector4d bandColour: Qt.vector4d(g.sheen.r, g.sheen.g, g.sheen.b, g.a)
                // The ellipse (its circle squashed from the top), and where the shape's top
                // falls down it
                readonly property vector4d bandShape: Qt.vector4d(across, down, (down - g.height * 0.55) / Math.max(1, down), g.height * 0.55)
                readonly property size size: Qt.size(width, height)
                readonly property real fadeTo: 0
                readonly property real rimOn: 0
                readonly property real bandRound: Config.corner(across / 2)
                fragmentShader: Qt.resolvedUrl("shaders/gloss.frag.qsb")
            }
        }
    }
    // On a coloured fill, a soft shade along the bottom too: with the shine on top it reads as a
    // rounded, glossy surface rather than a flat one (Gloss sets how strong). Light frosted glass
    // gets a fainter one, for the same depth
    Rectangle {
        anchors.fill: parent
        topLeftRadius: g.topLeftRadius; topRightRadius: g.topRightRadius; bottomLeftRadius: g.bottomLeftRadius; bottomRightRadius: g.bottomRightRadius
        visible: g.onFill || g.lightFrost
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            // Tall shapes: from just past the middle, and softer, to meet the shine with no flat band
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, (g.tall ? 0.7 : 1) * (g.onFill ? Math.min(0.35, 0.3 * g.amount) : Math.min(0.14, 0.18 * g.amount))) }
        }
    }
    // The bright edge: the shape's own rounded outline, so it bends around the top corners,
    // fading out a little way down the sides. Drawn by shaders/gloss.frag in one pass, with no
    // offscreen layers (they stayed allocated while a sheen was hidden, and were made again
    // every frame on the dock's magnifying icons)
    ShaderEffect {
        anchors.fill: parent
        // Light mode: the outermost line is a darker one, so the shape's top edge is defined
        // rather than its sheen running off into the light background (the bright line
        // moves just inside it)
        // (faint on frosted glass, a little stronger on coloured fills)
        readonly property vector4d rimColour: Config.s.lightMode
            ? Qt.vector4d(0, 0, 0, g.onFill ? Math.min(0.034, 0.0375 * g.amount) : Math.min(0.035, 0.045 * g.amount))
            // Crisper on light frosted glass, where a faint white edge didn't show
            : Qt.vector4d(g.sheen.r, g.sheen.g, g.sheen.b, Math.min(1, g.a * 1.6))
        readonly property vector4d rimColour2: Config.s.lightMode
            ? Qt.vector4d(g.sheen.r, g.sheen.g, g.sheen.b, Math.min(1, g.a * (g.lightFrost ? 3 : 1.6)))
            : Qt.vector4d(0, 0, 0, 0)
        readonly property vector4d radii: g.cornerRadii
        readonly property vector4d radii2: Qt.vector4d(Config.corner(Math.max(0, g.topLeftRadius - 1)), Config.corner(Math.max(0, g.topRightRadius - 1)),
                                                       Config.corner(Math.max(0, g.bottomRightRadius - 1)), Config.corner(Math.max(0, g.bottomLeftRadius - 1)))
        readonly property vector4d bandColour: Qt.vector4d(0, 0, 0, 0)
        readonly property vector4d bandShape: Qt.vector4d(0, 0, 0, 0)
        readonly property size size: Qt.size(width, height)
        // Solid across the top and round the corners, gone by just past them
        readonly property real fadeTo: Math.min(0.6, (Math.max(g.radius, 4) + 6) / Math.max(1, height))
        readonly property real rimOn: 1
        readonly property real bandRound: 0
        fragmentShader: Qt.resolvedUrl("shaders/gloss.frag.qsb")
    }
}
