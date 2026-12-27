import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../components"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Weather"
    implicitWidth: 860
    implicitHeight: 620

    onShownChanged: {
        if (shown) {
            WeatherService.subscribe()
        } else {
            WeatherService.release()
        }
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            // -1 = Auto (matches live weather), 0..6 = manual shader preview override
            property int shaderOverride: -1
            property int nightOverride: -1 // -1 = Auto, 0 = Day, 1 = Night
            property real animTime: 0.0
            property bool citiesDrawerOpen: false

            readonly property int activeShaderCond: page.shaderOverride >= 0
                ? page.shaderOverride
                : WeatherService.shaderCondition
            readonly property real activeIsNight: page.nightOverride >= 0
                ? page.nightOverride
                : (WeatherService.isNight ? 1.0 : 0.0)

            NumberAnimation on animTime {
                from: 0
                to: 3600
                duration: 3600000
                loops: Animation.Infinite
                running: root.visible
            }

            // ── FULL-BLEED GLSL WEATHER SHADER BACKGROUND ───────────────
            ClippingRectangle {
                anchors.fill: parent
                radius: root.hasHyprbar ? 0 : Theme.radiusLarge
                color: "#0b1528"

                ShaderEffect {
                    id: weatherShader
                    anchors.fill: parent

                    property real uTime: page.animTime
                    property real uCondition: page.activeShaderCond
                    property real uIsNight: page.activeIsNight
                    property real uWindSpeed: Math.max(8.0, WeatherService.wind)
                    property real uWidth: width
                    property real uHeight: height

                    fragmentShader: Qt.resolvedUrl("../shaders/weather.frag.qsb")

                    Behavior on uCondition { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                    Behavior on uIsNight { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                }
            }

            // ── FOREGROUND GLASS UI ─────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // Compact Shader Atmosphere Bar & Narrow City Toggle (no redundant logo/title/island button)
                Flow {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        visible: page.width < 700
                        height: 32
                        radius: 16
                        implicitWidth: cityBtnRow.implicitWidth + 18
                        color: page.citiesDrawerOpen ? Qt.alpha("#ffffff", 0.90) : Qt.alpha("#090d16", 0.52)

                        RowLayout {
                            id: cityBtnRow
                            anchors.centerIn: parent
                            spacing: 5
                            Text {
                                text: "󰍎"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: page.citiesDrawerOpen ? "#0a1020" : "#ffffff"
                            }
                            Text {
                                text: "Cities"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: page.citiesDrawerOpen ? "#0a1020" : "#ffffff"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.citiesDrawerOpen = !page.citiesDrawerOpen
                        }
                    }

                    // Shader Condition Preview Pills (Auto Live + Weather states)
                    Rectangle {
                        height: 32
                        radius: 16
                        color: Qt.alpha("#090d16", 0.48)
                        implicitWidth: Math.min(parent.width, shaderRow.implicitWidth + 10)

                        Flow {
                            id: shaderRow
                            anchors.centerIn: parent
                            spacing: 2

                            Repeater {
                                model: [
                                    { label: "Live", cond: -1, night: -1, icon: "󰑐" },
                                    { label: "Sunny", cond: 0, night: 0, icon: "󰖨" },
                                    { label: "Clouds", cond: 1, night: 0, icon: "󰖕" },
                                    { label: "Rain", cond: 3, night: 0, icon: "󰖖" },
                                    { label: "Storm", cond: 4, night: 1, icon: "󰙾" },
                                    { label: "Snow", cond: 5, night: 0, icon: "󰼶" },
                                    { label: "Fog", cond: 6, night: 0, icon: "󰖑" },
                                    { label: "Night", cond: 0, night: 1, icon: "󰖔" }
                                ]

                                Rectangle {
                                    required property var modelData
                                    height: 26
                                    radius: 13
                                    implicitWidth: shLbl.implicitWidth + 14
                                    readonly property bool selected: page.shaderOverride === modelData.cond
                                        && page.nightOverride === modelData.night
                                    color: selected ? Qt.alpha("#ffffff", 0.92) : (shHov.containsMouse ? Qt.alpha("#ffffff", 0.14) : "transparent")
                                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                    Text {
                                        id: shLbl
                                        anchors.centerIn: parent
                                        text: page.width < 600 ? parent.modelData.icon : `${parent.modelData.icon} ${parent.modelData.label}`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: parent.selected ? Font.Bold : Font.Medium
                                        color: parent.selected ? "#0a1020" : "#ffffff"
                                    }

                                    MouseArea {
                                        id: shHov
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            page.shaderOverride = parent.modelData.cond
                                            page.nightOverride = parent.modelData.night
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── MAIN BODY: LOCATIONS SIDEBAR + FORECAST CONTENT ─────────
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14

                    // Left Sidebar: Saved Cities & Search
                    Rectangle {
                        visible: page.width >= 700 || page.citiesDrawerOpen
                        Layout.preferredWidth: page.width < 700 ? Math.min(220, page.width * 0.44) : Math.min(225, Math.max(185, page.width * 0.22))
                        Layout.fillHeight: true
                        radius: 18
                        color: Qt.alpha("#080d18", 0.44)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            Text {
                                text: "LOCATIONS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Qt.alpha("#ffffff", 0.7)
                            }

                            // Add City Input
                            Rectangle {
                                Layout.fillWidth: true
                                height: 34
                                radius: 12
                                color: cityInput.activeFocus ? Qt.alpha("#ffffff", 0.20) : Qt.alpha("#ffffff", 0.12)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    Text {
                                        text: "󰍉"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: Qt.alpha("#ffffff", 0.75)
                                    }

                                    TextInput {
                                        id: cityInput
                                        Layout.fillWidth: true
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: "#ffffff"
                                        clip: true
                                        onAccepted: {
                                            if (text.trim() !== "") {
                                                WeatherService.addSavedPlace(text.trim())
                                                text = ""
                                            }
                                        }

                                        Text {
                                            anchors.fill: parent
                                            visible: !parent.text && !parent.activeFocus
                                            text: "Add city (Enter)…"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Qt.alpha("#ffffff", 0.55)
                                        }
                                    }
                                }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 8
                                model: WeatherService.savedPlaces

                                delegate: Rectangle {
                                    required property string modelData
                                    width: ListView.view.width
                                    height: 54
                                    radius: 14
                                    readonly property bool activePlace: SettingsService.weatherPlace.trim() === modelData
                                    color: activePlace
                                        ? Qt.alpha("#ffffff", 0.24)
                                        : (locMouse.containsMouse ? Qt.alpha("#ffffff", 0.14) : Qt.alpha("#ffffff", 0.08))

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 8

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            RowLayout {
                                                spacing: 5
                                                Text {
                                                    visible: modelData === ""
                                                    text: "󰍎"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    color: "#ffffff"
                                                }
                                                Text {
                                                    text: modelData === ""
                                                        ? (activePlace && WeatherService.place !== "" ? WeatherService.place : "Current Location")
                                                        : modelData
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.Bold
                                                    color: "#ffffff"
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Text {
                                                text: modelData === ""
                                                    ? "Auto IP Location"
                                                    : (activePlace ? WeatherService.description : "Click to view")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                color: Qt.alpha("#ffffff", 0.72)
                                            }
                                        }

                                        Text {
                                            visible: activePlace && WeatherService.available
                                            text: `${WeatherService.temperature}°`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 18
                                            font.weight: Font.Bold
                                            color: "#ffffff"
                                        }
                                    }

                                    MouseArea {
                                        id: locMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: WeatherService.selectPlace(modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Right Scrollable Forecast & Details Column
                    Flickable {
                        id: mainFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: width
                        contentHeight: forecastCol.implicitHeight + 12
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: forecastCol
                            width: mainFlick.width
                            spacing: 14

                            // ── 1. HERO CURRENT WEATHER BANNER ──────────────
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 162
                                radius: 22
                                color: Qt.alpha("#080d18", 0.36)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 22
                                    spacing: 20

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                text: "󰍎"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 16
                                                color: "#ffffff"
                                            }
                                            Text {
                                                text: WeatherService.place !== "" ? WeatherService.place : "Locating…"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 26
                                                font.weight: Font.Bold
                                                color: "#ffffff"
                                            }
                                            Text {
                                                visible: WeatherService.region !== ""
                                                text: `· ${WeatherService.region}`
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 15
                                                color: Qt.alpha("#ffffff", 0.78)
                                            }
                                        }

                                        RowLayout {
                                            spacing: 12
                                            Text {
                                                text: WeatherService.glyph !== "" ? WeatherService.glyph : "󰖨"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 28
                                                color: "#ffffff"
                                            }
                                            Text {
                                                text: WeatherService.description !== "" ? WeatherService.description : "Clear Sky"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 18
                                                font.weight: Font.DemiBold
                                                color: "#ffffff"
                                            }
                                        }

                                        Text {
                                            text: `Feels like ${WeatherService.feelsLike}°C  ·  High ${WeatherService.high}°  ·  Low ${WeatherService.low}°`
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Qt.alpha("#ffffff", 0.82)
                                        }
                                    }

                                    Text {
                                        text: `${WeatherService.temperature}°`
                                        font.family: Theme.fontMono
                                        font.pixelSize: 72
                                        font.weight: Font.Bold
                                        color: "#ffffff"
                                    }
                                }
                            }

                            // ── 2. HOURLY FORECAST STRIP (24 HOURS) ─────────
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 146
                                radius: 20
                                color: Qt.alpha("#080d18", 0.42)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Text {
                                        text: "󰥔  HOURLY FORECAST"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Qt.alpha("#ffffff", 0.75)
                                    }

                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        orientation: ListView.Horizontal
                                        spacing: 10
                                        clip: true
                                        model: (WeatherService.hourly || []).slice(0, 24)

                                        delegate: Rectangle {
                                            required property var modelData
                                            required property int index
                                            width: 68
                                            height: ListView.view.height
                                            radius: 14
                                            color: index === 0 ? Qt.alpha("#ffffff", 0.24) : Qt.alpha("#ffffff", 0.08)

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                spacing: 2

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: index === 0 ? "Now" : (modelData.timeLabel || `${modelData.hour}:00`)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    font.weight: index === 0 ? Font.Bold : Font.Medium
                                                    color: "#ffffff"
                                                }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: modelData.glyph || "󰖨"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 20
                                                    color: "#ffffff"
                                                }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    visible: (modelData.rain || 0) > 0
                                                    text: `${modelData.rain}%`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: "#7dd3fc"
                                                }

                                                Text {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    text: `${modelData.temperature}°`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 14
                                                    font.weight: Font.Bold
                                                    color: "#ffffff"
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ── 3. 7-DAY FORECAST + 6 DETAIL BENTO CARDS ────
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                // Left: 7-Day Forecast Card
                                Rectangle {
                                    Layout.preferredWidth: Math.min(380, Math.max(280, mainFlick.width * 0.46))
                                    Layout.fillHeight: true
                                    implicitHeight: 310
                                    radius: 20
                                    color: Qt.alpha("#080d18", 0.42)

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8

                                        Text {
                                            text: "󰃭  7-DAY FORECAST"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: Qt.alpha("#ffffff", 0.75)
                                        }

                                        Repeater {
                                            model: WeatherService.daily || []

                                            RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 32
                                                spacing: 8

                                                Text {
                                                    Layout.preferredWidth: 88
                                                    text: modelData.dayName
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: "#ffffff"
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    text: modelData.glyph || "󰖨"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 17
                                                    color: "#ffffff"
                                                }

                                                Text {
                                                    Layout.preferredWidth: 34
                                                    text: (modelData.rainChance || 0) > 10 ? `${modelData.rainChance}%` : ""
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: "#7dd3fc"
                                                }

                                                Text {
                                                    Layout.preferredWidth: 28
                                                    horizontalAlignment: Text.AlignRight
                                                    text: `${modelData.low}°`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    color: Qt.alpha("#ffffff", 0.68)
                                                }

                                                // Temperature range bar
                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    height: 6
                                                    radius: 3
                                                    color: Qt.alpha("#ffffff", 0.16)

                                                    Rectangle {
                                                        anchors.fill: parent
                                                        radius: 3
                                                        gradient: Gradient {
                                                            orientation: Gradient.Horizontal
                                                            GradientStop { position: 0.0; color: "#38bdf8" }
                                                            GradientStop { position: 1.0; color: "#fbbf24" }
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.preferredWidth: 28
                                                    horizontalAlignment: Text.AlignRight
                                                    text: `${modelData.high}°`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 12
                                                    font.weight: Font.Bold
                                                    color: "#ffffff"
                                                }
                                            }
                                        }
                                    }
                                }

                                // Right: 6 Atmospheric Detail Cards (3x2 Grid)
                                GridLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    columns: 2
                                    rowSpacing: 10
                                    columnSpacing: 10

                                    Repeater {
                                        model: [
                                            {
                                                title: "UV INDEX",
                                                icon: "󰖨",
                                                value: `${WeatherService.uvIndex}`,
                                                sub: WeatherService.uvIndex < 3 ? "Low · No protection needed"
                                                    : (WeatherService.uvIndex < 6 ? "Moderate · Seek shade midday" : "High · Use sun protection")
                                            },
                                            {
                                                title: "WIND & GUSTS",
                                                icon: "󰖝",
                                                value: `${WeatherService.wind} km/h ${WeatherService.windDir}`,
                                                sub: `Gusts up to ${WeatherService.windGusts} km/h (${WeatherService.windDeg}°)`
                                            },
                                            {
                                                title: "HUMIDITY",
                                                icon: "󰖎",
                                                value: `${WeatherService.humidity}%`,
                                                sub: `Dew point is ${WeatherService.dewPoint}°C right now`
                                            },
                                            {
                                                title: "VISIBILITY",
                                                icon: "󰈈",
                                                value: `${WeatherService.visibilityKm} km`,
                                                sub: WeatherService.visibilityKm >= 10 ? "Perfectly clear horizon" : "Reduced atmospheric clarity"
                                            },
                                            {
                                                title: "PRESSURE",
                                                icon: "󰀝",
                                                value: `${WeatherService.pressureHpa} hPa`,
                                                sub: WeatherService.pressureHpa >= 1013 ? "High pressure system" : "Low pressure system"
                                            },
                                            {
                                                title: "SUNRISE & SUNSET",
                                                icon: "󰖜",
                                                value: `↑ ${WeatherService.sunrise}`,
                                                sub: `Sunset ↓ ${WeatherService.sunset} local time`
                                            }
                                        ]

                                        Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            implicitHeight: 96
                                            radius: 18
                                            color: Qt.alpha("#080d18", 0.42)

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 4

                                                RowLayout {
                                                    spacing: 6
                                                    Text {
                                                        text: modelData.icon
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 13
                                                        color: Qt.alpha("#ffffff", 0.72)
                                                    }
                                                    Text {
                                                        text: modelData.title
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: Qt.alpha("#ffffff", 0.72)
                                                    }
                                                }

                                                Text {
                                                    text: modelData.value
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 20
                                                    font.weight: Font.Bold
                                                    color: "#ffffff"
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: modelData.sub
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Qt.alpha("#ffffff", 0.75)
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
