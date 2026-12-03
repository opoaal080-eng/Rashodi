package com.nightwell.neonfinance
import android.content.Context
import android.provider.Telephony
import androidx.compose.runtime.*
import org.json.JSONObject
import org.json.JSONArray
import java.util.UUID
import java.time.*
import kotlin.math.abs

val expenseCats=listOf("Продукты","Кафе","Транспорт","Покупки","Развлечения","Дом","Здоровье","Подписки","Другое")
val incomeCats=listOf("Зарплата","Подработка","Подарки","Другое")
data class Entry(val id:String=UUID.randomUUID().toString(),val title:String,val cents:Long,val category:String,val date:Long=System.currentTimeMillis(),val income:Boolean,val imported:Boolean=false,val card:String?=null)
data class Goal(val id:String=UUID.randomUUID().toString(),val title:String,val target:Long,val saved:Long=0,val symbol:String="star.fill",val deadline:Long?=null)
data class Limit(val id:String=UUID.randomUUID().toString(),val category:String,val cents:Long)
class Store private constructor(private val context:Context){
    private val prefs=context.getSharedPreferences("neon_finance",Context.MODE_PRIVATE)
    var revision by mutableIntStateOf(0); private set
    var error by mutableStateOf<String?>(null); private set
    @Volatile private var data=try{JSONObject(prefs.getString("ledger","{}")!!)}catch(e:Exception){error="Не удалось прочитать данные";JSONObject()}
    private fun array(k:String)=data.optJSONArray(k)?:JSONArray()
    private fun JSONArray.objects()=(0 until length()).mapNotNull{optJSONObject(it)}
    private val epoch=978307200000L
    val entries:List<Entry> get(){revision;return array("entries").objects().map{Entry(it.getString("id"),it.getString("title"),it.getLong("cents"),it.getString("category"),it.getLong("date"),it.getBoolean("income"),it.optBoolean("sberImported"),it.optString("sberCard").takeIf{v->v.isNotBlank()&&v!="null"})}}
    val goals:List<Goal> get(){revision;return array("goals").objects().map{Goal(it.getString("id"),it.getString("title"),it.getLong("target"),it.optLong("saved"),it.optString("symbol","star.fill"),if(it.isNull("deadline"))null else it.getLong("deadline"))}}
    val limits:List<Limit> get(){revision;return array("limits").objects().map{Limit(it.getString("id"),it.getString("category"),it.getLong("cents"))}}
    val currency:String get(){revision;return data.optString("currency","RUB")}
    val smsEnabled:Boolean get(){revision;return data.optBoolean("sms")}
    val pushEnabled:Boolean get(){revision;return data.optBoolean("push")}
    val balance get()=entries.sumOf{if(it.income)it.cents else -it.cents}
    val reserved get()=goals.sumOf{it.saved}
    val lastImport get()=data.optLong("lastImport",0)
    private fun save(next:JSONObject){
        if(error!=null)return
        if(prefs.edit().putString("ledger",next.toString()).commit()){data=next;revision++}else error="Не удалось сохранить данные"
    }
    private fun update(block:(JSONObject)->Unit){val next=JSONObject(data.toString());block(next);save(next)}
    @Synchronized fun enable(key:String,value:Boolean)=update{it.put(key,value)}
    private fun entryJson(e:Entry)=JSONObject().put("id",e.id).put("title",e.title).put("cents",e.cents).put("category",e.category).put("date",e.date).put("income",e.income).put("sberImported",e.imported).put("sberCard",e.card?:JSONObject.NULL)
    private fun goalJson(g:Goal)=JSONObject().put("id",g.id).put("title",g.title).put("target",g.target).put("saved",g.saved).put("symbol",g.symbol).put("deadline",g.deadline?:JSONObject.NULL)
    private fun limitJson(l:Limit)=JSONObject().put("id",l.id).put("category",l.category).put("cents",l.cents)
    @Synchronized fun put(e:Entry)=update{it.put("entries",JSONArray(entries.filterNot{v->v.id==e.id}.map(::entryJson)+entryJson(e)))}
    @Synchronized fun put(g:Goal)=update{it.put("goals",JSONArray(goals.filterNot{v->v.id==g.id}.map(::goalJson)+goalJson(g)))}
    @Synchronized fun put(l:Limit)=update{it.put("limits",JSONArray(limits.filterNot{v->v.id==l.id||v.category==l.category}.map(::limitJson)+limitJson(l)))}
    @Synchronized fun delete(key:String,id:String)=update{it.put(key,JSONArray(array(key).objects().filterNot{v->v.optString("id")==id}))}
    @Synchronized fun bank(raw:String,date:Long,source:String):Boolean{
        if(error!=null || currency!="RUB")return false
        val op=Bank.parse(raw)?:return false
        val exact=Bank.hash(Bank.clean(raw).lowercase()+"|"+date+"|"+source)
        val seen=data.optJSONObject("seen")?:JSONObject()
        if(seen.has(exact))return false
        val key=Bank.hash(listOf(op.cents,op.income,op.card,op.balance,op.title.lowercase()).joinToString("|"))
        val recent=data.optJSONObject("recent")?:JSONObject()
        val prior=recent.optJSONObject(key)
        val duplicate=prior!=null && abs(date-prior.optLong("date"))<120000 && (prior.optString("source")!=source || op.balance!=null)
        update{n->
            val ids=n.optJSONObject("seen")?:JSONObject()
            ids.put(exact,true);n.put("seen",ids)
            if(!duplicate){
                val e=Entry(title=op.title,cents=op.cents,category=op.category,date=date,income=op.income,imported=true,card=op.card)
                n.put("entries",JSONArray(entries.map(::entryJson)+entryJson(e)))
                val rec=JSONObject()
                val keys=recent.keys()
                while(keys.hasNext()){val k=keys.next();val v=recent.optJSONObject(k);if(v!=null && abs(date-v.optLong("date"))<86400000)rec.put(k,v)}
                rec.put(key,JSONObject().put("date",date).put("source",source));n.put("recent",rec)
                n.put("lastImport",System.currentTimeMillis())
            }
        }
        return !duplicate && error==null
    }
    fun importInbox():Int {
        var count=0
        context.contentResolver.query(Telephony.Sms.Inbox.CONTENT_URI,arrayOf("address","body","date_sent","date"),"address = ?",arrayOf("900"),"date ASC")?.use{c->
            while(c.moveToNext())if(Bank.sender(c.getString(0)) && bank(c.getString(1),c.getLong(2).takeIf{it>0}?:c.getLong(3),"sms"))count++
        }
        return count
    }
    @Synchronized fun export():String{
        val out=JSONObject().put("currency",currency)
        out.put("entries",JSONArray(entries.map{e->entryJson(e).apply{remove("cents");put("amount",e.cents/100.0);put("date",(e.date-epoch)/1000.0)}}))
        out.put("goals",JSONArray(goals.map{g->goalJson(g).apply{put("target",g.target/100.0);put("saved",g.saved/100.0);put("deadline",g.deadline?.let{(it-epoch)/1000.0}?:JSONObject.NULL)}}))
        out.put("limits",JSONArray(limits.map{l->limitJson(l).apply{remove("cents");put("amount",l.cents/100.0)}}))
        return out.toString(2)
    }
    @Synchronized fun restore(raw:String){
        val src=JSONObject(raw)
        val curr=src.getString("currency");require(curr in listOf("RUB","USD","EUR"))
        fun amount(o:JSONObject,k:String)=Bank.cents(o.get(k).toString())?:kotlin.error("Некорректная сумма")
        fun arr(k:String)=src.getJSONArray(k).objects()
        val next=JSONObject().put("currency",curr).put("sms",false).put("push",false)
        next.put("entries",JSONArray(arr("entries").map{e->entryJson(Entry(e.getString("id"),e.getString("title"),amount(e,"amount"),e.getString("category"),(e.getDouble("date")*1000+epoch).toLong(),e.getBoolean("income"),e.optBoolean("sberImported"),e.optString("sberCard").takeIf{it.isNotBlank()&&it!="null"}))}))
        next.put("goals",JSONArray(arr("goals").map{g->goalJson(Goal(g.getString("id"),g.getString("title"),amount(g,"target"),if(g.optDouble("saved",0.0)==0.0)0 else amount(g,"saved"),g.optString("symbol","star.fill"),if(g.isNull("deadline"))null else (g.getDouble("deadline")*1000+epoch).toLong()))}))
        next.put("limits",JSONArray(arr("limits").map{l->limitJson(Limit(l.getString("id"),l.getString("category"),amount(l,"amount")))}))
        save(next)
    }
    companion object{
        @Volatile private var instance:Store?=null
        fun get(c:Context):Store=instance?:synchronized(this){instance?:Store(c.applicationContext).also{instance=it}}
    }
}
fun Entry.month()=Instant.ofEpochMilli(date).atZone(ZoneId.systemDefault()).let{YearMonth.from(it)}
