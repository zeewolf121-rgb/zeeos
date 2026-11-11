// SPDX-License-Identifier: GPL-3.0-or-later
// ZeeOS first-run wizard UI (ADR-0014). Plain QtQuick Controls, run by `qml` (qt6-qtdeclarative).
// It only collects choices: on Finish or Skip it PUTs a preset file to the file:// URL that zee-firstrun
// passes as the last command-line argument (QML_XHR_ALLOW_FILE_WRITE=1), then quits. zee-firstrun applies it.
// English only (ADR-0009). Not exercised in a guest yet: desktop/firstrun/selftest.sh covers the driver only.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: win
    visible: true
    width: 640
    height: 480
    title: "ZeeOS Setup"

    property string layoutMode: "hybrid"
    property string theme: "light"
    property string accent: "#3d7ae0"
    property string privacy: "default"
    readonly property var accents: ["#3d7ae0", "#2fa36b", "#e08a1e", "#d6455d", "#8a5cd6", "#4a5568"]
    readonly property var pageTitles: ["Welcome", "Layout", "Appearance", "Privacy", "All set"]

    // Output URL: the last argument that starts with file://.
    function outUrl() {
        var a = Qt.application.arguments
        for (var i = a.length - 1; i >= 0; i--)
            if (String(a[i]).indexOf("file://") === 0) return a[i]
        return ""
    }
    function write(body) {
        var url = outUrl()
        if (url === "") { console.log("zee-firstrun: no output URL"); Qt.quit(); return }
        var x = new XMLHttpRequest()
        x.open("PUT", url, false)
        x.send(body)
        Qt.quit()
    }
    function finish() {
        write("layout=" + layoutMode + "\ntheme=" + theme + "\naccent=" + accent + "\nprivacy=" + privacy + "\n")
    }
    function skip() { write("skip=true\n") }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        Label { text: win.pageTitles[pages.currentIndex]; font.pixelSize: 24; font.bold: true }

        StackLayout {
            id: pages
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Welcome
            ColumnLayout {
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Welcome to ZeeOS. Four quick choices make the desktop yours. You can change all of them later in Settings, and rerun this from \"ZeeOS Setup\" in the launcher."
                }
            }

            // Layout mode
            ColumnLayout {
                Repeater {
                    model: [
                        { id: "windows", name: "Windows", text: "One bottom panel with the launcher at the left." },
                        { id: "mac", name: "Mac", text: "Top bar with global menu and a floating dock." },
                        { id: "hybrid", name: "Hybrid (default)", text: "Top bar with global menu and a floating bottom panel." }
                    ]
                    RadioButton {
                        text: modelData.name + ": " + modelData.text
                        checked: win.layoutMode === modelData.id
                        onClicked: win.layoutMode = modelData.id
                    }
                }
            }

            // Appearance
            ColumnLayout {
                Repeater {
                    model: [
                        { id: "light", name: "Light" },
                        { id: "dark", name: "Dark" },
                        { id: "auto", name: "Automatic (follows Night Light times)" }
                    ]
                    RadioButton {
                        text: modelData.name
                        checked: win.theme === modelData.id
                        onClicked: win.theme = modelData.id
                    }
                }
                Label { text: "Accent colour" }
                RowLayout {
                    Repeater {
                        model: win.accents
                        Rectangle {
                            width: 36; height: 36; radius: 18
                            color: modelData
                            border.width: win.accent === modelData ? 4 : 1
                            border.color: palette.windowText
                            MouseArea { anchors.fill: parent; onClicked: win.accent = modelData }
                        }
                    }
                }
            }

            // Privacy
            ColumnLayout {
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "ZeeOS sends nothing about you by default. Feedback reporting and location for Night Light stay off. Automatic security updates are a system setting: see Discover or System Settings."
                }
                RadioButton {
                    text: "Default: remember recent files and apps, and show suggestions from history in search"
                    checked: win.privacy === "default"
                    onClicked: win.privacy = "default"
                }
                RadioButton {
                    text: "Strict: remember nothing and show no history suggestions"
                    checked: win.privacy === "strict"
                    onClicked: win.privacy = "strict"
                }
            }

            // Done
            ColumnLayout {
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: "Layout: " + win.layoutMode + "\nTheme: " + win.theme + "\nAccent: " + win.accent + "\nPrivacy: " + win.privacy
                }
            }
        }

        RowLayout {
            Button { text: "Skip"; onClicked: win.skip() }
            Item { Layout.fillWidth: true }
            Button { text: "Back"; enabled: pages.currentIndex > 0; onClicked: pages.currentIndex-- }
            Button {
                text: pages.currentIndex === pages.count - 1 ? "Finish" : "Next"
                highlighted: true
                onClicked: pages.currentIndex === pages.count - 1 ? win.finish() : pages.currentIndex++
            }
        }
    }
}
