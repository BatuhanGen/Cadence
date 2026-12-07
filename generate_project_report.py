from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_JUSTIFY
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import cm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, PageBreak, Table, TableStyle, KeepTogether
from reportlab.pdfgen import canvas
import os

OUTPUT = r"C:\Users\batuyerelhesap\Desktop\Cadence\Cadence_Rapor.pdf"
FONT_REGULAR = r"C:\Windows\Fonts\arial.ttf"
FONT_BOLD = r"C:\Windows\Fonts\arialbd.ttf"

if not os.path.exists(FONT_REGULAR):
    raise FileNotFoundError("Arial fontu bulunamadı.")

pdfmetrics.registerFont(TTFont("Arial", FONT_REGULAR))
pdfmetrics.registerFont(TTFont("Arial-Bold", FONT_BOLD))

styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name="TitleTR", fontName="Arial-Bold", fontSize=22, leading=27, alignment=TA_CENTER, textColor=colors.HexColor("#17324D"), spaceAfter=12))
styles.add(ParagraphStyle(name="SubtitleTR", fontName="Arial", fontSize=11, leading=16, alignment=TA_CENTER, textColor=colors.HexColor("#52677A"), spaceAfter=12))
styles.add(ParagraphStyle(name="HeadingTR", fontName="Arial-Bold", fontSize=14, leading=18, textColor=colors.HexColor("#17324D"), spaceBefore=12, spaceAfter=7))
styles.add(ParagraphStyle(name="SubHeadingTR", fontName="Arial-Bold", fontSize=11, leading=15, textColor=colors.HexColor("#315D7D"), spaceBefore=7, spaceAfter=5))
styles.add(ParagraphStyle(name="BodyTR", fontName="Arial", fontSize=10.5, leading=15, alignment=TA_JUSTIFY, textColor=colors.HexColor("#24313D"), spaceAfter=6))
styles.add(ParagraphStyle(name="BulletTR", fontName="Arial", fontSize=10.2, leading=14.5, leftIndent=16, firstLineIndent=-8, bulletIndent=8, textColor=colors.HexColor("#24313D"), spaceAfter=4))
styles.add(ParagraphStyle(name="TableHeadTR", fontName="Arial-Bold", fontSize=9.5, leading=12, textColor=colors.white, alignment=TA_CENTER))
styles.add(ParagraphStyle(name="TableTR", fontName="Arial", fontSize=9.2, leading=12, textColor=colors.HexColor("#24313D")))


def add_page_number(canv: canvas.Canvas, doc):
    canv.saveState()
    canv.setFillColor(colors.HexColor("#52677A"))
    canv.setFont("Arial", 8.5)
    canv.drawRightString(A4[0] - 1.7*cm, 1.1*cm, f"{doc.page}")
    canv.restoreState()


doc = SimpleDocTemplate(OUTPUT, pagesize=A4, rightMargin=1.8*cm, leftMargin=1.8*cm, topMargin=1.7*cm, bottomMargin=1.7*cm, title="Cadence Proje Raporu")
story = []

story += [Spacer(1, 2.2*cm), Paragraph("CADENCE", styles["TitleTR"]), Paragraph("Alışkanlık, Görev ve Aralıklı Öğrenme Takip Uygulaması", styles["SubtitleTR"]), Spacer(1, 0.7*cm)]

summary = (
    "Cadence; lise öğrencilerinin ve geniş kullanıcı kitlesinin günlük görevlerini, düzenli alışkanlıklarını, "
    "öğrenme tekrarlamalarını, su tüketimini ve kişisel günlük kayıtlarını tek bir mobil ortamda takip etmelerini "
    "amaçlayan bir yazılım projesidir. Flutter ile geliştirilen uygulama, verileri cihaz üzerinde saklamaktadır. "
    "Aralıklı tekrar yöntemi, tamamlama takibi ve dinamik bildirimler sayesinde kullanıcıların hedeflerini sürdürülebilir "
    "hale getirmesi hedeflenmiştir."
)
story += [Table([[Paragraph("PROJE RAPORU", styles["TableHeadTR"])]], colWidths=[16.4*cm], style=TableStyle([("BACKGROUND",(0,0),(-1,-1),colors.HexColor("#315D7D")),("TOPPADDING",(0,0),(-1,-1),9),("BOTTOMPADDING",(0,0),(-1,-1),9)])), Spacer(1, 0.5*cm), Paragraph(summary, styles["BodyTR"]), Spacer(1, 0.8*cm)]

