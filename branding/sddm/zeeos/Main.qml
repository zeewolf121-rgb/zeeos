// SPDX-FileCopyrightText: 2026 ZeeOS contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// ZeeOS SDDM greeter: QML only (Qt 6), English strings only (ADR-0009).
import QtQuick
import QtQuick.Controls

Rectangle {
    id: root
    width: 1280
    height: 720
    color: "#101318"

    readonly property bool isDark: {
        var m = config.mode || "dark"
        if (m === "auto") {
            var h = new Date().getHours()
            return h < 7 || h >= 19
        }
        return m !== "light"
    }
    readonly property color accent: config.accent || "#3D7AE0"
    readonly property color fg: isDark ? "#F2F4F7" : "#1E2229"
    readonly property color card: isDark ? "#CC171A20" : "#CCFFFFFF"
    readonly property color field: isDark ? "#26FFFFFF" : "#14000000"
    property string failure: ""
    property string selectedUser: userModel.lastUser

    Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        source: "file://" + (root.isDark ? config.wallpaperDark : config.wallpaperLight)
        asynchronous: true
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.failure = "Wrong username or password."
            password.text = ""
            password.forceActiveFocus()
        }
        function onLoginSucceeded() { root.failure = "" }
    }

    Rectangle {
        anchors.centerIn: parent
        width: 360
        height: col.implicitHeight + 56
        radius: 18
        color: root.card
        border.width: 1
        border.color: root.isDark ? "#33FFFFFF" : "#1F000000"

        Column {
            id: col
            anchors.centerIn: parent
            width: parent.width - 56
            spacing: 14

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "file://" + config.logo
                sourceSize.height: 72
                height: 72
                fillMode: Image.PreserveAspectFit
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "ZeeOS"
                color: root.fg
                font.pixelSize: 22
                font.weight: Font.DemiBold
            }

            // Account chips: only when the system has users (none on a fresh image).
            Flow {
                visible: userModel.count > 0
                width: parent.width
                spacing: 8
                Repeater {
                    model: userModel
                    delegate: Rectangle {
                        width: chip.implicitWidth + 24
                        height: 30
                        radius: 15
                        color: model.name === root.selectedUser ? root.accent : root.field
                        Text {
                            id: chip
                            anchors.centerIn: parent
                            text: model.realName !== "" ? model.realName : model.name
                            color: model.name === root.selectedUser ? "#FFFFFF" : root.fg
                            font.pixelSize: 13
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                root.selectedUser = model.name
                                password.forceActiveFocus()
                            }
                        }
                    }
                }
            }

            TextField {
                id: username
                visible: userModel.count === 0
                width: parent.width
                placeholderText: "Username"
                text: root.selectedUser
                color: root.fg
                placeholderTextColor: root.isDark ? "#99F2F4F7" : "#991E2229"
                background: Rectangle { radius: 10; color: root.field }
                onAccepted: password.forceActiveFocus()
            }
            TextField {
                id: password
                width: parent.width
                placeholderText: "Password"
                echoMode: TextInput.Password
                color: root.fg
                placeholderTextColor: root.isDark ? "#99F2F4F7" : "#991E2229"
                background: Rectangle {
                    radius: 10
                    color: root.field
                    border.width: password.activeFocus ? 2 : 0
                    border.color: root.accent
                }
                focus: true
                onAccepted: login.clicked()
            }
            Text {
                visible: root.failure !== ""
                width: parent.width
                text: root.failure
                color: root.isDark ? "#FF8A80" : "#B3261E"
                font.pixelSize: 13
                wrapMode: Text.WordWrap
            }
            Button {
                id: login
                width: parent.width
                height: 40
                text: "Log in"
                contentItem: Text {
                    text: login.text
                    color: "#FFFFFF"
                    font.pixelSize: 15
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 10
                    color: login.down ? Qt.darker(root.accent, 1.2) : root.accent
                }
                onClicked: {
                    var user = userModel.count === 0 ? username.text : root.selectedUser
                    sddm.login(user, password.text, sessionModel.lastIndex)
                }
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 24
        spacing: 12
        Button {
            text: "Restart"
            visible: sddm.canReboot
            onClicked: sddm.reboot()
        }
        Button {
            text: "Shut down"
            visible: sddm.canPowerOff
            onClicked: sddm.powerOff()
        }
    }
}
