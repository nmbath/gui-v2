/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

// The installer's logo, or icon, in its own colors. Its implicit size is as large as fits in
// maximumWidth by maximumHeight, but not larger than the image. The image is made for a dark
// background, so in the Light color scheme its lightness is inverted, which keeps its colors but
// makes it readable on a light background.
Item {
	id: root

	required property real maximumWidth
	required property real maximumHeight
	property alias source: image.source
	readonly property alias status: image.status

	implicitWidth: image.width
	implicitHeight: image.height

	layer.enabled: Theme.colorScheme === Theme.Light
	layer.effect: ShaderEffect {
		// The layer sets this to the logo as drawn, for the shader to read.
		property variant source

		fragmentShader: "qrc:/components/shaders/invertlightness.frag.qsb"
	}

	Image {
		id: image

		// The aspect ratio of the image as loaded, not of the size set below.
		readonly property real aspectRatio: implicitHeight > 0 ? implicitWidth / implicitHeight : 1

		anchors.centerIn: parent
		height: Math.min(root.maximumHeight, root.maximumWidth / aspectRatio, implicitHeight)
		width: height * aspectRatio
		// An SVG image is loaded at this height, so that it stays sharp. A PNG image that is
		// taller is scaled down to this height as it is loaded, and a shorter one is not scaled.
		// The fill mode must stay Image.Stretch: with Image.PreserveAspectFit, a shorter PNG image
		// would also be scaled up to this height.
		sourceSize.height: root.maximumHeight
	}
}
