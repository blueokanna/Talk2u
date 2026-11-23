package com.blue.talk2u

import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class CompanionContactsTest {
    @Test fun quietHoursCarryTheSameReminderToLocalMorning() {
        val morning = ZonedDateTime.parse("2026-11-23T08:00:00+08:00[Asia/Shanghai]")
        for (offset in listOf(-10L, -8L, -1L, 0L)) {
            val due = morning.plusHours(offset)
            assertEquals(morning, CompanionContacts.allowed(due, true))
            assertEquals(due, CompanionContacts.allowed(due, false))
        }
        val evening = morning.plusHours(13).plusMinutes(59)
        assertEquals(evening, CompanionContacts.allowed(evening, true))
    }
}
