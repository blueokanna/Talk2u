package com.blue.talk2u

import org.junit.Assert.*
import org.junit.Test

class FaceGeometryTest {
    @Test fun sensorCoordinatesRotateThenMirrorAroundDisplayCentre() {
        for ((degrees, expected) in mapOf(0 to (.75 to .375), 90 to (.375 to .25),
            180 to (.25 to .625), 270 to (.625 to .75))) {
            val face = mirroredFace(.125, .25, .375, .5, degrees)!!
            assertEquals(expected.first, face.getValue("centerX"), 1e-9)
            assertEquals(expected.second, face.getValue("centerY"), 1e-9)
            assertEquals(.0625, face.getValue("area"), 1e-9)
        }
    }

    @Test fun crossingFrameEdgeUsesVisibleBoundsAndArea() {
        val cropped = mirroredFace(-.5, 0.0, .5, 1.5, 0)!!
        assertEquals(.75, cropped.getValue("centerX"), 0.0)
        assertEquals(.5, cropped.getValue("area"), 0.0)
        assertNull(mirroredFace(1.25, 0.0, 2.0, 1.0, 90))
    }
}