meta = [
    [Paragraph("Proje adı", styles["TableHeadTR"]), Paragraph("Cadence", styles["TableTR"])],
    [Paragraph("Başvuru kodu", styles["TableHeadTR"]), Paragraph("1689B012701272", styles["TableTR"])],
    [Paragraph("Geliştirme platformu", styles["TableHeadTR"]), Paragraph("Flutter ve Dart", styles["TableTR"])],
    [Paragraph("Proje türü", styles["TableHeadTR"]), Paragraph("Mobil uygulama ve kişisel üretkenlik sistemi", styles["TableTR"])],
]
mt = Table(meta, colWidths=[4.5*cm,11.9*cm], repeatRows=0)
mt.setStyle(TableStyle([("BACKGROUND",(0,0),(0,-1),colors.HexColor("#6E91A8")),("GRID",(0,0),(-1,-1),0.5,colors.HexColor("#B8C7D1")),("VALIGN",(0,0),(-1,-1),"MIDDLE"),("TOPPADDING",(0,0),(-1,-1),7),("BOTTOMPADDING",(0,0),(-1,-1),7),("LEFTPADDING",(0,0),(-1,-1),7),("RIGHTPADDING",(0,0),(-1,-1),7)]))
story += [mt, PageBreak()]

story += [Paragraph("1. Giriş", styles["HeadingTR"]), Paragraph(
    "Lise öğrencileri ders çalışma, ödev, sınav hazırlığı ve kişisel gelişim hedeflerini aynı anda yürütmektedir. "
    "Ancak not almak, hatırlatıcı kurmak, su tüketimini takip etmek ve öğrenilen konuları belirli aralıklarla tekrar etmek "
    "bu süreçleri parçalı ve zahmetli hâle getirebilmektedir. Cadence bu ihtiyaçlardan yola çıkarak farklı takip işlevlerini "
    "tek bir uygulama içinde sunan bütüncül bir çözüm geliştirmektedir.", styles["BodyTR"]),
    Paragraph("1.1. Problemin Tanımı", styles["SubHeadingTR"]),
    Paragraph("Öğrencilerin sıklıkla karşılaştığı sorunlar; görevleri unutma, alışkanlıkların düzenli takip edilememesi, öğrenilen bilgilerin zamanla unutulması, su tüketiminin izlenememesi ve kişisel gelişim sürecini tek ekrandan görememe şeklinde sıralanabilir. Parçalı uygulamaların kullanılması kullanıcıyı farklı arayüzler arasında geçiş yapmak zorunda bırakmakta, sürekli hatırlatma ihtiyacını artırmaktadır.", styles["BodyTR"]),
    Paragraph("1.2. Projenin Amacı", styles["SubHeadingTR"]),
    Paragraph("Bu projenin amacı; görevleri, alışkanlıkları, aralıklı tekrar kartlarını, alarmları, su tüketimini ve günlük kayıtlarını tek platformda birleştiren kullanımı kolay bir mobil uygulama geliştirmektir. Uygulama, tamamlanmamış işleri analiz ederek yalnızca gerekli anlarda bildirim üretmeyi, ilerlemeyi anlaşılır görsellerle göstermeyi ve verileri cihaz üzerinde güvenli biçimde saklamayı amaçlamaktadır.", styles["BodyTR"]),
    Paragraph("1.3. Hedefler", styles["SubHeadingTR"]),
]
for text in [
    "Görev ve alışkanlıkların günlük ve haftalık olarak izlenmesi.",
    "Aralıklı tekrar sisteminde kartların tekrarlama tarihine göre sıralanması.",
    "Kullanıcının su içme hedefini litre cinsinden belirleyebilmesi ve ilerlemesini görebilmesi.",
    "Biten işleri gereksiz bildirimlerden koruyan dinamik hatırlatma mekanizması oluşturulması.",
    "Verilerin cihaz üzerinde yerel olarak saklanması ve kullanıcı dostu çok dilli arayüz sunulması.",
]: story.append(Paragraph("• " + text, styles["BulletTR"]))

