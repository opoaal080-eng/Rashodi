package com.nightwell.neonfinance

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.*
import java.time.format.DateTimeFormatter
import java.text.NumberFormat
import java.util.Locale
import java.util.Currency
import kotlin.math.abs

private val neon=Color(0xFFA6FF08)
private val violet=Color(0xFF7036FF)
private val pink=Color(0xFFF021D9)
private val muted=Color(0xFFA1A1B0)
private val surface=Color(0xFF131318)
private val bg=Color(0xFF07070C)
private val colors=listOf(neon,violet,pink,Color.Cyan,Color(0xFFFFAA44),Color(0xFF65E6C7),Color(0xFF797BFF),Color.Yellow,muted)
private val ru=Locale("ru","RU")
private fun money(c:Long,cur:String="RUB"):String=NumberFormat.getCurrencyInstance(ru).apply{
    currency=Currency.getInstance(cur);minimumFractionDigits=0;maximumFractionDigits=2
}.format(c/100.0)
private fun dateText(ms:Long)=Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM",ru))
private fun monthText(m:YearMonth)=m.format(DateTimeFormatter.ofPattern("LLLL yyyy",ru)).replaceFirstChar{it.uppercase()}
private fun catColor(c:String)=colors[expenseCats.indexOf(c).coerceAtLeast(0)%colors.size]
class MainActivity:ComponentActivity(){
    override fun onCreate(savedInstanceState:Bundle?){
        super.onCreate(savedInstanceState)
        window.statusBarColor=0xff07070c.toInt()
        window.navigationBarColor=0xff07070c.toInt()
        setContent{
            MaterialTheme(colorScheme=darkColorScheme(primary=neon,onPrimary=Color.Black,secondary=violet,tertiary=pink,background=bg,surface=surface,onSurface=Color.White,error=pink)){
                Root(Store.get(this))
            }
        }
    }
}
@Composable private fun Panel(modifier:Modifier=Modifier,content:@Composable ColumnScope.()->Unit){
    Column(modifier.fillMaxWidth().background(surface,RoundedCornerShape(24.dp)).border(1.dp,Color.White.copy(alpha=.075f),RoundedCornerShape(24.dp)).padding(18.dp),verticalArrangement=Arrangement.spacedBy(12.dp),content=content)
}
@Composable private fun Header(title:String,subtitle:String="",action:@Composable (() -> Unit)?=null){
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Column(Modifier.weight(1f)){Text(title,fontSize=30.sp,fontWeight=FontWeight.Black);if(subtitle.isNotBlank()) Text(subtitle,color=muted,fontSize=14.sp)}
        action?.invoke()
    }
}
@Composable private fun Accent(text:String,enabled:Boolean=true,action:()->Unit){
    Button(onClick=action,enabled=enabled,shape=RoundedCornerShape(16.dp),modifier=Modifier.fillMaxWidth().height(52.dp),colors=ButtonDefaults.buttonColors(containerColor=neon,contentColor=Color.Black)){Text(text,fontWeight=FontWeight.Bold)}
}
@Composable private fun Meter(value:Float,color:Color=violet){
    Box(Modifier.fillMaxWidth().height(8.dp).background(Color.White.copy(alpha=.075f),RoundedCornerShape(8.dp))){
        Box(Modifier.fillMaxHeight().fillMaxWidth(value.coerceIn(0f,1f)).background(Brush.horizontalGradient(listOf(color,color.copy(alpha=.72f))),RoundedCornerShape(8.dp)))
    }
}
@Composable private fun Empty(title:String,detail:String){Panel{Text(title,fontWeight=FontWeight.Bold,color=neon);Text(detail,color=muted,fontSize=14.sp)}}
@Composable private fun Delete(action:()->Unit){IconButton(onClick=action){Icon(Icons.Default.Delete,"Удалить",tint=pink)}}
@Composable private fun Confirm(title:String,message:String,onCancel:()->Unit,onConfirm:()->Unit){
    AlertDialog(onDismissRequest=onCancel,title={Text(title)},text={Text(message)},confirmButton={TextButton(onClick=onConfirm){Text("Удалить",color=pink)}},dismissButton={TextButton(onClick=onCancel){Text("Отмена")}})
}
@Composable private fun EntryRow(e:Entry,cur:String,edit:()->Unit,remove:()->Unit){
    Row(verticalAlignment=Alignment.CenterVertically,modifier=Modifier.fillMaxWidth()){
        Row(Modifier.weight(1f).clickable(onClick=edit),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
            Box(Modifier.size(42.dp).background((if(e.income)neon else catColor(e.category)).copy(alpha=.13f),RoundedCornerShape(14.dp)),contentAlignment=Alignment.Center){Text(if(e.income)"↙" else "↗",color=if(e.income)neon else catColor(e.category),fontSize=22.sp,fontWeight=FontWeight.Bold)}
            Column(Modifier.weight(1f)){Text(e.title,fontWeight=FontWeight.SemiBold,maxLines=1,overflow=TextOverflow.Ellipsis);Text(e.category+" · "+dateText(e.date)+(if(e.imported)" · Сбер" else ""),fontSize=11.sp,color=muted,maxLines=1,overflow=TextOverflow.Ellipsis)}
            Text((if(e.income)"+" else "−")+money(e.cents,cur),color=if(e.income)neon else Color.White,fontWeight=FontWeight.Bold,fontSize=13.sp,maxLines=1)
        }
        Delete(remove)
    }
}
@Composable private fun Root(s:Store){
    var tab by remember{mutableIntStateOf(0)}
    var settings by remember{mutableStateOf(false)}
    var editing by remember{mutableStateOf<Entry?>(null)}
    var adding by remember{mutableStateOf(false)}
    var removing by remember{mutableStateOf<Entry?>(null)}
    val tabs=listOf("Главная","Операции","Цели","Бюджет","Аналитика")
    val icons=listOf(Icons.Default.Home,Icons.Default.List,Icons.Default.Star,Icons.Default.ShoppingCart,Icons.Default.Info)
    Scaffold(containerColor=bg,bottomBar={
        Row(Modifier.padding(horizontal=12.dp,vertical=5.dp).fillMaxWidth().background(surface,RoundedCornerShape(24.dp)).padding(5.dp),horizontalArrangement=Arrangement.SpaceEvenly){
            tabs.forEachIndexed{i,t-> Column(Modifier.weight(1f).background(if(i==tab)neon.copy(alpha=.09f) else Color.Transparent,RoundedCornerShape(16.dp)).clickable{tab=i;settings=false}.padding(vertical=10.dp),horizontalAlignment=Alignment.CenterHorizontally){
                Icon(icons[i],t,tint=if(i==tab)neon else muted,modifier=Modifier.size(22.dp));Text(t,fontSize=10.sp,color=if(i==tab)neon else muted,maxLines=1)
            }}
        }
    }){padding->
        Box(Modifier.fillMaxSize().padding(padding).background(Brush.verticalGradient(listOf(Color(0xFF191129),bg,bg)))){
            key(tab,settings){Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal=20.dp,vertical=14.dp),verticalArrangement=Arrangement.spacedBy(18.dp)){
                if(settings) SettingsScreen(s){settings=false} else when(tab){
                    0->Home(s,{settings=true},{adding=true},{tab=1},{editing=it},{removing=it})
                    1->History(s,{adding=true},{editing=it},{removing=it})
                    2->Goals(s)
                    3->Budget(s)
                    4->Analytics(s)
                }
                s.error?.let{Text(it,color=pink)}
                Spacer(Modifier.height(8.dp))
            }}
        }
    }
    if(adding||editing!=null) EntryEditor(s,editing){adding=false;editing=null}
    removing?.let{e->Confirm("Удалить операцию?",e.title+" · "+money(e.cents,s.currency)+". Баланс будет пересчитан.",{removing=null}){s.delete("entries",e.id);removing=null}}
}
@Composable private fun Home(s:Store,settings:()->Unit,add:()->Unit,history:()->Unit,edit:(Entry)->Unit,remove:(Entry)->Unit){
    Row(verticalAlignment=Alignment.CenterVertically){Column(Modifier.weight(1f)){Text("●  NEON / FINANCE",color=neon,fontSize=12.sp,fontWeight=FontWeight.Black,letterSpacing=2.sp);Text("Мои финансы",fontSize=31.sp,fontWeight=FontWeight.Black)};IconButton(onClick=settings){Icon(Icons.Default.Settings,"Настройки")}}
    Column(Modifier.fillMaxWidth().background(Brush.linearGradient(listOf(neon,Color(0xFF73E600))),RoundedCornerShape(26.dp)).padding(22.dp),verticalArrangement=Arrangement.spacedBy(12.dp)){
        Text("ОБЩИЙ БАЛАНС",color=Color.Black,fontSize=12.sp,fontWeight=FontWeight.Black,letterSpacing=1.6.sp)
        Text(money(s.balance,s.currency),color=Color.Black,fontSize=39.sp,fontWeight=FontWeight.Black,maxLines=1)
        Text("Доступно: "+money(s.balance-s.reserved,s.currency),color=Color.Black,fontWeight=FontWeight.SemiBold)
    }
    val entries=s.entries.filter{it.month()==YearMonth.now()}
    Row(horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Panel(Modifier.weight(1f)){Text("↙  Доходы",color=neon,fontSize=13.sp);Text(money(entries.filter{it.income}.sumOf{it.cents},s.currency),fontSize=20.sp,fontWeight=FontWeight.Black)}
        Panel(Modifier.weight(1f)){Text("↗  Расходы",color=pink,fontSize=13.sp);Text(money(entries.filter{!it.income}.sumOf{it.cents},s.currency),fontSize=20.sp,fontWeight=FontWeight.Black)}
    }
    Accent("+  Добавить операцию",action=add)
    Panel{Text("Расходы за месяц",fontWeight=FontWeight.Bold);CategoryBars(entries,s.currency,3)}
    Row(verticalAlignment=Alignment.CenterVertically){Text("Последние операции",fontSize=19.sp,fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));TextButton(onClick=history){Text("Все")}}
    val recent=s.entries.sortedByDescending{it.date}.take(4)
    if(recent.isEmpty())Empty("Пока пусто","Добавьте первый доход или расход.")else Panel{recent.forEach{e->EntryRow(e,s.currency,{edit(e)},{remove(e)})}}
}
@Composable private fun MonthPick(month:YearMonth,set:(YearMonth)->Unit){
    Row(Modifier.fillMaxWidth().background(surface,RoundedCornerShape(24.dp)),verticalAlignment=Alignment.CenterVertically){
        IconButton(onClick={set(month.minusMonths(1))}){Icon(Icons.Default.ArrowBack,"Предыдущий месяц")}
        Text(monthText(month),modifier=Modifier.weight(1f),fontWeight=FontWeight.Bold)
        IconButton(onClick={set(month.plusMonths(1))}){Icon(Icons.Default.ArrowForward,"Следующий месяц")}
    }
}
@Composable private fun History(s:Store,add:()->Unit,edit:(Entry)->Unit,remove:(Entry)->Unit){
    var month by remember{mutableStateOf(YearMonth.now())}
    var filter by remember{mutableIntStateOf(0)}
    var query by remember{mutableStateOf("")}
    Header("Операции","Все движения денег"){IconButton(onClick=add){Icon(Icons.Default.Add,"Добавить",tint=neon)}}
    MonthPick(month){month=it}
    OutlinedTextField(query,{query=it},label={Text("Поиск по операциям")},singleLine=true,modifier=Modifier.fillMaxWidth())
    Row(horizontalArrangement=Arrangement.spacedBy(7.dp)){listOf("Все","Расходы","Доходы").forEachIndexed{i,t->FilterChip(selected=i==filter,onClick={filter=i},label={Text(t)},modifier=Modifier.weight(1f))}}
    val rows=s.entries.filter{it.month()==month&&(filter==0||(filter==1&&!it.income)||(filter==2&&it.income))&&(it.title.contains(query,true)||it.category.contains(query,true))}.sortedByDescending{it.date}
    if(rows.isEmpty())Empty("Нет операций","Попробуйте изменить период или фильтр.")else Panel{rows.forEach{e->EntryRow(e,s.currency,{edit(e)},{remove(e)});HorizontalDivider(color=Color.White.copy(alpha=.05f))}}
}
@Composable private fun CategoryChoice(value:String,items:List<String>,set:(String)->Unit){
    var expanded by remember{mutableStateOf(false)}
    Box{OutlinedButton(onClick={expanded=true},modifier=Modifier.fillMaxWidth()){Text(value)}
        DropdownMenu(expanded=expanded,onDismissRequest={expanded=false}){items.forEach{c->DropdownMenuItem(text={Text(c)},onClick={set(c);expanded=false})}}
    }
}
@Composable private fun AmountField(value:String,set:(String)->Unit,label:String="Сумма"){
    OutlinedTextField(value,set,label={Text(label)},singleLine=true,keyboardOptions=KeyboardOptions(keyboardType=KeyboardType.Decimal),modifier=Modifier.fillMaxWidth())
}
@Composable private fun EntryEditor(s:Store,e:Entry?,close:()->Unit){
    var title by remember{mutableStateOf(e?.title.orEmpty())}
    var amount by remember{mutableStateOf(e?.let{(it.cents/100.0).toString()}.orEmpty())}
    var income by remember{mutableStateOf(e?.income?:false)}
    var category by remember{mutableStateOf(e?.category?:expenseCats.first())}
    var date by remember{mutableStateOf(e?.date?.let{Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).toLocalDate()}?:LocalDate.now())}
    val value=Bank.cents(amount)
    AlertDialog(onDismissRequest=close,title={Text(if(e==null)"Новая операция" else "Изменить операцию")},text={Column(Modifier.verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(10.dp)){
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){listOf(false,true).forEach{v->FilterChip(selected=income==v,onClick={income=v;category=(if(v)incomeCats else expenseCats).first()},label={Text(if(v)"Доход" else "Расход")})}}
        AmountField(amount,{amount=it})
        OutlinedTextField(title,{title=it},label={Text("Название")},singleLine=true,modifier=Modifier.fillMaxWidth())
        CategoryChoice(category,if(income)incomeCats else expenseCats){category=it}
        Row(verticalAlignment=Alignment.CenterVertically){IconButton(onClick={date=date.minusDays(1)}){Icon(Icons.Default.ArrowBack,"Предыдущий день")};Text(date.format(DateTimeFormatter.ofPattern("dd.MM.yyyy")),modifier=Modifier.weight(1f));IconButton(onClick={date=date.plusDays(1)}){Icon(Icons.Default.ArrowForward,"Следующий день")}}
    }},confirmButton={TextButton(enabled=value!=null,onClick={if(value!=null){val original=e?.let{Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault()).toLocalDate()};val time=if(e!=null&&date==original)e.date else if(date==LocalDate.now())System.currentTimeMillis() else date.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli();s.put(Entry(id=e?.id?:java.util.UUID.randomUUID().toString(),title=title.trim().ifBlank{category},cents=value,category=category,date=time,income=income,imported=e?.imported?:false,card=e?.card));close()}}){Text("Сохранить")}},dismissButton={TextButton(onClick=close){Text("Отмена")}})
}
@Composable private fun CategoryBars(entries:List<Entry>,cur:String,limit:Int=9){
    val sums=entries.filter{!it.income}.groupBy{it.category}.mapValues{it.value.sumOf{e->e.cents}}.toList().sortedByDescending{it.second}
    val total=sums.sumOf{it.second}
    if(total==0L)Text("Здесь появятся категории ваших расходов.",color=muted,fontSize=14.sp)
    sums.take(limit).forEach{(cat,amount)->Row{Text(cat,modifier=Modifier.weight(1f),color=muted);Text(money(amount,cur),fontWeight=FontWeight.Bold)};Meter(amount.toFloat()/total,catColor(cat))}
}
@Composable private fun Goals(s:Store){
    var edit by remember{mutableStateOf<Goal?>(null)}
    var add by remember{mutableStateOf(false)}
    var fund by remember{mutableStateOf<Goal?>(null)}
    var remove by remember{mutableStateOf<Goal?>(null)}
    Header("Цели","Копите на то, что важно"){IconButton(onClick={add=true}){Icon(Icons.Default.Add,"Добавить цель",tint=neon)}}
    Panel{Text("ОТЛОЖЕНО НА ЦЕЛИ",color=muted,fontSize=12.sp);Text(money(s.reserved,s.currency),color=neon,fontSize=34.sp,fontWeight=FontWeight.Black);val total=s.goals.sumOf{it.target};Meter(if(total>0)s.reserved.toFloat()/total else 0f,neon);Text("Из "+money(total,s.currency),color=muted)}
    if(s.goals.isEmpty())Empty("Первая цель","Создайте цель и постепенно откладывайте деньги.")
    s.goals.forEach{g->Panel{
        Row(verticalAlignment=Alignment.CenterVertically){Text(g.title,fontWeight=FontWeight.Bold,modifier=Modifier.weight(1f));IconButton(onClick={edit=g}){Icon(Icons.Default.Edit,"Изменить")};Delete{remove=g}}
        Row{Text(money(g.saved,s.currency),fontWeight=FontWeight.Black,fontSize=23.sp,modifier=Modifier.weight(1f));Text("из "+money(g.target,s.currency),color=muted)}
        Meter(g.saved.toFloat()/g.target,neon)
        TextButton(onClick={fund=g}){Text("Управлять накоплениями")}
    }}
    if(add||edit!=null){val g=edit;var title by remember{mutableStateOf(g?.title.orEmpty())};var amount by remember{mutableStateOf(g?.let{(it.target/100.0).toString()}.orEmpty())};val value=Bank.cents(amount)
        val close={add=false;edit=null}
        AlertDialog(onDismissRequest=close,title={Text(if(g==null)"Новая цель" else "Изменить цель")},text={Column{OutlinedTextField(title,{title=it},label={Text("Название")});AmountField(amount,{amount=it},"Целевая сумма")}},confirmButton={TextButton(enabled=title.isNotBlank()&&value!=null,onClick={if(value!=null){s.put(Goal(id=g?.id?:java.util.UUID.randomUUID().toString(),title=title.trim(),target=value,saved=g?.saved?:0,symbol=g?.symbol?:"star.fill",deadline=g?.deadline));close()}}){Text("Сохранить")}},dismissButton={TextButton(onClick=close){Text("Отмена")}})
    }
    fund?.let{g->var amount by remember{mutableStateOf("")};var withdraw by remember{mutableStateOf(false)};val value=Bank.cents(amount);val ok=value!=null&&(if(withdraw)value<=g.saved else value<=s.balance-s.reserved)
        AlertDialog(onDismissRequest={fund=null},title={Text(g.title)},text={Column{Row{FilterChip(!withdraw,{withdraw=false},{Text("Пополнить")});Spacer(Modifier.width(6.dp));FilterChip(withdraw,{withdraw=true},{Text("Снять")})};AmountField(amount,{amount=it});Text("Доступно: "+money(if(withdraw)g.saved else (s.balance-s.reserved).coerceAtLeast(0),s.currency),color=muted)}},confirmButton={TextButton(enabled=ok,onClick={if(ok&&value!=null){s.put(g.copy(saved=g.saved+(if(withdraw)-value else value)));fund=null}}){Text("Сохранить")}},dismissButton={TextButton(onClick={fund=null}){Text("Отмена")}})
    }
    remove?.let{g->Confirm("Удалить цель?","Накопления снова станут доступны.",{remove=null}){s.delete("goals",g.id);remove=null}}
}
@Composable private fun Budget(s:Store){
    var add by remember{mutableStateOf(false)}
    var edit by remember{mutableStateOf<Limit?>(null)}
    var remove by remember{mutableStateOf<Limit?>(null)}
    val expenses=s.entries.filter{!it.income&&it.month()==YearMonth.now()}
    val total=s.limits.sumOf{it.cents};val used=expenses.filter{e->s.limits.any{it.category==e.category}}.sumOf{it.cents}
    Header("Бюджет","Лимиты на текущий месяц"){IconButton(onClick={add=true}){Icon(Icons.Default.Add,"Добавить лимит",tint=neon)}}
    Panel{Text("ИСПОЛЬЗОВАНО ИЗ ЛИМИТОВ",color=muted,fontSize=12.sp);Text(money(used,s.currency),color=if(used>total)pink else neon,fontSize=34.sp,fontWeight=FontWeight.Black);Text("Из "+money(total,s.currency));Meter(if(total>0)used.toFloat()/total else 0f,if(used>total)pink else violet)}
    if(s.limits.isEmpty())Empty("Создайте бюджет","Ограничьте траты по категориям.")
    s.limits.forEach{l->val spent=expenses.filter{it.category==l.category}.sumOf{it.cents};Panel{
        Row(verticalAlignment=Alignment.CenterVertically){Column(Modifier.weight(1f)){Text(l.category,fontWeight=FontWeight.Bold);Text("Лимит: "+money(l.cents,s.currency),color=muted)};IconButton(onClick={edit=l}){Icon(Icons.Default.Edit,"Изменить")};Delete{remove=l}}
        Text(money(spent,s.currency),fontSize=22.sp,fontWeight=FontWeight.Bold)
        Meter(spent.toFloat()/l.cents,if(spent>l.cents)pink else catColor(l.category))
        Text(if(spent>l.cents)"Перерасход: "+money(spent-l.cents,s.currency) else "Осталось: "+money(l.cents-spent,s.currency),color=if(spent>l.cents)pink else neon)
    }}
    if(add||edit!=null){val l=edit;var category by remember{mutableStateOf(l?.category?:expenseCats.first())};var amount by remember{mutableStateOf(l?.let{(it.cents/100.0).toString()}.orEmpty())};val value=Bank.cents(amount);val close={add=false;edit=null}
        AlertDialog(onDismissRequest=close,title={Text("Лимит бюджета")},text={Column{CategoryChoice(category,expenseCats){category=it};AmountField(amount,{amount=it})}},confirmButton={TextButton(enabled=value!=null,onClick={if(value!=null){s.put(Limit(id=l?.id?:java.util.UUID.randomUUID().toString(),category=category,cents=value));close()}}){Text("Сохранить")}},dismissButton={TextButton(onClick=close){Text("Отмена")}})
    }
    remove?.let{l->Confirm("Удалить лимит?","История операций сохранится.",{remove=null}){s.delete("limits",l.id);remove=null}}
}
@Composable private fun Analytics(s:Store){
    var month by remember{mutableStateOf(YearMonth.now())}
    Header("Аналитика","Ваши финансовые привычки")
    MonthPick(month){month=it}
    val rows=s.entries.filter{it.month()==month}
    Panel{Text("Движение денег",fontWeight=FontWeight.Bold);val income=rows.filter{it.income}.sumOf{it.cents};val expense=rows.filter{!it.income}.sumOf{it.cents};val max=maxOf(income,expense,1L);Text("Доходы  "+money(income,s.currency),color=neon);Meter(income.toFloat()/max,neon);Text("Расходы  "+money(expense,s.currency),color=pink);Meter(expense.toFloat()/max,pink);Text("Итог: "+money(income-expense,s.currency),fontWeight=FontWeight.Bold)}
    Panel{Text("Категории расходов",fontWeight=FontWeight.Bold);CategoryBars(rows,s.currency)}
    Panel{Text("Последние 6 месяцев",fontWeight=FontWeight.Bold);(5 downTo 0).forEach{i->val m=month.minusMonths(i.toLong());val a=s.entries.filter{it.month()==m};Row{Text(monthText(m),modifier=Modifier.weight(1f),color=muted,fontSize=13.sp);Text(money(a.sumOf{if(it.income)it.cents else -it.cents},s.currency),fontWeight=FontWeight.Bold,fontSize=13.sp)}}}
}
@Composable private fun SettingsScreen(s:Store,close:()->Unit){
    val ctx=LocalContext.current
    val scope=rememberCoroutineScope()
    var status by remember{mutableStateOf("")}
    var busy by remember{mutableStateOf(false)}
    var pending by remember{mutableStateOf<String?>(null)}
    var test by remember{mutableStateOf("")}
    var consent by remember{mutableStateOf(false)}
    fun inbox(){scope.launch{busy=true;status=try{val count=withContext(Dispatchers.IO){s.importInbox()};"Добавлено операций: "+count}catch(e:Exception){"Импорт недоступен. Проверьте разрешение на SMS."};busy=false}}
    val receive=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){granted->s.enable("sms",granted);status=if(granted)"Автоимпорт SMS включён" else "Разрешение не предоставлено"}
    val read=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){granted->if(granted)inbox()else status="Чтение SMS не разрешено"}
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")){uri->if(uri!=null)scope.launch{status=try{withContext(Dispatchers.IO){ctx.contentResolver.openOutputStream(uri)?.use{it.write(s.export().toByteArray())}?:kotlin.error("Нет доступа к файлу")};"Копия сохранена"}catch(e:Exception){"Не удалось сохранить копию"}}}
    val restore=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->if(uri!=null)scope.launch{try{pending=withContext(Dispatchers.IO){ctx.contentResolver.openInputStream(uri)?.use{input->val out=java.io.ByteArrayOutputStream();val buffer=ByteArray(8192);var size=0;while(true){val n=input.read(buffer);if(n<0)break;size+=n;require(size<=8_000_000);out.write(buffer,0,n)};out.toString("UTF-8")}?:kotlin.error("Нет доступа к файлу")}}catch(e:Exception){status="Не удалось прочитать копию"}}}
    Header("Настройки"){IconButton(onClick=close){Icon(Icons.Default.Close,"Закрыть")}}
    Panel{Text("СберБанк",fontSize=20.sp,fontWeight=FontWeight.Bold);Text("Обрабатываются только операции от номера 900 и уведомления официального приложения Сбера. Данные не отправляются в интернет.",fontSize=13.sp,color=muted)
        Row(verticalAlignment=Alignment.CenterVertically){Text("Автоимпорт SMS",modifier=Modifier.weight(1f));Switch(s.smsEnabled,onCheckedChange={v->if(!v)s.enable("sms",false)else receive.launch(Manifest.permission.RECEIVE_SMS)})}
        Accent(if(busy)"Импортируем…" else "Импортировать старые SMS",!busy&&s.currency=="RUB"){if(ctx.checkSelfPermission(Manifest.permission.READ_SMS)==PackageManager.PERMISSION_GRANTED)inbox()else read.launch(Manifest.permission.READ_SMS)}
        Row(verticalAlignment=Alignment.CenterVertically){Text("Импорт уведомлений Сбера",modifier=Modifier.weight(1f));Switch(s.pushEnabled,onCheckedChange={v->if(!v)s.enable("push",false)else consent=true})}
        TextButton(onClick={ctx.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))}){Text("Открыть доступ к уведомлениям")}
        if(s.lastImport>0)Text("Последний импорт: "+dateText(s.lastImport),color=muted,fontSize=13.sp)
        OutlinedTextField(test,{test=it},label={Text("Проверка текста SMS")},modifier=Modifier.fillMaxWidth())
        TextButton(onClick={status=Bank.parse(test)?.let{(if(it.income)"Доход: +" else "Расход: −")+money(it.cents)+" · "+it.category}?: "Операция пропущена"}){Text("Проверить без сохранения")}
    }
    Panel{Text("Резервная копия",fontWeight=FontWeight.Bold);Text("JSON совместим с iOS. Восстановление заменяет текущую историю, цели и лимиты; банковские разрешения настраиваются отдельно.",color=muted,fontSize=13.sp)
        Accent("Экспортировать JSON"){export.launch("NeonFinance-backup.json")}
        OutlinedButton(onClick={restore.launch(arrayOf("application/json","text/plain","application/octet-stream"))},modifier=Modifier.fillMaxWidth()){Text("Восстановить из файла")}
    }
    if(status.isNotBlank())Text(status,color=neon)
    Text("Neon Finance Android 1.0",color=muted,fontSize=12.sp)
    if(consent)AlertDialog(onDismissRequest={consent=false},title={Text("Доступ к уведомлениям")},text={Text("Android выдаёт доступ ко всем уведомлениям. Neon Finance проверяет имя пакета и обрабатывает только уведомления ru.sberbankmobile. Другие уведомления не сохраняются. Продолжить?")},confirmButton={TextButton(onClick={consent=false;s.enable("push",true);ctx.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))}){Text("Продолжить")}},dismissButton={TextButton(onClick={consent=false}){Text("Отмена")}})
    pending?.let{raw->AlertDialog(onDismissRequest={pending=null},title={Text("Восстановить копию?")},text={Text("Текущие операции, цели и лимиты будут заменены. Сначала сохраните резервную копию.")},confirmButton={TextButton(onClick={pending=null;scope.launch{status=try{withContext(Dispatchers.IO){s.restore(raw)};"Данные восстановлены"}catch(e:Exception){"Некорректная копия"}}}){Text("Восстановить")}},dismissButton={TextButton(onClick={pending=null}){Text("Отмена")}})}
}
