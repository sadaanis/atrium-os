// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   G L O B A L   T H E M E   I S L A N D   R O W                          │
// │   limits dark/light global theme override to the island while apps adapt │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick

import "../theme"
import "../services"
import "../components"

SettingRow {
    id: root

    label: Tr.t("Only apply global theme to island")
    reading: SettingsService.globalThemeIslandOnly
        ? Tr.t("Dark or Light applies to the island only; apps stay adaptive")
        : Tr.t("Global theme applies to both the island and apps")

    ToggleSwitch {
        checked: SettingsService.globalThemeIslandOnly
        onToggled: checked => SettingsService.set("globalThemeIslandOnly", checked)
    }
}
