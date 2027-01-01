/*
    LiberalisOS splash screen (KSplash, Plasma 6).
    Liberalis lockup centred on #151515 with a three-dot busy indicator.
    Based on the structure of KDE's Breeze splash (GPL-2.0-or-later).
*/

pragma ComponentBehavior: Bound

import QtQuick
import org.kde.kirigami as Kirigami

Rectangle {
    id: root
    color: "#151515"

    // Set by ksplashqml: 1..5 as the session starts up.
    property int stage

    onStageChanged: {
        if (stage == 2) {
            introAnimation.running = true;
        } else if (stage == 5) {
            introAnimation.target = busyIndicator;
            introAnimation.from = 1;
            introAnimation.to = 0;
            introAnimation.running = true;
        }
    }

    Item {
        id: content
        anchors.fill: parent
        opacity: 0

        Image {
            id: logo
            anchors.centerIn: parent
            width: Math.min(parent.width * 0.4, Kirigami.Units.gridUnit * 24)
            height: width * sourceSize.height / Math.max(1, sourceSize.width)
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            smooth: true
            source: "images/lockup.png"
        }

        Row {
            id: busyIndicator
            readonly property real dot: Kirigami.Units.gridUnit * 0.6
            spacing: dot
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - (parent.height - (logo.y + logo.height)) / 2 - height / 2

            Repeater {
                model: 3
                Rectangle {
                    id: dotItem
                    required property int index
                    width: busyIndicator.dot
                    height: width
                    radius: width / 2
                    color: "#E0218A"
                    opacity: 0.25

                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        // Static dots when the user disabled animations
                        running: Kirigami.Units.longDuration > 1
                        PauseAnimation { duration: dotItem.index * 200 }
                        NumberAnimation { from: 0.25; to: 1; duration: 400; easing.type: Easing.InOutQuad }
                        NumberAnimation { from: 1; to: 0.25; duration: 400; easing.type: Easing.InOutQuad }
                        PauseAnimation { duration: (2 - dotItem.index) * 200 }
                    }
                }
            }
        }
    }

    OpacityAnimator {
        id: introAnimation
        running: false
        target: content
        from: 0
        to: 1
        duration: Kirigami.Units.veryLongDuration * 2
        easing.type: Easing.InOutQuad
    }
}
