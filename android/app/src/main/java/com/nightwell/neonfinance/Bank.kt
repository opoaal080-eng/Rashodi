package com.nightwell.neonfinance
import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.security.MessageDigest
import java.math.BigDecimal
import java.math.RoundingMode

data class BankOperation(val cents: Long, val income: Boolean, val title: String, val category: String, val card: String?, val balance: Long?)
object Bank {
    fun clean(s: String) = s.replace('\u00a0',' ').replace('\u202f',' ').replace(Regex("\\s+")," ").trim()
    private fun re(s: String) = Regex(s, RegexOption.IGNORE_CASE)
    private val digits = """(?:\d{1,3}(?: \d{3})+|\d+)(?:[.,]\d{1,2})?"""
    private val currency = """\s*(?:₽|руб(?:лей|ля|ль)?\.?|р\.?|RUB|R)(?![\p{L}])"""
    private val credit = """(?<![\p{L}])(?:зачисление|пополнение|поступление|возврат|входящий перевод|перевод от|получен перевод|получили перевод|вам перевели|вам поступил перевод|зачислено|поступило)(?![\p{L}])"""
    private val debit = """(?<![\p{L}])(?:покупка|оплата|списание|снятие наличных|выдача наличных|исходящий перевод|перевод получателю|отправлен перевод|вы перевели|списано)(?![\p{L}])"""
    private val transfer = """(?<![\p{L}])перевод(?: по СБП)?(?![\p{L}])"""
    fun cents(s:String):Long? = runCatching { BigDecimal(s.replace(" ","").replace(',','.')).setScale(2,RoundingMode.HALF_UP).movePointRight(2).longValueExact() }.getOrNull()?.takeIf { it in 1..100_000_000_000_000L }
    fun parse(raw:String):BankOperation? {
        if(raw.length > 2000) return null
        val s=clean(raw)
        if(s.isEmpty() || re("""\b(?:код|пароль|otp|pin|cvv|cvc)\b|не сообщайте|не называйте|подтвердите|для подтверждения|отказ|отклон[её]н|не выполнен|не соверш[её]н|не прош[её]л|не удалось|недостаточно|не хватает|ожидает подтверждения|отмен[её]н|заблокирован|запрос на перевод|перевод между своими|между вашими счетами""").containsMatchIn(s)) return null
        val bal=re("""(?:баланс|остаток|доступно)\s*:?\s*(-?$digits)$currency""").find(s)
        val balance=bal?.groupValues?.get(1)?.let { runCatching { BigDecimal(it.replace(" ","").replace(',','.')).movePointRight(2).longValueExact() }.getOrNull() }
        val op=s.substring(0,re("""\b(?:баланс|остаток|доступно)\s*:?""").find(s)?.range?.first ?: s.length)
        val card=re("""(?:карта|сч[её]т|mir|мир|visa|mastercard|maestro|ecmc|mcard|[••*]{1,})\s*[*•-]*\s*(\d{4})(?!\d)""").find(s)?.groupValues?.get(1)
        val action="(?:$credit|$debit|$transfer)"
        val m=re("""($action)\s*:?\s*(?:на сумму\s*)?([+−–-]?\s*$digits)$currency(.*)$""").find(op)
            ?: re("""($action)[^₽]{0,80}?\s([+−–-]?\s*$digits)$currency(.*)$""").find(op)
            ?: return null
        val amount=m.groupValues[2].trim()
        val isTransfer=re(transfer).containsMatchIn(op)
        val from=isTransfer && (re("""^\s*[:;.,-]?\s*(?:от(?![\p{L}])|отправитель\s*:)""").containsMatchIn(m.groupValues[3]) || re("""перевод(?: по СБП)?\s+от(?![\p{L}])""").containsMatchIn(op))
        val inc=amount.startsWith("+") || re(credit).containsMatchIn(op) || from
        val out=amount.firstOrNull() in listOf('-','−','–') || re(debit).containsMatchIn(op)
        if(inc && out || !inc && !out && !isTransfer) return null
        val value=cents(amount.trimStart('+','-','−','–',' ')) ?: return null
        val merchant=m.groupValues[3].trim(' ',':',';',',','.','-').replace(re("""^\d{1,2}[.:]\d{2}(?:[.:]\d{2,4})?\s*"""),"").take(70)
        val category=if(inc) { if(re("зарплат|аванс|заработн").containsMatchIn(merchant)) "Зарплата" else "Другое" } else listOf(
          "Продукты" to "пят[её]рочка|магнит|перекр[её]сток|лента|вкусвилл|дикси|ашан|самокат|grocery|supermarket",
          "Кафе" to "кофе|coffee|cafe|кафе|ресторан|бургер|kfc|ростикс|dodo|додо|pizza",
          "Транспорт" to "такси|taxi|метро|metro|бензин|азс|fuel|parking|парковк|ржд",
          "Здоровье" to "аптек|pharma|клиник|здоровье",
          "Покупки" to "ozon|wildberries|вайлдберриз|озон|market|маркет",
          "Развлечения" to "steam|кинопоиск|кинотеатр|cinema|game",
          "Подписки" to "подписка|subscription|apple\\.com/bill|spotify",
          "Дом" to "жкх|электроэнерг|коммуналь").firstOrNull{re(it.second).containsMatchIn(merchant)}?.first ?: "Другое"
        return BankOperation(value,inc,merchant.ifBlank { "Сбер · "+m.groupValues[1] },category,card,balance)
    }
    fun hash(s:String)=MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
    fun sender(s:String?)=s?.trim()?.replace(Regex("[\\s-]"),"")=="900"
}
class SberReceiver:BroadcastReceiver(){
    override fun onReceive(context:Context,intent:Intent){
        if(intent.action!=Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val store=Store.get(context)
        if(!store.smsEnabled) return
        val parts=Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if(parts.isEmpty() || !parts.all{Bank.sender(it.originatingAddress)}) return
        store.bank(parts.joinToString(""){it.messageBody.orEmpty()},parts.first().timestampMillis,"sms")
    }
}
class SberNotifications:NotificationListenerService(){
    override fun onNotificationPosted(sbn:StatusBarNotification){
        val store=Store.get(this)
        if(!store.pushEnabled || sbn.packageName!="ru.sberbankmobile") return
        if(sbn.notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val e=sbn.notification.extras
        val body=e.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: e.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: return
        val title=e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        store.bank(title+" "+body,sbn.postTime,"push")
    }
}
