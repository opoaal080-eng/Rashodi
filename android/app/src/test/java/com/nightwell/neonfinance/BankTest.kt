package com.nightwell.neonfinance
import org.junit.Test
import org.junit.Assert.*
class BankTest{
 @Test fun incoming(){assertEquals(true,Bank.parse("МИР1234 Перевод 1000р от Иван. Баланс: 2000р")?.income)}
 @Test fun outgoing(){assertEquals(false,Bank.parse("МИР1234 Перевод 1000р. Баланс: 2000р")?.income)}
 @Test fun signed(){assertEquals(true,Bank.parse("Перевод +1000₽")?.income);assertEquals(false,Bank.parse("Перевод −1000₽")?.income)}
 @Test fun decline(){assertNull(Bank.parse("Покупка 1000р. Недостаточно средств"));assertNull(Bank.parse("Код подтверждения 1234"))}
 @Test fun conflict(){assertNull(Bank.parse("Покупка +100р"))}
 @Test fun amount(){assertEquals(123456L,Bank.parse("Покупка 1 234,56 ₽ Магнит")?.cents)}
}