story += [PageBreak(), Paragraph("2. Literatür ve Benzer Çalışmalar", styles["HeadingTR"]), Paragraph(
    "Alışkanlık takip uygulamaları, kullanıcıların belirli davranışları tekrarlamasını ve haftalık ilerlemeyi izlemesini sağlar. Görev uygulamaları ise son tarih, öncelik ve tamamlanma durumu üzerinden zaman yönetimini destekler. Aralıklı tekrar uygulamaları, unutma eğrisine göre bilgilerin belirli zaman aralıklarında yeniden gösterilmesini esas alır.", styles["BodyTR"]),
    Paragraph("2.1. Aralıklı Tekrar Yöntemi", styles["SubHeadingTR"]),
    Paragraph("Aralıklı tekrar, öğrenilen bilginin unutulmaya başlamadan önce yeniden sunulmasına dayanır. Bilgi hatırlanırsa sonraki tekrar aralığı uzatılır; hatırlanamazsa daha kısa bir aralık belirlenir. Cadence'ta tekrar öğelerinin aşama indeksi, sonraki tekrar tarihi, kaçırma sayısı ve öğrenme düzeyi ayrı alanlar olarak tutulmaktadır.", styles["BodyTR"]),
    Paragraph("2.2. Geliştirilmiş Çözüm", styles["SubHeadingTR"]),
    Paragraph("Cadence, yalnızca tek tür takip sağlamaz. Görevler, alışkanlıklar, öğrenme kartları, su tüketimi ve günlük yazıları tek uygulama içerisinde ilişkilendirilmiştir. Ayrıca bildirim sistemi eski bildirimleri iptal edip mevcut eksik işleri yeniden planlayarak kullanıcıya tamamlanmış hedefler için gereksiz hatırlatma göndermemektedir.", styles["BodyTR"]),
    Paragraph("2.3. Çok Dilli Kullanım", styles["SubHeadingTR"]),
    Paragraph("Uygulama Türkçe, İngilizce, İspanyolca, Fransızca, Rusça ve Almanca dil seçenekleriyle geliştirilmiştir. Çeviri hizmeti, arayüz metinlerini merkezi şekilde yönetmekte ve dil seçimine göre kullanıcı deneyimini değiştirmektedir.", styles["BodyTR"]),
]

story += [PageBreak(), Paragraph("3. Yöntem", styles["HeadingTR"]), Paragraph(
    "Proje, gereksinim belirleme, prototipleme, veri modeli tasarımı, kullanıcı arayüzü geliştirme, bildirim planlama ve test aşamalarından oluşan yinelemeli bir yazılım geliştirme süreciyle hazırlanmıştır.", styles["BodyTR"]),
]
for title, text in [
    ("3.1. Gereksinim Analizi", "Uygulamanın gün içinde kullanılabilecek birden fazla modülü olması nedeniyle modüler yapı tercih edilmiştir. Kullanıcının günlük görevleri, alışkanlıklar, tekrar kartları, su tüketimi ve günlük kayıtları farklı veri türleri olarak modellenmiştir."),
    ("3.2. Verilerin Modellenmesi", "Görevler, alışkanlıklar, tekrar öğeleri, alarmlar, günlük girdileri ve su verileri AppData nesnesi altında saklanmıştır. Her veri türü kimlik, durum, tarih ve bildirim bilgisi gibi alanlarla tanımlanmıştır."),
    ("3.3. Veri Saklama", "SharedPreferences kullanılarak uygulama verileri JSON biçiminde cihaz üzerinde saklanmıştır. Böylece internet bağlantısı olmadan veri okuma ve güncelleme yapılabilmektedir."),
    ("3.4. Bildirim Planlama", "Bildirimler Flutter local notifications bileşeniyle yönetilmiştir. Sistem eski bildirimleri temizleyerek tamamlanmamış görev, vadesi gelen tekrar ve bugün yapılmamış alışkanlıklar için yeniden bildirim planlamaktadır."),
    ("3.5. Kullanıcı Arayüzü", "Ana ekran; bugün, alışkanlıklar, kitaplık, profil ve ayarlar bölümlerine ayrılmıştır. İlerleme göstergeleri gerçek kullanıcı verilerine göre hesaplanmaktadır."),
]:
    story += [Paragraph(title, styles["SubHeadingTR"]), Paragraph(text, styles["BodyTR"])]

