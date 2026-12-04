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

    @Test fun requestedPauseStillRespectsNightHours() {
        val evening = ZonedDateTime.parse("2026-11-23T21:30:00+08:00[Asia/Shanghai]")
        val resume = evening.plusHours(3)
        val morning = resume.withHour(8).withMinute(0)
        assertEquals(morning, CompanionContacts.eligible(evening, true, resume.toInstant().toEpochMilli()))
        assertEquals(resume, CompanionContacts.eligible(evening, false, resume.toInstant().toEpochMilli()))
        assertEquals(morning.plusHours(1), CompanionContacts.eligible(morning.plusHours(1), true, resume.toInstant().toEpochMilli()))
    }
}
