// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   G L O B A L   T H E M E   R O W                                        │
// │   dark · light · adaptive (wallpaper palette)                            │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick

import "../theme"
import "../services"
import "../components"

// Global appearance mode shown above Ground options: forces crisp dark/black,
// crisp light/white, or adapts to the wallpaper / selected palette.
SettingRow {
    id: root

    label: Tr.t("Global theme")
    reading: SettingsService.globalTheme === "light"
        ? (SettingsService.globalThemeIslandOnly
            ? Tr.t("Light island with dark ink; apps stay adaptive")
            : Tr.t("Light surfaces and dark text everywhere"))
        : (SettingsService.globalTheme === "adaptive"
            ? Tr.t("Follows the active wallpaper or curated palette")
            : (SettingsService.globalThemeIslandOnly
                ? Tr.t("Pure dark/black island; apps stay adaptive")
                : Tr.t("Pure dark/black surfaces everywhere")))

    SegmentedControl {
        current: SettingsService.globalTheme
        options: [
            { id: "dark",     label: Tr.t("Dark") },
            { id: "light",    label: Tr.t("Light") },
            { id: "adaptive", label: Tr.t("Adaptive") }
        ]
        onSelected: id => SettingsService.set("globalTheme", id)
    }
}