story += [PageBreak(), Paragraph("4. Uygulama Tasarımı", styles["HeadingTR"]), Paragraph("4.1. Sistem Bileşenleri", styles["SubHeadingTR"])]
components = [
    ["Bileşen", "Görevi"],
    ["TodayTab", "Günün görevleri, su tüketimi ve günlük kaydıyla ilgili temel bilgileri gösterir."],
    ["HabitsTab", "Alışkanlık ekleme, silme, filtreleme ve tamamlanma takibini sağlar."],
    ["LibraryTab", "Aralıklı tekrar kartlarının oluşturulması ve tekrarlanmasını yönetir."],
    ["ProfileTab", "Kullanıcı ilerlemesi ve profil bilgilerinin özetini sunar."],
    ["SettingsTab", "Dil, bildirim, görüntü ve uygulama ayarlarını düzenler."],
    ["ReminderService", "Yerel bildirimlerin oluşturulmasını ve uygulanmasını sağlar."],
]
table_data = [[Paragraph(str(c), styles["TableHeadTR"] if r == 0 else styles["TableTR"]) for c in row] for r,row in enumerate(components)]
tbl = Table(table_data, colWidths=[4.3*cm,12.1*cm], repeatRows=1)
tbl.setStyle(TableStyle([("BACKGROUND",(0,0),(-1,0),colors.HexColor("#315D7D")),("GRID",(0,0),(-1,-1),0.5,colors.HexColor("#B8C7D1")),("VALIGN",(0,0),(-1,-1),"TOP"),("TOPPADDING",(0,0),(-1,-1),7),("BOTTOMPADDING",(0,0),(-1,-1),7),("LEFTPADDING",(0,0),(-1,-1),7),("RIGHTPADDING",(0,0),(-1,-1),7)]))
story += [tbl, Paragraph("4.2. Dinamik Bildirim Mantığı", styles["SubHeadingTR"]), Paragraph(
    "Bildirim eşitleme süreci önce eski bildirim kimliklerini iptal eder, ardından aktif alarm, alışkanlık, görev ve tekrar öğelerini yeniden planlar. Tamamlanmış öğeler bildirim üretmez. Görev bildirimleri yalnızca tamamlanmamış ve vadesi gelen öğeler için oluşturulur.", styles["BodyTR"]),
    Paragraph("4.3. İlerleme Hesaplama", styles["SubHeadingTR"]),
    Paragraph("Haftalık alışkanlık başarısı, tamamlanan gün sayısının hedeflenen günlere oranına; su hedefinde mevcut tüketim miktarının belirlenen litre hedefine oranına; tekrar kartlarında ise aşama ve ustalık değerlerine göre hesaplanmaktadır.", styles["BodyTR"]),
]

story += [PageBreak(), Paragraph("5. Yazılım Geliştirme Süreci", styles["HeadingTR"]), Paragraph(
    "Uygulama Dart dilinde, Flutter ile geliştirilmiştir. Ana uygulama mantığı lib/main.dart dosyasında bulunmaktadır. Çeşitli kullanıcı arayüzü bileşenleri ise lib/widgets klasörü altında düzenlenmiştir. Çeviri ve yerelleştirme işlevleri ayrı modüllerde tutulmuştur.", styles["BodyTR"]),
    Paragraph("5.1. Kullanılan Teknolojiler", styles["SubHeadingTR"]),
]
for text in [
    "Flutter  ve Dart: Mobil kullanıcı arayüzü ve uygulama mantığı.",
    "SharedPreferences: Kullanıcı verilerinin yerel olarak saklanması.",
    "flutter_local_notifications: Yerel bildirimlerin planlanması.",
    "timezone: Bildirimlerde zaman dilimi ve planlama desteği.",
    "speech_to_text: Sesli veri girişine ilişkin destek.",
    "file_picker ve image_picker: Dosya ve görsel seçim işlevleri.",
]: story.append(Paragraph("• " + text, styles["BulletTR"]))

story += [Paragraph("5.2. Kod Kalitesi ve Bakım", styles["SubHeadingTR"]), Paragraph(
    "Veriler JSON nesnelerine dönüştürülerek saklanmakta; eski veri biçimleri uygulama açılışında yeni biçime taşınmaktadır. Bildirim kimliklerinin yeniden oluşturulması gereksiz bildirimleri engellemektedir. Modüller işlevlerine göre ayrıldığı için bakım ve ilerideki özellik eklemeleri kolaylaştırılmıştır.", styles["BodyTR"]),
]

