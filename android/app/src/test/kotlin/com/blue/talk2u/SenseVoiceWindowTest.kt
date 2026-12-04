package com.blue.talk2u

import org.junit.Assert.assertEquals
import org.junit.Test

class SenseVoiceWindowTest {
    @Test fun onlyDecodedSpeechBecomesATranscript() {
        assertEquals("我想听许巍", speechWindowText("<|zh|>我想听许巍", "<|Speech|>"))
        assertEquals("Hello", speechWindowText("Hello", ""))
        assertEquals("", speechWindowText("background", "BGM"))
        assertEquals("", speechWindowText("<|nospeech|><|BGM|>文字", ""))
        assertEquals("", speechWindowText("<|zh|><|NEUTRAL|><|Speech|>", "Speech"))
        assertEquals("", speechWindowText("。", "Speech"))
    }
}