story += [PageBreak(), Paragraph("6. Testler ve Değerlendirme", styles["HeadingTR"]), Paragraph(
    "Projenin doğruluğu ve kararlılığı için Flutter analizleri ile birim/widget testleri uygulanmıştır. Proje bağlamında Flutter bağımlılıkları indirildiğinde pub get, kod analizi için flutter analyze ve test süreci için Flutter testleri sonuçlandırılmıştır.", styles["BodyTR"]),
]
tests = [
    ["Test alanı", "Beklenen doğrulama", "Değerlendirme"],
    ["Uygulama açılışı", "Cadence arayüzünün sorunsuz oluşturulması", "Widget testi hazırlandı"],
    ["Alışkanlık filtresi", "Tüm ve yalnızca aktif kontrollerinin görünmesi", "Widget testi hazırlandı"],
    ["Topluluk ekranı", "Yanlış yönlendirme veya sahte kullanıcı CTA'larının bulunmaması", "Widget testi hazırlandı"],
    ["Su kartı", "Gerçek cam bileşeninin ve hedef oranının bulunması", "Widget testi hazırlandı"],
    ["Çoklu dil", "Kaydet, iptal ve sil gibi temel çevirilerin doğrulanması", "Dil testleri hazırlandı"],
]
test_data = [[Paragraph(str(c), styles["TableHeadTR"] if r == 0 else styles["TableTR"]) for c in row] for r,row in enumerate(tests)]
tt = Table(test_data, colWidths=[4.1*cm,7.7*cm,4.6*cm], repeatRows=1)
tt.setStyle(TableStyle([("BACKGROUND",(0,0),(-1,0),colors.HexColor("#315D7D")),("GRID",(0,0),(-1,-1),0.5,colors.HexColor("#B8C7D1")),("VALIGN",(0,0),(-1,-1),"TOP"),("TOPPADDING",(0,0),(-1,-1),7),("BOTTOMPADDING",(0,0),(-1,-1),7),("LEFTPADDING",(0,0),(-1,-1),7),("RIGHTPADDING",(0,0),(-1,-1),7)]))
story += [tt, Paragraph("6.1. Özellik Kontrolü", styles["SubHeadingTR"]), Paragraph(
    "Uygulamada temel kullanım akışları; görev ve alışkanlık ekleme, tamamlanma işaretleme, su hedefi değiştirme, tekrar kartı ekleme, dil seçme ve bildirim planlama olarak belirlenmiştir. Gerçek veri modeline dayanan hesaplamalar sahte sabit değerler yerine kullanıcı girdilerine göre güncellenmektedir.", styles["BodyTR"]),
    Paragraph("6.2. Sınırlılıklar", styles["SubHeadingTR"]),
]
for text in [
    "Uygulama internet tabanlı hesap sistemi yerine öncelikle cihaz içi veri saklamayı kullanmaktadır.",
    "Aralıklı tekrar aralıklarının bilimsel etkinliği kullanıcı deneyi yapılmadan hesaplanmış değildir.",
    "Bildirim davranışı işletim sisteminin izinleri ve pil tasarrufu ayarlarından etkilenebilir.",
]: story.append(Paragraph("• " + text, styles["BulletTR"]))

story += [PageBreak(), Paragraph("7. Sonuç", styles["HeadingTR"]), Paragraph(
    "Cadence; görev yönetimi, alışkanlık takibi, aralıklı öğrenme, su tüketimi ve kişisel günlük kullanımını tek bir mobil uygulamada birleştiren özgün bir çözümdür. Uygulama, kullanıcıların kendilerine ait hedeflere odaklanmasını kolaylaştırmakta; gerçek tamamlama verilerini göstergelerle sunmakta ve gereksiz bildirimleri azaltmaktadır.", styles["BodyTR"]),
    Paragraph("Geliştirilen sistemin en önemli kazanımları; çevrimdışı yerel veri saklama, çoklu dil desteği, dinamik bildirim eşitlemesi, hafta tabanlı ilerleme takibi ve aralıklı tekrar modelidir. Bu özellikler, zaman yönetimi ve düzenli öğrenme davranışını destekleyen bütüncül bir kullanıcı deneyimi oluşturmaktadır.", styles["BodyTR"]),
    Paragraph("Gelecek çalışmalarda kullanıcılar arası senkronizasyon, istatistiksel başarı raporları, bulut yedekleme, kişiselleştirilebilir bildirim aralıkları ve erişilebilirlik iyileştirmeleri eklenebilir. Ayrıca lise öğrencileriyle kontrollü bir anket ve kullanım deneyi gerçekleştirilerek uygulamanın alışkanlık geliştirmeye etkisi ölçülebilir.", styles["BodyTR"]),
    Spacer(1, 0.7*cm),
    Table([[Paragraph("Değerlendirmeye hazır proje raporu", styles["TableHeadTR"])]], colWidths=[16.4*cm], style=TableStyle([("BACKGROUND",(0,0),(-1,-1),colors.HexColor("#315D7D")),("ALIGN",(0,0),(-1,-1),"CENTER"),("TOPPADDING",(0,0),(-1,-1),9),("BOTTOMPADDING",(0,0),(-1,-1),9)])),
]

doc.build(story, onFirstPage=add_page_number, onLaterPages=add_page_number)
print(OUTPUT)
